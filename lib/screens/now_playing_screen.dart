import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../providers/music_provider.dart';
import '../providers/skin_provider.dart';
import '../services/lyrics_service.dart';
import '../theme/app_theme.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/audio_visualizer.dart';
import '../widgets/dnd_status_badge.dart';
import '../widgets/online_cover_sheet.dart';
import '../widgets/playback_tools_sheet.dart';
import '../widgets/skin_scaffold.dart';
import '../widgets/track_artwork.dart';
import '../widgets/track_info_sheet.dart';
import 'equalizer_screen.dart';
import 'skin_settings_screen.dart';

class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen> {
  final PageController _pageController = PageController();
  final ScrollController _lyricsScrollController = ScrollController();
  int _currentPage = 0; // 0 = Player, 1 = Lyrics
  double _dismissDragY = 0;
  Offset? _page0PointerDown;
  bool _isDraggingDismiss = false;
  double _coverDragX = 0;
  Offset? _coverPointerDown;
  bool _coverVerticalLocked = false;
  bool _isDraggingCoverH = false;
  bool _isAnimatingCoverSwap = false;
  bool _snapCoverZero = false;
  Track? _lockedCurrentCover;
  Track? _lockedPrevCover;
  Track? _lockedNextCover;
  int _lastActiveLyricIndex = -1;
  String? _lastLyricsKeyId;
  List<GlobalKey> _lyricLineKeys = [];
  DateTime _userScrolledLyricsUntil = DateTime.fromMillisecondsSinceEpoch(0);
  bool _userDraggingLyrics = false;
  bool _closingLyricsFromPull = false;

  void _ensureLyricKeys(String trackPath, int count) {
    final keyId = '$trackPath:$count';
    if (_lastLyricsKeyId != keyId) {
      _lastLyricsKeyId = keyId;
      _lastActiveLyricIndex = -1;
      _lyricLineKeys = List.generate(count, (_) => GlobalKey());
    }
  }

  void _scrollToActiveLyric(int index, {bool force = false}) {
    if (!force &&
        (_userDraggingLyrics ||
            DateTime.now().isBefore(_userScrolledLyricsUntil))) {
      return;
    }
    if (index < 0 || index >= _lyricLineKeys.length) return;
    final targetKey = _lyricLineKeys[index];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = targetKey.currentContext;
      if (ctx != null && mounted) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.5,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    _lyricsScrollController.dispose();
    super.dispose();
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (d.inHours > 0) return '${d.inHours}:$m:$s';
    return '$m:$s';
  }

