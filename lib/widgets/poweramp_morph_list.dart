import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../models/track.dart';
import '../theme/app_theme.dart';
import 'track_artwork.dart';

/// Pure-math geometry for a single song item at one of the 7 Poweramp zoom levels.
class _ItemGeo {
  final Rect itemRect;
  final Rect artRect;
  final Rect textRect;
  final double artOpacity;
  final double artRadius;
  final double titleFontSize;
  final double subtitleFontSize;
  final double subtitleOpacity;
  final double subtitleGap;
  final double listMetaOpacity; // FormatBadge + ⋮ menu in list modes (2, 3, 4)
  final double extraLineOpacity; // 3rd line (audioQualitySummary) in level 4
  final double gridBadgeOpacity; // Corner FormatBadge in grid modes (5, 6)
  final bool showMetaOnRight;
  final bool alignTextTop; // true in grid modes (5, 6), false (center) in list modes

  const _ItemGeo({
    required this.itemRect,
    required this.artRect,
    required this.textRect,
    required this.artOpacity,
    required this.artRadius,
    required this.titleFontSize,
    required this.subtitleFontSize,
    required this.subtitleOpacity,
    required this.subtitleGap,
    required this.listMetaOpacity,
    required this.extraLineOpacity,
    required this.gridBadgeOpacity,
    required this.showMetaOnRight,
    required this.alignTextTop,
  });

  static _ItemGeo lerp(_ItemGeo a, _ItemGeo b, double t) {
    return _ItemGeo(
      itemRect: Rect.lerp(a.itemRect, b.itemRect, t)!,
      artRect: Rect.lerp(a.artRect, b.artRect, t)!,
      textRect: Rect.lerp(a.textRect, b.textRect, t)!,
      artOpacity: lerpDouble(a.artOpacity, b.artOpacity, t)!,
      artRadius: lerpDouble(a.artRadius, b.artRadius, t)!,
      titleFontSize: lerpDouble(a.titleFontSize, b.titleFontSize, t)!,
      subtitleFontSize: lerpDouble(a.subtitleFontSize, b.subtitleFontSize, t)!,
      subtitleOpacity: lerpDouble(a.subtitleOpacity, b.subtitleOpacity, t)!,
      subtitleGap: lerpDouble(a.subtitleGap, b.subtitleGap, t)!,
      listMetaOpacity: lerpDouble(a.listMetaOpacity, b.listMetaOpacity, t)!,
      extraLineOpacity: lerpDouble(a.extraLineOpacity, b.extraLineOpacity, t)!,
      gridBadgeOpacity: lerpDouble(a.gridBadgeOpacity, b.gridBadgeOpacity, t)!,
      showMetaOnRight: t < 0.5 ? a.showMetaOnRight : b.showMetaOnRight,
      alignTextTop: t < 0.5 ? a.alignTextTop : b.alignTextTop,
    );
  }
}

/// Poweramp-style 120Hz per-item morphing list/grid viewport.
/// - During normal scrolling: uses standard ultra-fast ListView/GridView.
/// - During 2-finger pinch: snapshots the ~26 visible items around the screen center
///   and smoothly interpolates EVERY item's individual position, cover size, and text
///   position directly following the user's fingers at locked 120fps!
class PowerampMorphList extends StatefulWidget {
  final List<Track> tracks;
  final SongListZoomLevel zoomLevel;
  final String? currentTrackPath;
  final ValueChanged<SongListZoomLevel> onZoomLevelChanged;
  final ValueChanged<bool>? onPinchingChanged;
  final void Function(int index) onTrackTap;
  final void Function(Track track) onTrackLongPress;
  final Widget Function(Track track, {double iconSize}) menuBuilder;

  const PowerampMorphList({
    super.key,
    required this.tracks,
    required this.zoomLevel,
    required this.currentTrackPath,
    required this.onZoomLevelChanged,
    this.onPinchingChanged,
    required this.onTrackTap,
    required this.onTrackLongPress,
    required this.menuBuilder,
  });

  @override
  State<PowerampMorphList> createState() => _PowerampMorphListState();
}