  void _openLyricsPage() {
    _pageController.animateToPage(
      1,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  void _backToPlayerPage() {
    if (_closingLyricsFromPull) return;
    _closingLyricsFromPull = true;
    _pageController
        .animateToPage(
          0,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() {
      _closingLyricsFromPull = false;
    });
  }

  Future<void> _animateCoverSwapAndSwitch({
    required double targetX,
    required Track currentTrack,
    required Track incomingTrack,
    required Track? prevTrack,
    required Track? nextTrack,
    required Future<void> Function() onSwitch,
  }) async {
    if (_isAnimatingCoverSwap) return;
    setState(() {
      _isAnimatingCoverSwap = true;
      _snapCoverZero = false;
      _lockedCurrentCover = currentTrack;
      _lockedPrevCover = prevTrack;
      _lockedNextCover = nextTrack;
      _coverDragX = targetX;
    });
    await Future.delayed(const Duration(milliseconds: 195));
    if (!mounted) return;
    // Freeze the incoming cover at exact center (x = 0) with Duration.zero
    // BEFORE switching the audio player so track+2 NEVER flashes!
    setState(() {
      _snapCoverZero = true;
      _lockedCurrentCover = incomingTrack;
      _lockedPrevCover = null;
      _lockedNextCover = null;
      _coverDragX = 0;
    });
    await onSwitch();
    // Wait a brief beat for just_audio currentIndexStream to settle on incomingTrack
    await Future.delayed(const Duration(milliseconds: 80));
    if (!mounted) return;
    setState(() {
      _lockedCurrentCover = null;
      _lockedPrevCover = null;
      _lockedNextCover = null;
      _snapCoverZero = false;
      _isAnimatingCoverSwap = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final music = context.watch<MusicProvider>();
    final skin = context.watch<SkinProvider>();
    final track = music.currentTrack;

    if (track == null) {
      return SkinBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(backgroundColor: Colors.transparent),
          body: const Center(child: Text('ยังไม่ได้เลือกเพลง')),
        ),
      );
    }

    final dragRadius = (_dismissDragY / 60.0).clamp(0.0, 1.0) * 28.0;

    return PopScope(
      canPop: _currentPage == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _currentPage == 1) {
          _backToPlayerPage();
        }
      },
      child: AnimatedContainer(
        duration: _isDraggingDismiss
            ? Duration.zero
            : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        transform: Matrix4.translationValues(0, _dismissDragY, 0),
        child: ClipRRect(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(dragRadius),
          ),
          child: SkinBackground(
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: SafeArea(
                child: NotificationListener<OverscrollNotification>(
                  onNotification: (notification) {
                    // Pull down at the top of Player page -> return to Song List smoothly
                    if (_currentPage == 0 && notification.overscroll < -14) {
                      Navigator.maybePop(context);
                      return true;
                    }
                    return false;
                  },
                  child: PageView(
                    controller: _pageController,
                    scrollDirection: Axis.vertical,
                    // Allow pull-up to Lyrics from anywhere (including album cover!),
                    // while locking vertical PageView during horizontal cover swipe or pull-down dismiss.
                    physics: (_currentPage == 0 &&
                            !_isDraggingCoverH &&
                            !_isDraggingDismiss &&
                            !_isAnimatingCoverSwap)
                        ? const BouncingScrollPhysics()
                        : const NeverScrollableScrollPhysics(),
                    onPageChanged: (page) => setState(() => _currentPage = page),
                    children: [
                      _buildPlayerPage(context, music, skin, track),
                      _buildLyricsPage(context, music, skin, track),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ==================== PAGE 0: PLAYER ====================

  Widget _buildPlayerPage(
    BuildContext context,
    MusicProvider music,
    SkinProvider skin,
    Track track,
  ) {
    final isFav = music.isFavorite(track.path);

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        _page0PointerDown = e.position;
        _isDraggingDismiss = false;
      },
      onPointerMove: (e) {
        if (_page0PointerDown == null ||
            _isDraggingCoverH ||
            _isAnimatingCoverSwap) {
          return;
        }
        final dy = e.position.dy - _page0PointerDown!.dy;
        final dx = e.position.dx - _page0PointerDown!.dx;
        // Only track downward swipe to dismiss (works on album cover too!);
        // NEVER interfere with upward swipe to Lyrics!
        if (!_isDraggingDismiss && dy > 14 && dy > dx.abs() * 1.2) {
          _isDraggingDismiss = true;
        }
        if (_isDraggingDismiss) {
          final maxDrag = MediaQuery.of(context).size.height;
          setState(() {
            _dismissDragY = dy.clamp(0.0, maxDrag);
          });
        }
      },
      onPointerUp: (_) {
        final dragY = _dismissDragY;
        final wasDismissing = _isDraggingDismiss;
        _page0PointerDown = null;
        _isDraggingDismiss = false;
        if (wasDismissing && dragY > 95) {
          FocusManager.instance.primaryFocus?.unfocus();
          Navigator.pop(context);
        } else if (dragY != 0) {
          setState(() => _dismissDragY = 0);
        }
      },
      onPointerCancel: (_) {
        _page0PointerDown = null;
        _isDraggingDismiss = false;
        if (_dismissDragY != 0) {
          setState(() => _dismissDragY = 0);
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 22),
        child: Column(
          children: [
            // Swipe-down hint handle
            Container(
              width: 38,
              height: 4,
              margin: const EdgeInsets.only(top: 6, bottom: 4),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            // Top Bar
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
                  tooltip: 'กลับไปรายการเพลง',
                  onPressed: () => Navigator.pop(context),
                ),
                Expanded(
                  child: Column(
                    children: [
                      const Text(
                        'ลากลงเพื่อกลับไปรายการเพลง',
                        style: TextStyle(
                          fontSize: 10,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      Text(
                        track.album,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                const DndStatusBadge(),
                IconButton(
                  icon: Icon(
                    Icons.bedtime_outlined,
                    color: music.hasSleepTimer ? skin.accentColor : null,
                  ),
                  tooltip: 'ตั้งเวลาปิดเพลง',
                  onPressed: () => SleepTimerSheet.show(context),
                ),
                IconButton(
                  icon: Icon(
                    Icons.speed_rounded,
                    color: (music.playbackSpeed != 1.0 ||
                            music.playbackPitch != 1.0 ||
                            music.crossfadeSeconds > 0 ||
                            music.compressorEnabled ||
                            music.reverbEnabled ||
                            music.muteMode != 0 ||
                            music.proVocalRemoverEnabled ||
                            music.musicDndEnabled)
                        ? skin.accentColor
                        : null,
                  ),
                  tooltip: 'Pitch / Tempo / เอฟเฟคเสียง / ห้ามรบกวน / Crossfade',
                  onPressed: () => SpeedCrossfadeSheet.show(context),
                ),
                IconButton(
                  icon: const Icon(Icons.palette_outlined),
                  tooltip: 'เปลี่ยนสกิน',
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const SkinSettingsScreen(),
                      ),
                    );
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.info_outline_rounded),
                  tooltip: 'ข้อมูลไฟล์และเปลี่ยนปก',
                  onPressed: () => TrackInfoSheet.show(context, track),
                ),
              ],
            ),
            const Spacer(),

            // Album Art Carousel: shows incoming Next/Previous cover sliding in smoothly!
            // ปัดซ้าย = เพลงถัดไป / ด้านล่างในรายการ (ปกเพลงถัดไปเลื่อนเข้ามาจากขวา)
            // ปัดขวา = เพลงก่อนหน้า / ด้านบนในรายการ (ปกเพลงก่อนหน้าเลื่อนเข้ามาจากซ้าย)
            // กดค้าง = เปลี่ยนปก
            Builder(
              builder: (context) {
                final screenW = MediaQuery.of(context).size.width;
                final coverSize = (screenW * 0.74).clamp(210.0, 340.0);
                final slotGap = 24.0;
                final stride = coverSize + slotGap;

                final prevTrack = music.previousTrack;
                final nextTrack = music.nextTrack;

                // During swap animation/handoff, render locked tracks so track+2 NEVER flashes!
                final displayCurrent = _lockedCurrentCover ?? track;
                final displayPrev =
                    _isAnimatingCoverSwap ? _lockedPrevCover : prevTrack;
                final displayNext =
                    _isAnimatingCoverSwap ? _lockedNextCover : nextTrack;

                final progress = (_coverDragX.abs() / stride).clamp(0.0, 1.0);
                final animDuration = (_isDraggingCoverH || _snapCoverZero)
                    ? Duration.zero
                    : const Duration(milliseconds: 190);

                Widget buildCoverCard(Track t, {double scale = 1.0, double opacity = 1.0}) {
                  return Transform.scale(
                    scale: scale,
                    child: Opacity(
                      opacity: opacity.clamp(0.0, 1.0),
                      child: Container(
                        width: coverSize,
                        height: coverSize,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.50),
                              blurRadius: 28,
                              offset: const Offset(0, 12),
                            ),
                          ],
                        ),
                        child: TrackArtwork(
                          track: t,
                          size: coverSize,
                          borderRadius: 24,
                          showEditBadge: false,
                        ),
                      ),
                    ),
                  );
                }

                return RepaintBoundary(
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (e) {
                      if (_isAnimatingCoverSwap) return;
                      _coverPointerDown = e.position;
                      _isDraggingCoverH = false;
                      _coverVerticalLocked = false;
                    },
                    onPointerMove: (e) {
                      if (_coverPointerDown == null || _isAnimatingCoverSwap) {
                        return;
                      }
                      final dx = e.position.dx - _coverPointerDown!.dx;
                      final dy = e.position.dy - _coverPointerDown!.dy;
                      if (!_isDraggingCoverH && !_coverVerticalLocked) {
                        if (dy.abs() > 10 && dy.abs() > dx.abs() * 1.15) {
                          // Vertical drag (pull down to close / pull up to Lyrics)
                          _coverVerticalLocked = true;
                          return;
                        }
                        if (dx.abs() > 8 && dx.abs() > dy.abs() * 1.15) {
                          _isDraggingCoverH = true;
                          if (_pageController.hasClients &&
                              _pageController.offset != 0) {
                            _pageController.jumpTo(0);
                          }
                        }
                      }
                      if (_isDraggingCoverH) {
                        setState(() {
                          _coverDragX = dx.clamp(-stride, stride);
                        });
                      }
                    },
                    onPointerUp: (_) {
                      if (_isAnimatingCoverSwap) return;
                      final dx = _coverDragX;
                      final wasDragging = _isDraggingCoverH;
                      _coverPointerDown = null;
                      _isDraggingCoverH = false;
                      _coverVerticalLocked = false;
                      if (wasDragging && dx < -55 && nextTrack != null) {
                        // ปัดซ้าย = เพลงถัดไป (ด้านล่างของรายการ / สุ่มเมื่อเปิดโหมดสุ่ม)
                        HapticFeedback.lightImpact();
                        _animateCoverSwapAndSwitch(
                          targetX: -stride,
                          currentTrack: track,
                          incomingTrack: nextTrack,
                          prevTrack: prevTrack,
                          nextTrack: nextTrack,
                          onSwitch: () => music.next(),
                        );
                      } else if (wasDragging && dx > 55 && prevTrack != null) {
                        // ปัดขวา = เพลงก่อนหน้า (ด้านบนของรายการ / สุ่มเมื่อเปิดโหมดสุ่ม)
                        HapticFeedback.lightImpact();
                        _animateCoverSwapAndSwitch(
                          targetX: stride,
                          currentTrack: track,
                          incomingTrack: prevTrack,
                          prevTrack: prevTrack,
                          nextTrack: nextTrack,
                          onSwitch: () => music.previous(forceSkip: true),
                        );
                      } else if (dx != 0) {
                        setState(() => _coverDragX = 0);
                      }
                    },
                    onPointerCancel: (_) {
                      _coverPointerDown = null;
                      _isDraggingCoverH = false;
                      _coverVerticalLocked = false;
                      if (!_isAnimatingCoverSwap && _coverDragX != 0) {
                        setState(() => _coverDragX = 0);
                      }
                    },
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onLongPress: () {
                        if (_isDraggingCoverH ||
                            _coverVerticalLocked ||
                            _isAnimatingCoverSwap) {
                          return;
                        }
                        HapticFeedback.mediumImpact();
                        CoverPickerMenu.show(context, track);
                      },
                      child: SizedBox(
                        width: double.infinity,
                        height: coverSize + 12,
                        child: Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.center,
                          children: [
                            // Incoming PREVIOUS track cover (slides in from LEFT when swiping RIGHT)
                            if (displayPrev != null && _coverDragX > 2)
                              AnimatedContainer(
                                duration: animDuration,
                                curve: Curves.easeOutCubic,
                                transform: Matrix4.translationValues(
                                    _coverDragX - stride, 0, 0),
                                child: buildCoverCard(
                                  displayPrev,
                                  scale: 0.88 + 0.12 * progress,
                                  opacity: 0.45 + 0.55 * progress,
                                ),
                              ),
                            // Incoming NEXT track cover (slides in from RIGHT when swiping LEFT)
                            if (displayNext != null && _coverDragX < -2)
                              AnimatedContainer(
                                duration: animDuration,
                                curve: Curves.easeOutCubic,
                                transform: Matrix4.translationValues(
                                    _coverDragX + stride, 0, 0),
                                child: buildCoverCard(
                                  displayNext,
                                  scale: 0.88 + 0.12 * progress,
                                  opacity: 0.45 + 0.55 * progress,
                                ),
                              ),
                            // Current track cover (center)
                            AnimatedContainer(
                              duration: animDuration,
                              curve: Curves.easeOutCubic,
                              transform:
                                  Matrix4.translationValues(_coverDragX, 0, 0),
                              child: buildCoverCard(
                                displayCurrent,
                                scale: 1.0 - 0.10 * progress,
                                opacity: 1.0 - 0.35 * progress,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 12),

            // Live 120Hz Audio Spectrum Visualizer (tap to toggle ON/OFF)
            if (skin.visualizerEnabled) ...[
              GestureDetector(
                onTap: () => skin.setVisualizerEnabled(false),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: AudioVisualizer(
                    isPlaying: music.isPlaying,
                    primaryColor: skin.accentColor,
                    secondaryColor: skin.skinType == AppSkinType.duoTone
                        ? skin.duoPrimary
                        : AppTheme.accentPurple,
                    height: 30,
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ] else
              const SizedBox(height: 6),

            // Audio Quality Pill
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: (track.isHiRes ? AppTheme.hiResGold : skin.accentColor)
                    .withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color:
                      (track.isHiRes ? AppTheme.hiResGold : skin.accentColor)
                          .withValues(alpha: 0.4),
                ),
              ),
              child: Text(
                track.audioQualitySummary,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: track.isHiRes ? AppTheme.hiResGold : skin.accentColor,
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Track Title (from metadata), Artist & Favorite
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(
                    isFav
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    color: isFav ? Colors.pinkAccent : AppTheme.textSecondary,
                    size: 28,
                  ),
                  onPressed: () => music.toggleFavorite(track.path),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // 120Hz Optimized Seek Bar using ValueListenableBuilder
            ValueListenableBuilder<Duration>(
              valueListenable: music.positionNotifier,
              builder: (_, pos, _) {
                return ValueListenableBuilder<Duration>(
                  valueListenable: music.durationNotifier,
                  builder: (_, dur, _) {
                    final effectiveDur =
                        dur > Duration.zero ? dur : track.duration;
                    final maxMs = effectiveDur.inMilliseconds > 0
                        ? effectiveDur.inMilliseconds.toDouble()
                        : 1.0;
                    final posMs =
                        pos.inMilliseconds.toDouble().clamp(0.0, maxMs);
                    final abA = music.abPointA;
                    final abB = music.abPointB;
                    return Column(
                      children: [
                        Stack(
                          alignment: Alignment.center,
                          children: [
                            if (abA != null && maxMs > 1.0)
                              Positioned.fill(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 24),
                                  child: LayoutBuilder(
                                    builder: (_, c) {
                                      final aFrac = (abA.inMilliseconds / maxMs)
                                          .clamp(0.0, 1.0);
                                      final bFrac = abB != null
                                          ? (abB.inMilliseconds / maxMs)
                                              .clamp(aFrac, 1.0)
                                          : aFrac;
                                      final left = c.maxWidth * aFrac;
                                      final width = ((bFrac - aFrac) *
                                              c.maxWidth)
                                          .clamp(4.0, c.maxWidth - left);
                                      return Stack(
                                        alignment: Alignment.centerLeft,
                                        children: [
                                          Positioned(
                                            left: left,
                                            width: width,
                                            height: 6,
                                            child: Container(
                                              decoration: BoxDecoration(
                                                color: skin.accentColor
                                                    .withValues(alpha: 0.45),
                                                borderRadius:
                                                    BorderRadius.circular(3),
                                              ),
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                ),
                              ),
                            Slider(
                              value: posMs,
                              min: 0,
                              max: maxMs,
                              onChanged: (v) =>
                                  music.seek(Duration(milliseconds: v.round())),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                _fmt(pos),
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                              if (abA != null)
                                GestureDetector(
                                  onTap: music.clearAbRepeat,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: skin.accentColor
                                          .withValues(alpha: 0.18),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: skin.accentColor
                                            .withValues(alpha: 0.5),
                                      ),
                                    ),
                                    child: Text(
                                      abB != null
                                          ? 'A ${_fmt(abA)} → B ${_fmt(abB)}  ✕'
                                          : 'A ${_fmt(abA)} → แตะ A-B ตั้งจุด B',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: skin.accentColor,
                                      ),
                                    ),
                                  ),
                                ),
                              Text(
                                _fmt(effectiveDur),
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
            const SizedBox(height: 6),

            // Main Playback Controls
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  icon: Icon(
                    Icons.shuffle_rounded,
                    color: music.shuffleEnabled
                        ? skin.accentColor
                        : AppTheme.textSecondary,
                  ),
                  onPressed: music.toggleShuffle,
                ),
                IconButton(
                  icon: const Icon(Icons.skip_previous_rounded, size: 38),
                  onPressed: music.previous,
                ),
                Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [skin.accentColor, AppTheme.accentPurple],
                    ),
                    boxShadow: skin.hasNeonGlow
                        ? [
                            BoxShadow(
                              color: skin.accentColor.withValues(alpha: 0.5),
                              blurRadius: 18,
                            ),
                          ]
                        : null,
                  ),
                  child: IconButton(
                    icon: Icon(
                      music.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: Colors.black,
                      size: 38,
                    ),
                    onPressed: music.togglePlayPause,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.skip_next_rounded, size: 38),
                  onPressed: music.next,
                ),
                IconButton(
                  icon: Icon(
                    music.loopMode == LoopMode.one
                        ? Icons.repeat_one_rounded
                        : Icons.repeat_rounded,
                    color: music.loopMode != LoopMode.off
                        ? skin.accentColor
                        : AppTheme.textSecondary,
                  ),
                  onPressed: music.cycleLoopMode,
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Quick Action Row (EQ, Playlist, Lyrics, Queue)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _quickAction(
                  icon: Icons.equalizer_rounded,
                  label: 'EQ & เบส',
                  active: music.eqEnabled,
                  activeColor: skin.accentColor,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const EqualizerScreen(),
                      ),
                    );
                  },
                ),
                _quickAction(
                  icon: Icons.playlist_add_rounded,
                  label: 'เพลย์ลิสต์',
                  activeColor: skin.accentColor,
                  onTap: () => AddToPlaylistSheet.show(context, track),
                ),
                _quickAction(
                  icon: Icons.repeat_rounded,
                  label: music.isAbRepeatActive
                      ? 'A-B ซ้ำ'
                      : (music.abPointA != null ? 'ตั้งจุด B' : 'ซ้ำ A-B'),
                  active: music.abPointA != null,
                  activeColor: skin.accentColor,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    music.cycleAbRepeat();
                  },
                ),
                _quickAction(
                  icon: Icons.lyrics_outlined,
                  label: 'เนื้อเพลง',
                  active: music.currentLyrics != null,
                  activeColor: skin.accentColor,
                  onTap: _openLyricsPage,
                ),
                _quickAction(
                  icon: Icons.queue_music_rounded,
                  label: 'คิว (${music.queue.length})',
                  activeColor: skin.accentColor,
                  onTap: () => _showQueueSheet(context, music),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Scroll down / swipe up indicator to Lyrics
            GestureDetector(
              onTap: _openLyricsPage,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.keyboard_arrow_up_rounded,
                      size: 18,
                      color: skin.accentColor,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'เลื่อนลงเพื่อดูเนื้อเพลง (Lyrics)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: skin.accentColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==================== PAGE 1: LYRICS ====================

  Widget _buildLyricsPage(
    BuildContext context,
    MusicProvider music,
    SkinProvider skin,
    Track track,
  ) {
    final lyrics = music.currentLyrics;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
      child: Column(
        children: [
          // Easy Swipe-Down Header Area (grab handle + title + source tabs)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragEnd: (details) {
              if ((details.primaryVelocity ?? 0) > 140) {
                _backToPlayerPage();
              }
            },
            child: Column(
              children: [
                // Visible drag handle bar
                Container(
                  width: 42,
                  height: 4,
                  margin: const EdgeInsets.only(top: 2, bottom: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.30),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.keyboard_arrow_down_rounded,
                          size: 30),
                      tooltip: 'กลับไปหน้าเล่นเพลง',
                      onPressed: _backToPlayerPage,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            lyrics != null
                                ? lyrics.sourceLabel
                                : (music.isLoadingLyrics
                                    ? 'กำลังค้นหาเนื้อเพลง...'
                                    : track.artist),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: lyrics != null
                                  ? skin.accentColor
                                  : AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.travel_explore_rounded),
                      tooltip: 'ค้นหาเนื้อเพลงจากหลายแหล่ง',
                      onPressed: () =>
                          _showMultiSourceLyricsSheet(context, music, track),
                    ),
                    IconButton(
                      icon: const Icon(Icons.refresh_rounded),
                      tooltip: 'ดึงเนื้อเพลงจากเน็ตใหม่',
                      onPressed:
                          music.isLoadingLyrics ? null : music.refreshLyrics,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Source Selector (File Lyrics vs Online Lyrics) + Replace Button
          Row(
            children: [
              Expanded(
                child: SegmentedButton<LyricsSourceMode>(
                  showSelectedIcon: false,
                  style: ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: WidgetStateProperty.resolveWith((states) {
                      if (states.contains(WidgetState.selected)) {
                        return skin.accentColor.withValues(alpha: 0.22);
                      }
                      return Colors.white.withValues(alpha: 0.06);
                    }),
                    foregroundColor: WidgetStateProperty.resolveWith((states) {
                      if (states.contains(WidgetState.selected)) {
                        return skin.accentColor;
                      }
                      return AppTheme.textSecondary;
                    }),
                  ),
                  segments: const [
                    ButtonSegment<LyricsSourceMode>(
                      value: LyricsSourceMode.file,
                      icon: Icon(Icons.audio_file_outlined, size: 16),
                      label: Text('ในไฟล์เพลง', style: TextStyle(fontSize: 12)),
                    ),
                    ButtonSegment<LyricsSourceMode>(
                      value: LyricsSourceMode.online,
                      icon: Icon(Icons.cloud_outlined, size: 16),
                      label: Text('ในเน็ต', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                  selected: {music.activeLyricsSource},
                  onSelectionChanged: (set) {
                    if (set.isNotEmpty) {
                      music.setLyricsSource(set.first);
                    }
                  },
                ),
              ),
              if (music.activeLyricsSource == LyricsSourceMode.online &&
                  music.hasOnlineLyrics) ...[
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: skin.accentColor.withValues(alpha: 0.2),
                    foregroundColor: skin.accentColor,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () async {
                    final res = await music.replaceFileLyricsWithOnline();
                    if (res.ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            res.writtenToFile
                                ? 'แทนที่และฝังเนื้อเพลงลงไฟล์เพลงจริงแล้ว!'
                                : 'แทนที่เนื้อเพลงในแอปแล้ว (เปิดสิทธิ์จัดการไฟล์ทั้งหมดเพื่อฝังลงไฟล์จริง)',
                          ),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.save_alt_rounded, size: 16),
                  label: const Text('แทนที่', style: TextStyle(fontSize: 12)),
                ),
              ],
              const SizedBox(width: 6),
              IconButton(
                icon: const Icon(Icons.file_upload_outlined, size: 20),
                tooltip: 'นำเข้าไฟล์เนื้อเพลง (.lrc / .txt) ฝังลงไฟล์เพลง',
                onPressed: () async {
                  final res = await music.importLyricsFileForTrack(track);
                  if (res.ok && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          res.writtenToFile
                              ? 'นำเข้าและฝังเนื้อเพลงลงไฟล์เพลงจริงแล้ว!'
                              : 'นำเข้าเนื้อเพลงในแอปแล้ว (เปิดสิทธิ์จัดการไฟล์ทั้งหมดเพื่อฝังลงไฟล์จริง)',
                        ),
                      ),
                    );
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Lyrics Body (lightweight container without per-frame BackdropFilter blur lag!)
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: BoxDecoration(
                color: skin.surfaceColor,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: skin.borderColor, width: 0.9),
              ),
              child: music.isLoadingLyrics
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(color: skin.accentColor),
                          const SizedBox(height: 14),
                          const Text(
                            'กำลังตรวจสอบเนื้อเพลงในไฟล์และค้นหาออนไลน์...',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppTheme.textSecondary),
                          ),
                        ],
                      ),
                    )
                  : (lyrics == null || lyrics.isEmpty)
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.lyrics_outlined,
                                size: 48,
                                color: AppTheme.textSecondary,
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'ไม่พบเนื้อเพลงสำหรับเพลงนี้',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'ลองเชื่อมต่ออินเทอร์เน็ตแล้วกดค้นหาอีกครั้ง',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Wrap(
                                alignment: WrapAlignment.center,
                                spacing: 10,
                                runSpacing: 8,
                                children: [
                                  FilledButton.icon(
                                    onPressed: music.refreshLyrics,
                                    icon: const Icon(Icons.cloud_download_outlined),
                                    label: const Text('ค้นหาอัตโนมัติ (5 แหล่ง)'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () => _showMultiSourceLyricsSheet(
                                        context, music, track),
                                    icon: const Icon(Icons.travel_explore_rounded),
                                    label: const Text('เลือกแหล่ง / แก้คำค้น'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        )
                      : lyrics.isSynced
                          ? LayoutBuilder(
                              builder: (context, constraints) {
                                _ensureLyricKeys(
                                    track.path, lyrics.lines.length);
                                final verticalPad =
                                    (constraints.maxHeight * 0.42)
                                        .clamp(80.0, 260.0);

                                return ValueListenableBuilder<Duration>(
                                  valueListenable: music.positionNotifier,
                                  builder: (_, pos, _) {
                                    int activeIdx = -1;
                                    for (int i = 0;
                                        i < lyrics.lines.length;
                                        i++) {
                                      final ts = lyrics.lines[i].timestamp;
                                      if (ts != null && pos >= ts) {
                                        activeIdx = i;
                                      }
                                    }

                                    // Scroll smoothly so the active colored line is centered,
                                    // ONLY when user isn't manually scrolling lyrics!
                                    if (activeIdx != _lastActiveLyricIndex &&
                                        activeIdx >= 0 &&
                                        activeIdx < _lyricLineKeys.length) {
                                      _lastActiveLyricIndex = activeIdx;
                                      _scrollToActiveLyric(activeIdx);
                                    }

                                    return NotificationListener<ScrollNotification>(
                                      onNotification: (notification) {
                                        if (notification is ScrollStartNotification &&
                                            notification.dragDetails != null) {
                                          _userDraggingLyrics = true;
                                          _userScrolledLyricsUntil = DateTime.now()
                                              .add(const Duration(seconds: 4));
                                        } else if (notification
                                            is ScrollUpdateNotification &&
                                            notification.dragDetails != null) {
                                          _userScrolledLyricsUntil = DateTime.now()
                                              .add(const Duration(seconds: 4));
                                          // BouncingScrollPhysics overscrolls into negative pixels!
                                          // Pull down smoothly at top of lyrics -> close back to Player!
                                          if (notification.metrics.pixels < -48) {
                                            _backToPlayerPage();
                                            return true;
                                          }
                                        } else if (notification
                                            is ScrollEndNotification) {
                                          _userDraggingLyrics = false;
                                        }
                                        return false;
                                      },
                                      child: SingleChildScrollView(
                                        controller: _lyricsScrollController,
                                        physics: const BouncingScrollPhysics(
                                          parent: AlwaysScrollableScrollPhysics(),
                                        ),
                                        padding: EdgeInsets.symmetric(
                                            vertical: verticalPad),
                                        child: Column(
                                          children: List.generate(
                                            lyrics.lines.length,
                                            (i) {
                                              final line = lyrics.lines[i];
                                              final isActive = i == activeIdx;
                                              return GestureDetector(
                                                key: _lyricLineKeys[i],
                                                onTap: line.timestamp != null
                                                    ? () {
                                                        _userScrolledLyricsUntil =
                                                            DateTime
                                                                .fromMillisecondsSinceEpoch(
                                                                    0);
                                                        music.seek(
                                                            line.timestamp!);
                                                      }
                                                    : null,
                                                child: Container(
                                                  width: double.infinity,
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      vertical: 10,
                                                      horizontal: 6),
                                                  child: Text(
                                                    line.text,
                                                    textAlign: TextAlign.center,
                                                    style: TextStyle(
                                                      fontSize:
                                                          isActive ? 20.5 : 15.5,
                                                      fontWeight: isActive
                                                          ? FontWeight.w800
                                                          : FontWeight.w500,
                                                      color: isActive
                                                          ? skin.accentColor
                                                          : AppTheme.textPrimary
                                                              .withValues(
                                                                  alpha: 0.50),
                                                      height: 1.45,
                                                    ),
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                );
                              },
                            )
                          : NotificationListener<ScrollNotification>(
                              onNotification: (notification) {
                                if (notification is ScrollUpdateNotification &&
                                    notification.dragDetails != null &&
                                    notification.metrics.pixels < -48) {
                                  _backToPlayerPage();
                                  return true;
                                }
                                return false;
                              },
                              child: ListView.builder(
                                physics: const BouncingScrollPhysics(
                                  parent: AlwaysScrollableScrollPhysics(),
                                ),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                itemCount: lyrics.lines.length,
                                itemBuilder: (_, i) {
                                  return Padding(
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 6),
                                    child: Text(
                                      lyrics.lines[i].text,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        height: 1.55,
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
            ),
          ),
          const SizedBox(height: 12),

          // Compact Playback Bar inside Lyrics Page
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.skip_previous_rounded, size: 32),
                onPressed: music.previous,
              ),
              const SizedBox(width: 14),
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: skin.accentColor,
                ),
                child: IconButton(
                  icon: Icon(
                    music.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    color: Colors.black,
                    size: 30,
                  ),
                  onPressed: music.togglePlayPause,
                ),
              ),
              const SizedBox(width: 14),
              IconButton(
                icon: const Icon(Icons.skip_next_rounded, size: 32),
                onPressed: music.next,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _quickAction({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    required Color activeColor,
    bool active = false,
  }) {
    final color = active ? activeColor : AppTheme.textSecondary;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(fontSize: 11, color: color),
            ),
          ],
        ),
      ),
    );
  }

  void _showMultiSourceLyricsSheet(
    BuildContext context,
    MusicProvider music,
    Track track,
  ) {
    final titleCtrl = TextEditingController(text: track.title);
    final artistCtrl = TextEditingController(
      text: track.artist == 'Unknown Artist' ? '' : track.artist,
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surfaceDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        List<OnlineLyricsCandidate> results = [];
        bool loading = true;
        bool started = false;

        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            Future<void> runSearch() async {
              setSheetState(() => loading = true);
              final found = await music.searchOnlineLyricsCandidates(
                title: titleCtrl.text.trim(),
                artist: artistCtrl.text.trim(),
                album: track.album,
                duration: track.duration,
              );
              if (ctx.mounted) {
                setSheetState(() {
                  results = found;
                  loading = false;
                });
              }
            }

            if (!started) {
              started = true;
              WidgetsBinding.instance.addPostFrameCallback((_) => runSearch());
            }

            final accent = Theme.of(ctx).colorScheme.primary;

            return DraggableScrollableSheet(
              initialChildSize: 0.78,
              minChildSize: 0.5,
              maxChildSize: 0.94,
              expand: false,
              builder: (_, scrollCtrl) => SafeArea(
                child: Padding(
                  padding: EdgeInsets.only(
                    left: 16,
                    right: 16,
                    top: 12,
                    bottom: MediaQuery.of(ctx).viewInsets.bottom + 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.28),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const Text(
                        'ค้นหาเนื้อเพลงจากหลายแหล่ง',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: LyricsService.supportedSources
                            .map(
                              (src) => Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: accent.withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Text(
                                  src,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: accent,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: titleCtrl,
                              decoration: const InputDecoration(
                                labelText: 'ชื่อเพลง',
                                isDense: true,
                              ),
                              onSubmitted: (_) => runSearch(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: artistCtrl,
                              decoration: const InputDecoration(
                                labelText: 'ศิลปิน',
                                isDense: true,
                              ),
                              onSubmitted: (_) => runSearch(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: loading ? null : runSearch,
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 12),
                              minimumSize: Size.zero,
                            ),
                            child: const Icon(Icons.search_rounded, size: 20),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: loading
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircularProgressIndicator(color: accent),
                                    const SizedBox(height: 12),
                                    const Text(
                                      'กำลังค้นหาพร้อมกันทั้ง 5 แหล่ง...',
                                      style: TextStyle(
                                          color: AppTheme.textSecondary),
                                    ),
                                  ],
                                ),
                              )
                            : results.isEmpty
                                ? const Center(
                                    child: Text(
                                      'ไม่พบเนื้อเพลงจากทั้ง 5 แหล่ง\nลองแก้ชื่อเพลงหรือศิลปินให้สั้นลงแล้วค้นหาใหม่ครับ',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          color: AppTheme.textSecondary),
                                    ),
                                  )
                                : ListView.separated(
                                    controller: scrollCtrl,
                                    physics: const BouncingScrollPhysics(),
                                    itemCount: results.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(height: 8),
                                    itemBuilder: (_, i) {
                                      final item = results[i];
                                      return Material(
                                        color: Colors.white
                                            .withValues(alpha: 0.05),
                                        borderRadius: BorderRadius.circular(14),
                                        child: InkWell(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          onTap: () async {
                                            await music
                                                .selectOnlineLyricsCandidate(
                                                    item);
                                            if (ctx.mounted) {
                                              Navigator.pop(ctx);
                                            }
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.all(12),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 7,
                                                          vertical: 2),
                                                      decoration: BoxDecoration(
                                                        color: accent.withValues(
                                                            alpha: 0.18),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(6),
                                                      ),
                                                      child: Text(
                                                        item.sourceName,
                                                        style: TextStyle(
                                                          fontSize: 10.5,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: accent,
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 6),
                                                    Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 7,
                                                          vertical: 2),
                                                      decoration: BoxDecoration(
                                                        color: (item.isSynced
                                                                ? Colors
                                                                    .greenAccent
                                                                : Colors
                                                                    .orangeAccent)
                                                            .withValues(
                                                                alpha: 0.16),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(6),
                                                      ),
                                                      child: Text(
                                                        item.isSynced
                                                            ? 'ซิงค์เวลา (LRC)'
                                                            : 'เนื้อเพลงปกติ',
                                                        style: TextStyle(
                                                          fontSize: 10,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: item.isSynced
                                                              ? Colors
                                                                  .greenAccent
                                                              : Colors
                                                                  .orangeAccent,
                                                        ),
                                                      ),
                                                    ),
                                                    const Spacer(),
                                                    if (item.durationSeconds !=
                                                        null)
                                                      Text(
                                                        _fmt(Duration(
                                                            seconds: item
                                                                .durationSeconds!)),
                                                        style: const TextStyle(
                                                          fontSize: 11,
                                                          color: AppTheme
                                                              .textSecondary,
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                                const SizedBox(height: 6),
                                                Text(
                                                  item.title.isNotEmpty
                                                      ? '${item.title}${item.artist.isNotEmpty ? ' — ${item.artist}' : ''}'
                                                      : track.title,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                if (item.previewLines
                                                    .isNotEmpty) ...[
                                                  const SizedBox(height: 4),
                                                  Text(
                                                    item.previewLines,
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 11.5,
                                                      color: AppTheme
                                                          .textSecondary,
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showQueueSheet(BuildContext context, MusicProvider music) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surfaceDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'คิวการเล่น (Up Next)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            Expanded(
              child: ListView.builder(
                physics: const BouncingScrollPhysics(),
                itemCount: music.queue.length,
                itemBuilder: (ctx, i) {
                  final t = music.queue[i];
                  final isCurrent = i == music.currentIndex;
                  return ListTile(
                    leading: TrackArtwork(track: t, size: 42, borderRadius: 8),
                    title: Text(
                      t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isCurrent
                            ? AppTheme.accentCyan
                            : AppTheme.textPrimary,
                        fontWeight:
                            isCurrent ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    subtitle: Text(
                      t.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    trailing: isCurrent
                        ? const Icon(Icons.equalizer_rounded,
                            color: AppTheme.accentCyan)
                        : null,
                    onTap: () {
                      music.playTracks(music.queue, startIndex: i);
                      Navigator.pop(ctx);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