class _PowerampMorphListState extends State<PowerampMorphList>
    with SingleTickerProviderStateMixin {
  ScrollController _scrollController = ScrollController();
  final Map<int, Offset> _activePointers = {};
  final ValueNotifier<double> _zoomNotifier = ValueNotifier<double>(3.0);

  late final Ticker _morphTicker;
  Duration _lastTickElapsed = Duration.zero;
  double _targetZoom = 3.0;
  double _displayZoom = 3.0;
  bool _isSettling = false;
  int _settleTargetIdx = 3;

  // Cached GPU-backed RepaintBoundary artwork widgets during an active morph
  // so 120Hz frames do ZERO image re-decoding and ZERO ClipRRect re-rasterization!
  static const double _cachedArtSize = 140.0;
  final Map<String, Widget> _morphArtCache = {};

  double? _pinchStartDist;
  double _pinchBaseZoom = 3.0;
  int _committedLevel = 3;
  bool _isMorphing = false;
  int _anchorTrackIndex = 0;
  double _anchorViewportY = 200.0;
  double _viewportWidth = 400.0;
  double _viewportHeight = 600.0;
  String? _fastScrollLetter;
  bool _isFastScrolling = false;

  void _scrubFastScroll(double localY, double barHeight) {
    if (widget.tracks.isEmpty || barHeight <= 0) return;
    final frac = (localY / barHeight).clamp(0.0, 1.0);
    final idx = (frac * (widget.tracks.length - 1)).round();
    final track = widget.tracks[idx];
    final firstChar = track.title.trim().isEmpty
        ? '#'
        : track.title.trim().substring(0, 1).toUpperCase();
    final targetGeo = _geoFor(idx, _committedLevel, _viewportWidth);
    final maxScroll =
        _maxScrollFor(_committedLevel, _viewportWidth, _viewportHeight);
    final targetOffset = targetGeo.itemRect.top.clamp(0.0, maxScroll);
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(targetOffset);
    }
    if (_fastScrollLetter != firstChar || !_isFastScrolling) {
      setState(() {
        _fastScrollLetter = firstChar;
        _isFastScrolling = true;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _committedLevel = widget.zoomLevel.index;
    _displayZoom = _committedLevel.toDouble();
    _targetZoom = _displayZoom;
    _zoomNotifier.value = _displayZoom;
    _morphTicker = createTicker(_onMorphTick);
  }

  void _onMorphTick(Duration elapsed) {
    final dtRaw = _lastTickElapsed == Duration.zero
        ? 0.0083
        : (elapsed - _lastTickElapsed).inMicroseconds / 1000000.0;
    _lastTickElapsed = elapsed;
    final dt = dtRaw.clamp(0.001, 0.05);

    // Silky critically-damped exponential smoothing (matches Voxen Video):
    // - Fingers down: responsive yet jitter-free (k = 20)
    // - Release settle: soft silky glide into target layout (k = 10.5)
    final k = _isSettling ? 10.5 : 20.0;
    final alpha = 1.0 - math.exp(-k * dt);
    _displayZoom += (_targetZoom - _displayZoom) * alpha;

    if (_isSettling && (_displayZoom - _targetZoom).abs() < 0.0012) {
      _displayZoom = _targetZoom;
      _zoomNotifier.value = _displayZoom;
      _morphTicker.stop();
      _completeHandoff(_settleTargetIdx);
      return;
    }

    _zoomNotifier.value = _displayZoom;
  }

  @override
  void didUpdateWidget(covariant PowerampMorphList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isMorphing && oldWidget.zoomLevel != widget.zoomLevel) {
      _committedLevel = widget.zoomLevel.index;
      _displayZoom = _committedLevel.toDouble();
      _targetZoom = _displayZoom;
      _zoomNotifier.value = _displayZoom;
    }
  }

  @override
  void dispose() {
    _morphTicker.dispose();
    _morphArtCache.clear();
    _zoomNotifier.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  double _currentPinchDistance() {
    final pts = _activePointers.values.toList();
    if (pts.length < 2) return 0;
    return (pts[0] - pts[1]).distance;
  }

  /// Exact maximum scroll extent for integer level [level] so both morph & idle
  /// clamp identically at the bottom of the list (zero end-of-zoom jump!).
  double _maxScrollFor(int level, double width, double height) {
    final n = widget.tracks.length;
    if (n == 0) return 0.0;
    double contentH;
    switch (level) {
      case 0:
        contentH = 4.0 + ((n + 1) ~/ 2) * 38.0 + 24.0;
        break;
      case 1:
        contentH = 4.0 + n * 44.0 + 24.0;
        break;
      case 2:
        contentH = 4.0 + n * 52.0 + 24.0;
        break;
      case 3:
        contentH = 4.0 + n * 70.0 + 24.0;
        break;
      case 4:
        contentH = 4.0 + n * 98.0 + 24.0;
        break;
      case 5:
        final colW = (width - 24.0 - 16.0) / 3.0;
        final cellH = colW + 42.0;
        final rows = (n + 2) ~/ 3;
        contentH = 6.0 + rows * cellH + (rows > 0 ? (rows - 1) * 8.0 : 0.0) + 24.0;
        break;
      case 6:
      default:
        final colW = (width - 24.0 - 12.0) / 2.0;
        final cellH = colW + 46.0;
        final rows = (n + 1) ~/ 2;
        contentH = 6.0 + rows * cellH + (rows > 0 ? (rows - 1) * 12.0 : 0.0) + 24.0;
        break;
    }
    return (contentH - height).clamp(0.0, double.infinity);
  }

  /// Computes the exact geometry of item [index] at integer level [level] (0..6)
  /// in scroll-content coordinates.
  _ItemGeo _geoFor(int index, int level, double width) {
    switch (level) {
      case 0: // textGrid2: 2-column dense text
        const padX = 10.0;
        const gapX = 10.0;
        const rowH = 38.0;
        final colW = (width - padX * 2 - gapX) / 2;
        final col = index % 2;
        final row = index ~/ 2;
        final x = padX + col * (colW + gapX);
        final y = 4.0 + row * rowH;
        return _ItemGeo(
          itemRect: Rect.fromLTWH(x, y, colW, rowH),
          artRect: Rect.fromLTWH(x, y + rowH / 2, 0, 0),
          textRect: Rect.fromLTWH(x + 4, y, colW - 8, rowH),
          artOpacity: 0.0,
          artRadius: 4,
          titleFontSize: 12.5,
          subtitleFontSize: 10.0,
          subtitleOpacity: 0.0,
          subtitleGap: 0.0,
          listMetaOpacity: 0.0,
          extraLineOpacity: 0.0,
          gridBadgeOpacity: 0.0,
          showMetaOnRight: true,
          alignTextTop: false,
        );

      case 1: // textList1: 1-column text only
        const padX = 14.0;
        const rowH = 44.0;
        final y = 4.0 + index * rowH;
        return _ItemGeo(
          itemRect: Rect.fromLTWH(padX, y, width - padX * 2, rowH),
          artRect: Rect.fromLTWH(padX, y + rowH / 2, 0, 0),
          textRect: Rect.fromLTWH(padX + 4, y, width - padX * 2 - 8, rowH),
          artOpacity: 0.0,
          artRadius: 6,
          titleFontSize: 14.0,
          subtitleFontSize: 11.0,
          subtitleOpacity: 0.0,
          subtitleGap: 0.0,
          listMetaOpacity: 0.0,
          extraLineOpacity: 0.0,
          gridBadgeOpacity: 0.0,
          showMetaOnRight: true,
          alignTextTop: false,
        );

      case 2: // compactList: small 38px cover
        const padX = 14.0;
        const rowH = 52.0;
        const artS = 38.0;
        const gap = 10.0;
        const menuW = 48.0;
        final y = 4.0 + index * rowH;
        return _ItemGeo(
          itemRect: Rect.fromLTWH(0, y, width, rowH),
          artRect: Rect.fromLTWH(padX, y + (rowH - artS) / 2, artS, artS),
          textRect: Rect.fromLTWH(
              padX + artS + gap, y, width - padX * 2 - artS - gap - menuW, rowH),
          artOpacity: 1.0,
          artRadius: 7,
          titleFontSize: 13.0,
          subtitleFontSize: 11.0,
          subtitleOpacity: 1.0,
          subtitleGap: 3.0,
          listMetaOpacity: 1.0,
          extraLineOpacity: 0.0,
          gridBadgeOpacity: 0.0,
          showMetaOnRight: false,
          alignTextTop: false,
        );

      case 3: // normalList: medium 56px cover
        const padX = 14.0;
        const rowH = 70.0;
        const artS = 56.0;
        const gap = 12.0;
        const menuW = 48.0;
        final y = 4.0 + index * rowH;
        return _ItemGeo(
          itemRect: Rect.fromLTWH(0, y, width, rowH),
          artRect: Rect.fromLTWH(padX, y + (rowH - artS) / 2, artS, artS),
          textRect: Rect.fromLTWH(
              padX + artS + gap, y, width - padX * 2 - artS - gap - menuW, rowH),
          artOpacity: 1.0,
          artRadius: 10,
          titleFontSize: 14.5,
          subtitleFontSize: 12.2,
          subtitleOpacity: 1.0,
          subtitleGap: 3.0,
          listMetaOpacity: 1.0,
          extraLineOpacity: 0.0,
          gridBadgeOpacity: 0.0,
          showMetaOnRight: false,
          alignTextTop: false,
        );

      case 4: // largeList: big 84px cover
        const padX = 14.0;
        const rowH = 98.0;
        const artS = 84.0;
        const gap = 14.0;
        const menuW = 48.0;
        final y = 4.0 + index * rowH;
        return _ItemGeo(
          itemRect: Rect.fromLTWH(0, y, width, rowH),
          artRect: Rect.fromLTWH(padX, y + (rowH - artS) / 2, artS, artS),
          textRect: Rect.fromLTWH(
              padX + artS + gap, y, width - padX * 2 - artS - gap - menuW, rowH),
          artOpacity: 1.0,
          artRadius: 13,
          titleFontSize: 16.0,
          subtitleFontSize: 12.2,
          subtitleOpacity: 1.0,
          subtitleGap: 3.0,
          listMetaOpacity: 1.0,
          extraLineOpacity: 1.0,
          gridBadgeOpacity: 0.0,
          showMetaOnRight: false,
          alignTextTop: false,
        );

      case 5: // grid3: 3-column album cover grid
        const padX = 12.0;
        const gap = 8.0;
        final colW = (width - padX * 2 - gap * 2) / 3;
        final cellH = colW + 42.0;
        final col = index % 3;
        final row = index ~/ 3;
        final x = padX + col * (colW + gap);
        final y = 6.0 + row * (cellH + 8.0);
        return _ItemGeo(
          itemRect: Rect.fromLTWH(x, y, colW, cellH),
          artRect: Rect.fromLTWH(x, y, colW, colW),
          textRect: Rect.fromLTWH(x, y + colW + 5, colW, 37),
          artOpacity: 1.0,
          artRadius: 12,
          titleFontSize: 11.5,
          subtitleFontSize: 10.0,
          subtitleOpacity: 1.0,
          subtitleGap: 0.0,
          listMetaOpacity: 0.0,
          extraLineOpacity: 0.0,
          gridBadgeOpacity: 1.0,
          showMetaOnRight: false,
          alignTextTop: true,
        );

      case 6: // grid2: 2-column large album cover grid
      default:
        const padX = 12.0;
        const gap = 12.0;
        final colW = (width - padX * 2 - gap) / 2;
        final cellH = colW + 46.0;
        final col = index % 2;
        final row = index ~/ 2;
        final x = padX + col * (colW + gap);
        final y = 6.0 + row * (cellH + 12.0);
        return _ItemGeo(
          itemRect: Rect.fromLTWH(x, y, colW, cellH),
          artRect: Rect.fromLTWH(x, y, colW, colW),
          textRect: Rect.fromLTWH(x, y + colW + 5, colW, 41),
          artOpacity: 1.0,
          artRadius: 16,
          titleFontSize: 13.5,
          subtitleFontSize: 11.5,
          subtitleOpacity: 1.0,
          subtitleGap: 0.0,
          listMetaOpacity: 0.0,
          extraLineOpacity: 0.0,
          gridBadgeOpacity: 1.0,
          showMetaOnRight: false,
          alignTextTop: true,
        );
    }
  }

  /// Estimates the track index currently near the vertical center of the viewport.
  int _estimateCenterTrackIndex(int level, double scrollOffset) {
    final centerY = scrollOffset + _viewportHeight * 0.42;
    switch (level) {
      case 0:
        return ((centerY / 38.0).floor() * 2)
            .clamp(0, (widget.tracks.length - 1).clamp(0, 999999));
      case 1:
        return (centerY / 44.0)
            .floor()
            .clamp(0, (widget.tracks.length - 1).clamp(0, 999999));
      case 2:
        return (centerY / 52.0)
            .floor()
            .clamp(0, (widget.tracks.length - 1).clamp(0, 999999));
      case 3:
        return (centerY / 70.0)
            .floor()
            .clamp(0, (widget.tracks.length - 1).clamp(0, 999999));
      case 4:
        return (centerY / 98.0)
            .floor()
            .clamp(0, (widget.tracks.length - 1).clamp(0, 999999));
      case 5:
        final colW = (_viewportWidth - 24 - 16) / 3;
        final rowH = colW + 50.0;
        return ((centerY / rowH).floor() * 3)
            .clamp(0, (widget.tracks.length - 1).clamp(0, 999999));
      case 6:
      default:
        final colW = (_viewportWidth - 24 - 12) / 2;
        final rowH = colW + 58.0;
        return ((centerY / rowH).floor() * 2)
            .clamp(0, (widget.tracks.length - 1).clamp(0, 999999));
    }
  }

  void _startMorph() {
    _morphTicker.stop();
    _isSettling = false;
    final level = _committedLevel;
    final scrollOffset =
        _scrollController.hasClients ? _scrollController.offset : 0.0;
    // When near the top of the list, anchor to Track 0 so Track 0 stays pinned at the top!
    if (scrollOffset <= 12.0) {
      _anchorTrackIndex = 0;
      _anchorViewportY =
          _geoFor(0, level, _viewportWidth).itemRect.top - scrollOffset;
    } else {
      _anchorTrackIndex = _estimateCenterTrackIndex(level, scrollOffset);
      final anchorGeo = _geoFor(_anchorTrackIndex, level, _viewportWidth);
      _anchorViewportY = anchorGeo.itemRect.top - scrollOffset;
    }

    // Clear stale morph cache; visible items are cached lazily on first paint
    // so Frame 1 of pinch has ZERO allocation hitch!
    _morphArtCache.clear();

    _pinchBaseZoom = level.toDouble();
    _displayZoom = _pinchBaseZoom;
    _targetZoom = _pinchBaseZoom;
    _zoomNotifier.value = _displayZoom;
    _lastTickElapsed = Duration.zero;
    _morphTicker.start();
    widget.onPinchingChanged?.call(true);
    setState(() => _isMorphing = true);
  }

  void _finishMorph() {
    _pinchStartDist = null;
    final baseIdx = _pinchBaseZoom.round();
    final maxIdx = SongListZoomLevel.values.length - 1;
    final delta = _targetZoom - baseIdx;

    // Strictly 1 pinch = at most ±1 zoom level!
    int targetIdx = baseIdx;
    if (delta >= 0.22 && baseIdx < maxIdx) {
      targetIdx = baseIdx + 1;
    } else if (delta <= -0.22 && baseIdx > 0) {
      targetIdx = baseIdx - 1;
    }

    if (targetIdx != baseIdx) {
      HapticFeedback.selectionClick();
    }

    _settleTargetIdx = targetIdx;
    _targetZoom = targetIdx.toDouble();
    _isSettling = true;
    if (!_morphTicker.isActive) {
      _lastTickElapsed = Duration.zero;
      _morphTicker.start();
    }
  }

  void _completeHandoff(int targetIdx) {
    if (!mounted) return;
    _isSettling = false;
    final newLevel = SongListZoomLevel.values[targetIdx];
    final targetGeo = _geoFor(_anchorTrackIndex, targetIdx, _viewportWidth);
    final maxScroll = _maxScrollFor(targetIdx, _viewportWidth, _viewportHeight);
    final desiredScroll =
        (targetGeo.itemRect.top - _anchorViewportY).clamp(0.0, maxScroll);

    // Replace ScrollController with exact initialScrollOffset BEFORE unmounting morph canvas
    // so the idle ListView/GridView mounts on Frame 1 at the EXACT pixel with ZERO blink!
    final oldController = _scrollController;
    _scrollController = ScrollController(initialScrollOffset: desiredScroll);
    _committedLevel = targetIdx;
    _morphArtCache.clear();
    widget.onZoomLevelChanged(newLevel);
    widget.onPinchingChanged?.call(false);
    setState(() => _isMorphing = false);
    oldController.dispose();
  }

  String _formatShortDuration(Duration d) {
    if (d == Duration.zero) return '';
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _compactMetaText(Track t) {
    final parts = <String>[];
    final dur = _formatShortDuration(t.duration);
    if (dur.isNotEmpty) parts.add(dur);
    parts.add(t.format.toLowerCase());
    if (t.sampleRate != null && t.sampleRate! > 0) {
      parts.add(t.formattedSampleRate);
    }
    return parts.join(' | ');
  }

  String _zoomLabel(int idx) {
    switch (SongListZoomLevel.values[idx]) {
      case SongListZoomLevel.textGrid2:
        return 'เล็กสุด (2 คอลัมน์)';
      case SongListZoomLevel.textList1:
        return 'ข้อความ (1 คอลัมน์)';
      case SongListZoomLevel.compactList:
        return 'รายการรูปเล็ก';
      case SongListZoomLevel.normalList:
        return 'รายการรูปกลาง';
      case SongListZoomLevel.largeList:
        return 'รายการรูปใหญ่';
      case SongListZoomLevel.grid3:
        return 'ตารางปก 3 แถว';
      case SongListZoomLevel.grid2:
        return 'ตารางปกใหญ่ 2 แถว';
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewportWidth = constraints.maxWidth;
        _viewportHeight = constraints.maxHeight;

        return Listener(
          onPointerDown: (e) {
            _activePointers[e.pointer] = e.position;
            if (_activePointers.length == 2) {
              _pinchStartDist = _currentPinchDistance();
              if (_isMorphing && _isSettling) {
                _isSettling = false;
                _pinchBaseZoom = _displayZoom.round().toDouble();
              } else if (!_isMorphing) {
                _startMorph();
              }
            }
          },
          onPointerMove: (e) {
            if (!_activePointers.containsKey(e.pointer)) return;
            _activePointers[e.pointer] = e.position;
            if (_isMorphing &&
                !_isSettling &&
                _activePointers.length >= 2 &&
                _pinchStartDist != null) {
              final dist = _currentPinchDistance();
              final deltaPx = dist - _pinchStartDist!;
              // Strictly 1 pinch = max ±1.0 level
              final delta = (deltaPx / 160.0).clamp(-1.0, 1.0);
              final maxZ = (SongListZoomLevel.values.length - 1).toDouble();
              _targetZoom = (_pinchBaseZoom + delta).clamp(0.0, maxZ);
            }
          },
          onPointerUp: (e) {
            _activePointers.remove(e.pointer);
            if (_activePointers.length < 2 && _isMorphing && _pinchStartDist != null) {
              _finishMorph();
            }
          },
          onPointerCancel: (e) {
            _activePointers.remove(e.pointer);
            if (_activePointers.length < 2 && _isMorphing && _pinchStartDist != null) {
              _finishMorph();
            }
          },
          child: _isMorphing
              ? _buildMorphCanvas()
              : Stack(
                  children: [
                    _buildIdleScrollView(_committedLevel),
                    // A-Z Fast Scroller rail on right edge for fast jumping through large libraries!
                    if (widget.tracks.length >= 25)
                      Positioned(
                        right: 2,
                        top: 12,
                        bottom: 24,
                        width: 22,
                        child: LayoutBuilder(
                          builder: (_, railConstraints) {
                            return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onVerticalDragStart: (d) {
                                HapticFeedback.selectionClick();
                                _scrubFastScroll(d.localPosition.dy,
                                    railConstraints.maxHeight);
                              },
                              onVerticalDragUpdate: (d) {
                                _scrubFastScroll(d.localPosition.dy,
                                    railConstraints.maxHeight);
                              },
                              onVerticalDragEnd: (_) => setState(() {
                                _isFastScrolling = false;
                                _fastScrollLetter = null;
                              }),
                              onVerticalDragCancel: () => setState(() {
                                _isFastScrolling = false;
                                _fastScrollLetter = null;
                              }),
                              child: Center(
                                child: Container(
                                  width: _isFastScrolling ? 6 : 3.5,
                                  height: double.infinity,
                                  decoration: BoxDecoration(
                                    color: _isFastScrolling
                                        ? Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: 0.75)
                                        : Colors.white.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    if (_isFastScrolling && _fastScrollLetter != null)
                      Center(
                        child: IgnorePointer(
                          child: Container(
                            width: 68,
                            height: 68,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.82),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: Theme.of(context).colorScheme.primary,
                                width: 1.8,
                              ),
                            ),
                            child: Center(
                              child: Text(
                                _fastScrollLetter!,
                                style: TextStyle(
                                  fontSize: 30,
                                  fontWeight: FontWeight.w800,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
        );
      },
    );
  }

  /// Active 120Hz Morphing Canvas: ONLY renders the ~26 visible tracks around
  /// `_anchorTrackIndex`, flying every individual cover & text smoothly!
  Widget _buildMorphCanvas() {
    final total = widget.tracks.length;
    final startIdx = (_anchorTrackIndex - 24).clamp(0, total);
    final endIdx = (_anchorTrackIndex + 28).clamp(0, total);
    final visibleIndices = [for (int i = startIdx; i < endIdx; i++) i];

    return ClipRect(
      child: ValueListenableBuilder<double>(
        valueListenable: _zoomNotifier,
        builder: (_, z, _) {
          final maxIdx = SongListZoomLevel.values.length - 1;
          final clampedZ = z.clamp(0.0, maxIdx.toDouble());
          final lower = clampedZ.floor().clamp(0, maxIdx);
          final upper = clampedZ.ceil().clamp(0, maxIdx);
          final rawFrac = clampedZ - lower;
          // Smoothstep easing for silky eye-pleasing acceleration & deceleration between layouts
          final frac = rawFrac * rawFrac * (3.0 - 2.0 * rawFrac);

          // Keep anchor track locked at _anchorViewportY, clamped to [0, maxScroll]
          // so both top AND bottom handoffs are 100% pixel-exact with zero jiggle!
          final anchorA = _geoFor(_anchorTrackIndex, lower, _viewportWidth);
          final anchorB = _geoFor(_anchorTrackIndex, upper, _viewportWidth);
          final anchorNowY =
              lerpDouble(anchorA.itemRect.top, anchorB.itemRect.top, frac)!;
          final maxScrollA =
              _maxScrollFor(lower, _viewportWidth, _viewportHeight);
          final maxScrollB =
              _maxScrollFor(upper, _viewportWidth, _viewportHeight);
          final maxScrollNow = lerpDouble(maxScrollA, maxScrollB, frac)!;
          final scrollY =
              (anchorNowY - _anchorViewportY).clamp(0.0, maxScrollNow);

          final labelIdx = clampedZ.round().clamp(0, maxIdx);

          return Stack(
            children: [
              for (final idx in visibleIndices)
                ..._buildMorphingItem(idx, lower, upper, frac, scrollY),
              // Floating level indicator pill
              Positioned(
                top: 10,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.6),
                      ),
                    ),
                    child: Text(
                      _zoomLabel(labelIdx),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _buildMorphingItem(
    int idx,
    int lower,
    int upper,
    double frac,
    double scrollY,
  ) {
    final geoA = _geoFor(idx, lower, _viewportWidth);
    final geoB = _geoFor(idx, upper, _viewportWidth);
    final geo = lower == upper ? geoA : _ItemGeo.lerp(geoA, geoB, frac);

    final top = geo.itemRect.top - scrollY;
    final bottom = geo.itemRect.bottom - scrollY;
    // Cull items completely off-screen for blazing 120fps!
    if (bottom < -60 || top > _viewportHeight + 60) return const [];

    final accent = Theme.of(context).colorScheme.primary;
    final track = widget.tracks[idx];
    final isCurrent = widget.currentTrackPath == track.path;
    final artW = geo.artRect.width;
    final artH = geo.artRect.height;
    final artScale = artW / _cachedArtSize;

    // Lazily cache GPU RepaintBoundary artwork per visible track (zero Frame-1 hitch!)
    final cachedArt = _morphArtCache.putIfAbsent(
      track.path,
      () => RepaintBoundary(
        child: TrackArtwork(
          track: track,
          size: _cachedArtSize,
          borderRadius: 18,
        ),
      ),
    );

    // Quantize font sizes to 0.5pt steps to avoid font-atlas glyph churn every frame
    final qTitleSize = (geo.titleFontSize * 2.0).round() / 2.0;
    final qSubSize = (geo.subtitleFontSize * 2.0).round() / 2.0;

    Widget artLayer = SizedBox(
      width: artW,
      height: artH,
      child: Stack(
        fit: StackFit.expand,
        children: [
          OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: _cachedArtSize,
            maxWidth: _cachedArtSize,
            minHeight: _cachedArtSize,
            maxHeight: _cachedArtSize,
            child: Transform(
              alignment: Alignment.topLeft,
              transform: Matrix4.diagonal3Values(artScale, artScale, 1.0),
              child: SizedBox(
                width: _cachedArtSize,
                height: _cachedArtSize,
                child: cachedArt,
              ),
            ),
          ),
          if (geo.gridBadgeOpacity > 0.05)
            Positioned(
              top: 6,
              left: 6,
              child: geo.gridBadgeOpacity < 0.99
                  ? Opacity(
                      opacity: geo.gridBadgeOpacity.clamp(0.0, 1.0),
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: FormatBadge(track: track, compact: true),
                      ),
                    )
                  : Container(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: FormatBadge(track: track, compact: true),
                    ),
            ),
        ],
      ),
    );
    // Avoid expensive GPU saveLayer when artwork is fully opaque!
    if (geo.artOpacity < 0.99) {
      artLayer = Opacity(
        opacity: geo.artOpacity.clamp(0.0, 1.0),
        child: artLayer,
      );
    }

    final subAlpha = geo.subtitleOpacity.clamp(0.0, 1.0);
    final listMetaAlpha = geo.listMetaOpacity.clamp(0.0, 1.0);
    final extraAlpha = geo.extraLineOpacity.clamp(0.0, 1.0);

    return [
      // Flying Album Art (100% GPU Transform.translate + Transform.scale, zero saveLayer!)
      if (geo.artOpacity > 0.02 && artW > 2 && artH > 2)
        Positioned(
          key: ValueKey('morph_art_${track.path}'),
          left: 0,
          top: 0,
          child: Transform(
            transform: Matrix4.translationValues(
              geo.artRect.left,
              geo.artRect.top - scrollY,
              0,
            ),
            child: artLayer,
          ),
        ),
      // Flying Title & Subtitle (GPU Transform.translate + quantized font + zero saveLayer!)
      Positioned(
        key: ValueKey('morph_txt_${track.path}'),
        left: 0,
        top: 0,
        child: Transform(
          transform: Matrix4.translationValues(
            geo.textRect.left,
            geo.textRect.top - scrollY,
            0,
          ),
          child: SizedBox(
            width: geo.textRect.width.clamp(20.0, _viewportWidth),
            height: geo.textRect.height.clamp(16.0, 120.0),
            child: geo.showMetaOnRight
                ? Row(
                    children: [
                      Expanded(
                        child: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: qTitleSize,
                            fontWeight: FontWeight.w700,
                            color: isCurrent
                                ? accent
                                : AppTheme.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _compactMetaText(track),
                        maxLines: 1,
                        style: const TextStyle(
                          fontSize: 10,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: geo.alignTextTop
                        ? MainAxisAlignment.start
                        : MainAxisAlignment.center,
                    mainAxisSize:
                        geo.alignTextTop ? MainAxisSize.min : MainAxisSize.max,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: qTitleSize,
                          fontWeight: FontWeight.w700,
                          color: isCurrent
                              ? AppTheme.accentCyan
                              : AppTheme.textPrimary,
                        ),
                      ),
                      if (subAlpha > 0.05) ...[
                        if (geo.subtitleGap > 0.2)
                          SizedBox(height: geo.subtitleGap),
                        Row(
                          children: [
                            if (listMetaAlpha > 0.15) ...[
                              listMetaAlpha < 0.99
                                  ? Opacity(
                                      opacity: listMetaAlpha,
                                      child: FormatBadge(
                                        track: track,
                                        compact: qTitleSize < 13.5,
                                      ),
                                    )
                                  : FormatBadge(
                                      track: track,
                                      compact: qTitleSize < 13.5,
                                    ),
                              const SizedBox(width: 6),
                            ],
                            Expanded(
                              child: Text(
                                extraAlpha > 0.5
                                    ? '${track.artist} • ${track.album}'
                                    : (listMetaAlpha > 0.5 &&
                                            track.sampleRate != null
                                        ? '${track.artist} • ${track.formattedSampleRate}'
                                        : track.artist),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: qSubSize,
                                  color: AppTheme.textSecondary
                                      .withValues(alpha: subAlpha),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (extraAlpha > 0.05 &&
                          track.audioSpecsOnly.isNotEmpty) ...[
                        SizedBox(height: 2.0 * extraAlpha),
                        Text(
                          track.audioSpecsOnly,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.0,
                            color: (track.isHiRes
                                    ? AppTheme.hiResGold
                                    : AppTheme.textSecondary)
                                .withValues(alpha: extraAlpha),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ),
      ),
      // Smoothly fading ⋮ icon centered inside the exact 48px PopupMenuButton slot (zero saveLayer!)
      if (listMetaAlpha > 0.05)
        Positioned(
          key: ValueKey('morph_menu_${track.path}'),
          right: 14,
          top: 0,
          child: Transform(
            transform: Matrix4.translationValues(
              0,
              geo.itemRect.top - scrollY,
              0,
            ),
            child: SizedBox(
              width: 48,
              height: geo.itemRect.height,
              child: Center(
                child: Icon(
                  Icons.more_vert_rounded,
                  size: qTitleSize < 13.5 ? 18 : 22,
                  color: AppTheme.textSecondary.withValues(alpha: listMetaAlpha),
                ),
              ),
            ),
          ),
        ),
    ];
  }

  /// Normal 120Hz Scrollable View when fingers are not pinching.
  Widget _buildIdleScrollView(int level) {
    final accent = Theme.of(context).colorScheme.primary;
    if (level == 0) {
      return GridView.builder(
        key: const ValueKey('idle_0'),
        controller: _scrollController,
        physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 24),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 10,
          mainAxisSpacing: 0,
          mainAxisExtent: 38,
        ),
        itemCount: widget.tracks.length,
        itemBuilder: (_, index) {
          final track = widget.tracks[index];
          final isCurrent = widget.currentTrackPath == track.path;
          return RepaintBoundary(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => widget.onTrackTap(index),
              onLongPress: () => widget.onTrackLongPress(track),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: isCurrent
                    ? BoxDecoration(
                        color: accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                      )
                    : null,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: isCurrent
                              ? AppTheme.accentCyan
                              : AppTheme.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _compactMetaText(track),
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 9.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }

    if (level == 1) {
      return ListView.builder(
        key: const ValueKey('idle_1'),
        controller: _scrollController,
        itemExtent: 44,
        physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
        itemCount: widget.tracks.length,
        itemBuilder: (_, index) {
          final track = widget.tracks[index];
          final isCurrent = widget.currentTrackPath == track.path;
          return RepaintBoundary(
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => widget.onTrackTap(index),
              onLongPress: () => widget.onTrackLongPress(track),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: isCurrent
                    ? BoxDecoration(
                        color: accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      )
                    : null,
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: isCurrent
                                    ? accent
                                    : AppTheme.textPrimary,
                              ),
                            ),
                          ),
                          if (track.showNewBadge) ...[
                            const SizedBox(width: 6),
                            const NewTrackBadge(compact: true),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _compactMetaText(track),
                      style: TextStyle(
                        fontSize: 11,
                        color: track.isHiRes
                            ? AppTheme.hiResGold
                            : AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }

    if (level == 5 || level == 6) {
      final cols = level == 5 ? 3 : 2;
      final gap = cols == 3 ? 8.0 : 12.0;
      final colW = (_viewportWidth - 24 - gap * (cols - 1)) / cols;
      final cellH = colW + (cols == 3 ? 42.0 : 46.0);

      return GridView.builder(
        key: ValueKey('idle_grid_$cols'),
        controller: _scrollController,
        physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          crossAxisSpacing: gap,
          mainAxisSpacing: cols == 3 ? 8.0 : 12.0,
          mainAxisExtent: cellH,
        ),
        itemCount: widget.tracks.length,
        itemBuilder: (_, index) {
          final track = widget.tracks[index];
          final isCurrent = widget.currentTrackPath == track.path;
          final radius = cols == 3 ? 12.0 : 16.0;
          return RepaintBoundary(
            child: GestureDetector(
              onTap: () => widget.onTrackTap(index),
              onLongPress: () => widget.onTrackLongPress(track),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: colW,
                    height: colW,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        TrackArtwork(
                          track: track,
                          size: colW,
                          borderRadius: radius,
                        ),
                        Positioned(
                          top: 6,
                          left: 6,
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: FormatBadge(track: track, compact: true),
                          ),
                        ),
                        if (track.showNewBadge)
                          Positioned(
                            top: 6,
                            right: 6,
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const NewTrackBadge(compact: true),
                            ),
                          ),
                        if (isCurrent)
                          Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(radius),
                              border: Border.all(
                                  color: accent, width: 2.2),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: cols == 3 ? 11.5 : 13.5,
                      fontWeight: FontWeight.w700,
                      color: isCurrent
                          ? accent
                          : AppTheme.textPrimary,
                    ),
                  ),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: cols == 3 ? 10 : 11.5,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    }

    // Levels 2 (compactList 52px), 3 (normalList 70px), 4 (largeList 98px)
    final rowH = level == 2 ? 52.0 : (level == 3 ? 70.0 : 98.0);
    final artS = level == 2 ? 38.0 : (level == 3 ? 56.0 : 84.0);
    final radius = level == 2 ? 7.0 : (level == 3 ? 10.0 : 13.0);
    final titleSize = level == 2 ? 13.0 : (level == 3 ? 14.5 : 16.0);

    return ListView.builder(
      key: ValueKey('idle_list_$level'),
      controller: _scrollController,
      itemExtent: rowH,
      physics:
          const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      padding: const EdgeInsets.only(top: 4, bottom: 24),
      itemCount: widget.tracks.length,
      itemBuilder: (_, index) {
        final track = widget.tracks[index];
        final isCurrent = widget.currentTrackPath == track.path;
        return RepaintBoundary(
          child: InkWell(
            onTap: () => widget.onTrackTap(index),
            onLongPress: () => widget.onTrackLongPress(track),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  TrackArtwork(
                    track: track,
                    size: artS,
                    borderRadius: radius,
                  ),
                  SizedBox(width: level == 2 ? 10 : (level == 3 ? 12 : 14)),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: titleSize,
                                  fontWeight: FontWeight.w700,
                                  color: isCurrent
                                      ? accent
                                      : AppTheme.textPrimary,
                                ),
                              ),
                            ),
                            if (track.showNewBadge) ...[
                              const SizedBox(width: 5),
                              NewTrackBadge(compact: level <= 3),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            FormatBadge(track: track, compact: level == 2),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                level == 4
                                    ? '${track.artist} • ${track.album}'
                                    : '${track.artist}${track.sampleRate != null ? ' • ${track.formattedSampleRate}' : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: level == 2 ? 11 : 12.2,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (level == 4 && track.audioSpecsOnly.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            track.audioSpecsOnly,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: track.isHiRes
                                  ? AppTheme.hiResGold
                                  : AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  widget.menuBuilder(track, iconSize: level == 2 ? 18 : 22),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

