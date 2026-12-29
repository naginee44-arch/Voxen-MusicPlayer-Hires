import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/track.dart';
import '../providers/music_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/dnd_status_badge.dart';
import '../widgets/mini_player.dart';
import '../widgets/poweramp_morph_list.dart';
import '../widgets/skin_scaffold.dart';
import '../widgets/track_artwork.dart';
import '../widgets/track_popup_menu.dart';

enum _FolderSortMode {
  newestFirst,
  oldestFirst,
  titleAZ,
  artistAZ,
  albumAZ,
}

class _SubfolderInfo {
  final String name;
  final String fullPath;
  final int trackCount;
  final int subfolderCount;
  final Track? previewTrack;

  const _SubfolderInfo({
    required this.name,
    required this.fullPath,
    required this.trackCount,
    required this.subfolderCount,
    this.previewTrack,
  });
}

/// Hierarchical folder browser that lets the user drill into subfolders
/// and play songs at any folder level.
class FolderBrowserScreen extends StatefulWidget {
  final String rootTitle;
  final String rootPath;
  final String? initialPath;

  const FolderBrowserScreen({
    super.key,
    required this.rootTitle,
    required this.rootPath,
    this.initialPath,
  });

  @override
  State<FolderBrowserScreen> createState() => _FolderBrowserScreenState();
}

class _FolderBrowserScreenState extends State<FolderBrowserScreen> {
  late String _currentPath;
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  Offset? _swipePointerDown;
  bool _isSwipingBack = false;
  bool _isPinching = false;
  final Set<int> _activePointers = {};
  final ValueNotifier<double> _swipeBackXNotifier = ValueNotifier(0.0);
  bool _isMultiSelect = false;
  final Set<String> _selectedPaths = {};
  bool _showHiddenSubfolders = false;
  bool _isRefreshing = false;
  _FolderSortMode _sortMode = _FolderSortMode.newestFirst;

  Future<void> _refreshCurrentFolder(MusicProvider music) async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      final res = await music.rescanSubfolder(_currentPath);
      if (!mounted) return;
      final parts = <String>[];
      if (res.added > 0) parts.add('เพิ่มใหม่ ${res.added} เพลง');
      if (res.removed > 0) parts.add('ลบออก ${res.removed} เพลง');
      final summary = parts.isEmpty
          ? 'รีเฟรชแล้ว • รายการเป็นปัจจุบัน (${res.total} เพลง)'
          : 'รีเฟรชแล้ว • ${parts.join(', ')} (ทั้งหมด ${res.total} เพลง)';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(summary),
          duration: const Duration(seconds: 2),
        ),
      );
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _currentPath = _normalize(widget.initialPath ?? widget.rootPath);
    _loadSavedSortMode();
  }

  Future<void> _loadSavedSortMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final idx = prefs.getInt('voxen_folder_sort_v1');
      if (idx != null &&
          idx >= 0 &&
          idx < _FolderSortMode.values.length &&
          mounted) {
        setState(() => _sortMode = _FolderSortMode.values[idx]);
      }
    } catch (_) {}
  }

  Future<void> _setSortMode(_FolderSortMode mode) async {
    if (_sortMode == mode) return;
    setState(() => _sortMode = mode);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('voxen_folder_sort_v1', mode.index);
    } catch (_) {}
  }

  void _sortTracks(List<Track> list) {
    switch (_sortMode) {
      case _FolderSortMode.newestFirst:
        list.sort((a, b) {
          final da = a.dateAdded ?? DateTime.fromMillisecondsSinceEpoch(0);
          final db = b.dateAdded ?? DateTime.fromMillisecondsSinceEpoch(0);
          return db.compareTo(da);
        });
        break;
      case _FolderSortMode.oldestFirst:
        list.sort((a, b) {
          final da = a.dateAdded ?? DateTime.fromMillisecondsSinceEpoch(0);
          final db = b.dateAdded ?? DateTime.fromMillisecondsSinceEpoch(0);
          return da.compareTo(db);
        });
        break;
      case _FolderSortMode.titleAZ:
        list.sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        break;
      case _FolderSortMode.artistAZ:
        list.sort(
            (a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()));
        break;
      case _FolderSortMode.albumAZ:
        list.sort(
            (a, b) => a.album.toLowerCase().compareTo(b.album.toLowerCase()));
        break;
    }
  }

  String _sortModeLabel(_FolderSortMode mode) {
    switch (mode) {
      case _FolderSortMode.newestFirst:
        return 'ใหม่สุด → เก่าสุด';
      case _FolderSortMode.oldestFirst:
        return 'เก่าสุด → ใหม่สุด';
      case _FolderSortMode.titleAZ:
        return 'ชื่อเพลงตามแท็ก (A-Z)';
      case _FolderSortMode.artistAZ:
        return 'ศิลปิน (A-Z)';
      case _FolderSortMode.albumAZ:
        return 'อัลบั้ม (A-Z)';
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _swipeBackXNotifier.dispose();
    super.dispose();
  }

  String _normalize(String path) {
    final cleaned = p.normalize(path);
    if (cleaned.length > 1 &&
        (cleaned.endsWith('/') || cleaned.endsWith('\\'))) {
      return cleaned.substring(0, cleaned.length - 1);
    }
    return cleaned;
  }

  bool get _isAtRoot => _currentPath == _normalize(widget.rootPath);

  void _goUpOneLevel() {
    if (_isAtRoot) return;
    final parent = _normalize(p.dirname(_currentPath));
    final rootNorm = _normalize(widget.rootPath);
    _searchCtrl.clear();
    setState(() {
      _searchQuery = '';
      _currentPath = parent.length >= rootNorm.length ? parent : rootNorm;
    });
  }

  List<String> _breadcrumbs() {
    final rootNorm = _normalize(widget.rootPath);
    if (_currentPath == rootNorm) return [widget.rootTitle];
    final rel = p.relative(_currentPath, from: rootNorm);
    final parts = p.split(rel).where((s) => s.isNotEmpty && s != '.').toList();
    return [widget.rootTitle, ...parts];
  }

  void _jumpToBreadcrumb(int index) {
    final rootNorm = _normalize(widget.rootPath);
    _searchCtrl.clear();
    if (index == 0) {
      setState(() {
        _searchQuery = '';
        _currentPath = rootNorm;
      });
      return;
    }
    final crumbs = _breadcrumbs();
    final subParts = crumbs.sublist(1, index + 1);
    setState(() {
      _searchQuery = '';
      _currentPath = _normalize(p.joinAll([rootNorm, ...subParts]));
    });
  }

  @override
  Widget build(BuildContext context) {
    final music = context.watch<MusicProvider>();
    final allInCurrent = music.tracksInFolder(_currentPath, includeHidden: true);
    final visibleInCurrent = List<Track>.from(music.tracksInFolder(_currentPath));
    _sortTracks(visibleInCurrent);

    // Split tracks into:
    // 1) Direct tracks inside _currentPath
    // 2) Immediate child subfolders (grouped by first path segment below _currentPath)
    final directTracks = <Track>[];
    final subfolderTracks = <String, List<Track>>{};
    final subfolderNestedDirs = <String, Set<String>>{};

    for (final track in allInCurrent) {
      final trackDir = _normalize(p.dirname(track.path));
      if (trackDir == _currentPath) {
        directTracks.add(track);
      } else {
        final rel = p.relative(trackDir, from: _currentPath);
        if (rel.startsWith('..')) continue;
        final parts = p.split(rel).where((s) => s.isNotEmpty && s != '.').toList();
        if (parts.isEmpty) {
          directTracks.add(track);
          continue;
        }
        final childName = parts.first;
        final childPath = _normalize(p.join(_currentPath, childName));
        subfolderTracks.putIfAbsent(childPath, () => []).add(track);
        if (parts.length > 1) {
          subfolderNestedDirs
              .putIfAbsent(childPath, () => <String>{})
              .add(parts[1]);
        }
      }
    }

    final q = _searchQuery.trim().toLowerCase();

    final allSubfolders = subfolderTracks.entries.map((e) {
      final list = e.value;
      return _SubfolderInfo(
        name: p.basename(e.key),
        fullPath: e.key,
        trackCount: list.length,
        subfolderCount: subfolderNestedDirs[e.key]?.length ?? 0,
        previewTrack: list.isNotEmpty ? list.first : null,
      );
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    final hiddenInHereCount =
        allSubfolders.where((s) => music.isSubfolderHidden(s.fullPath)).length;

    // When searching inside a folder, also match deep nested subfolders + all tracks under _currentPath!
    List<_SubfolderInfo> subfolders;
    List<Track> visibleTracks;
    if (q.isEmpty) {
      subfolders = _showHiddenSubfolders
          ? allSubfolders
          : allSubfolders
              .where((s) => !music.isSubfolderHidden(s.fullPath))
              .toList();
      visibleTracks = List<Track>.from(directTracks);
      _sortTracks(visibleTracks);
    } else {
      final deepSubCounts = <String, int>{};
      for (final track in allInCurrent) {
        String dir = _normalize(p.dirname(track.path));
        while (dir.length > _currentPath.length &&
            dir.startsWith('$_currentPath${p.separator}')) {
          deepSubCounts[dir] = (deepSubCounts[dir] ?? 0) + 1;
          final parent = _normalize(p.dirname(dir));
          if (parent == dir) break;
          dir = parent;
        }
      }
      subfolders = deepSubCounts.entries
          .where((e) =>
              (_showHiddenSubfolders || !music.isSubfolderHidden(e.key)) &&
              (p.basename(e.key).toLowerCase().contains(q) ||
                  e.key.toLowerCase().contains(q)))
          .map((e) => _SubfolderInfo(
                name: p.basename(e.key),
                fullPath: e.key,
                trackCount: e.value,
                subfolderCount: 0,
              ))
          .toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

      visibleTracks = visibleInCurrent
          .where((t) =>
              t.title.toLowerCase().contains(q) ||
              t.artist.toLowerCase().contains(q) ||
              t.album.toLowerCase().contains(q) ||
              t.format.toLowerCase().contains(q))
          .toList();
      _sortTracks(visibleTracks);
    }

    final accent = Theme.of(context).colorScheme.primary;
    final surface = Theme.of(context).colorScheme.surface;
    final crumbs = _breadcrumbs();
    final currentTitle = crumbs.last;

    return PopScope(
      canPop: _isAtRoot,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_isAtRoot) {
          _goUpOneLevel();
        }
      },
      child: SkinBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: () {
                if (_isAtRoot) {
                  Navigator.pop(context);
                } else {
                  _goUpOneLevel();
                }
              },
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  currentTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700),
                ),
                Text(
                  '${subfolders.isNotEmpty ? '${subfolders.length} โฟลเดอร์ย่อย • ' : ''}${visibleInCurrent.length} เพลง',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
            actions: [
              const DndStatusBadge(),
              IconButton(
                icon: _isRefreshing
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: accent,
                        ),
                      )
                    : const Icon(Icons.refresh_rounded),
                tooltip: 'รีเฟรชรายการในโฟลเดอร์นี้',
                onPressed: _isRefreshing
                    ? null
                    : () => _refreshCurrentFolder(music),
              ),
              if (hiddenInHereCount > 0 || _showHiddenSubfolders)
                IconButton(
                  icon: Icon(
                    _showHiddenSubfolders
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_outlined,
                    color: _showHiddenSubfolders ? accent : null,
                  ),
                  tooltip: _showHiddenSubfolders
                      ? 'ซ่อนโฟลเดอร์ย่อยที่ปิดไว้'
                      : 'แสดงโฟลเดอร์ย่อยที่ปิดไว้ ($hiddenInHereCount)',
                  onPressed: () {
                    setState(() {
                      _showHiddenSubfolders = !_showHiddenSubfolders;
                    });
                  },
                ),
              if (visibleTracks.isNotEmpty)
                IconButton(
                  icon: Icon(
                    _isMultiSelect
                        ? Icons.close_rounded
                        : Icons.checklist_rounded,
                    color: _isMultiSelect ? accent : null,
                  ),
                  tooltip: _isMultiSelect
                      ? 'ออกจากโหมดเลือกหลายเพลง'
                      : 'เลือกหลายเพลงเพิ่มเข้าเพลย์ลิสต์',
                  onPressed: () {
                    setState(() {
                      _isMultiSelect = !_isMultiSelect;
                      if (!_isMultiSelect) _selectedPaths.clear();
                    });
                  },
                ),
              if (visibleInCurrent.isNotEmpty && !_isMultiSelect)
                IconButton(
                  icon: Icon(
                    Icons.play_circle_fill_rounded,
                    color: accent,
                    size: 30,
                  ),
                  tooltip: 'เล่นทั้งหมดในโฟลเดอร์นี้',
                  onPressed: () =>
                      music.playTracks(visibleInCurrent, startIndex: 0),
                ),
            ],
          ),
          body: Column(
            children: [
              // Breadcrumb navigation bar when inside a subfolder
              if (crumbs.length > 1)
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: crumbs.length,
                    separatorBuilder: (_, _) => const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    itemBuilder: (_, idx) {
                      final isLast = idx == crumbs.length - 1;
                      return GestureDetector(
                        onTap: isLast ? null : () => _jumpToBreadcrumb(idx),
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: isLast
                                  ? accent.withValues(alpha: 0.18)
                                  : surface,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              crumbs[idx],
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: isLast
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: isLast
                                    ? accent
                                    : AppTheme.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              if (_isMultiSelect)
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 2, 16, 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: accent.withValues(alpha: 0.45)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'เลือกแล้ว ${_selectedPaths.length} เพลง',
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact),
                        onPressed: () {
                          setState(() {
                            if (_selectedPaths.length == visibleTracks.length) {
                              _selectedPaths.clear();
                            } else {
                              _selectedPaths
                                ..clear()
                                ..addAll(visibleTracks.map((t) => t.path));
                            }
                          });
                        },
                        child: Text(
                          _selectedPaths.length == visibleTracks.length
                              ? 'ไม่เลือก'
                              : 'เลือกทั้งหมด',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      const SizedBox(width: 4),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: _selectedPaths.isEmpty
                            ? null
                            : () async {
                                final picked = visibleTracks
                                    .where((t) =>
                                        _selectedPaths.contains(t.path))
                                    .toList();
                                final added =
                                    await AddToPlaylistSheet.showMultiple(
                                        context, picked);
                                if (added == true && mounted) {
                                  setState(() {
                                    _selectedPaths.clear();
                                    _isMultiSelect = false;
                                  });
                                }
                              },
                        icon: const Icon(Icons.playlist_add_rounded, size: 17),
                        label: Text(
                          'เพิ่ม (${_selectedPaths.length})',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              // Search Bar inside current folder (searches subfolders + songs)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  onTapOutside: (_) =>
                      FocusManager.instance.primaryFocus?.unfocus(),
                  decoration: InputDecoration(
                    hintText: 'ค้นหาโฟลเดอร์ย่อย หรือเพลงในโฟลเดอร์นี้...',
                    hintStyle: const TextStyle(
                        color: AppTheme.textSecondary, fontSize: 13.5),
                    prefixIcon: const Icon(Icons.search_rounded,
                        color: AppTheme.textSecondary),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: surface,
                    contentPadding: const EdgeInsets.symmetric(vertical: 0),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              // Sort selector bar (default: Newest -> Oldest)
              if (visibleTracks.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
                  child: Row(
                    children: [
                      PopupMenuButton<_FolderSortMode>(
                        color: AppTheme.surfaceElevated,
                        onSelected: _setSortMode,
                        itemBuilder: (_) => _FolderSortMode.values
                            .map(
                              (mode) => PopupMenuItem(
                                value: mode,
                                child: Row(
                                  children: [
                                    Icon(
                                      _sortMode == mode
                                          ? Icons.check_rounded
                                          : Icons.sort_rounded,
                                      size: 17,
                                      color: _sortMode == mode
                                          ? accent
                                          : AppTheme.textSecondary,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(_sortModeLabel(mode)),
                                  ],
                                ),
                              ),
                            )
                            .toList(),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.sort_rounded, size: 16, color: accent),
                            const SizedBox(width: 5),
                            Text(
                              'เรียงตาม: ${_sortModeLabel(_sortMode)}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppTheme.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 2),
                            const Icon(Icons.arrow_drop_down_rounded,
                                size: 18, color: AppTheme.textSecondary),
                          ],
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'ปรับขนาดรายการเพลง (ซูม 2 นิ้วได้)',
                        icon: Icon(
                          music.zoomLevel.index >= 5
                              ? Icons.grid_view_rounded
                              : Icons.view_agenda_outlined,
                          size: 19,
                          color: accent,
                        ),
                        onPressed: () {
                          final levels = SongListZoomLevel.values;
                          final next =
                              levels[(music.zoomLevel.index + 1) % levels.length];
                          music.setZoomLevel(next);
                        },
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (e) {
                    _activePointers.add(e.pointer);
                    if (_activePointers.length >= 2) {
                      _swipePointerDown = null;
                      _isSwipingBack = false;
                      if (_swipeBackXNotifier.value != 0) {
                        _swipeBackXNotifier.value = 0;
                      }
                      return;
                    }
                    _swipePointerDown = e.position;
                    _isSwipingBack = false;
                  },
                  onPointerMove: (e) {
                    if (_activePointers.length >= 2 ||
                        _isPinching ||
                        _swipePointerDown == null) {
                      return;
                    }
                    final dx = e.position.dx - _swipePointerDown!.dx;
                    final dy = e.position.dy - _swipePointerDown!.dy;
                    if (!_isSwipingBack && dx > 12 && dx > dy.abs() * 1.35) {
                      _isSwipingBack = true;
                    }
                    if (_isSwipingBack) {
                      // Pure 120fps ValueNotifier update — ZERO build()/sort() rebuilds!
                      _swipeBackXNotifier.value = dx.clamp(0.0, 160.0);
                    }
                  },
                  onPointerUp: (e) {
                    _activePointers.remove(e.pointer);
                    final dragX = _swipeBackXNotifier.value;
                    final wasSwiping = _isSwipingBack;
                    _swipePointerDown = null;
                    _isSwipingBack = false;
                    if (_swipeBackXNotifier.value != 0) {
                      _swipeBackXNotifier.value = 0;
                    }
                    if (wasSwiping && dragX > 55) {
                      HapticFeedback.lightImpact();
                      if (_isAtRoot) {
                        Navigator.pop(context);
                      } else {
                        _goUpOneLevel();
                      }
                    }
                  },
                  onPointerCancel: (e) {
                    _activePointers.remove(e.pointer);
                    _swipePointerDown = null;
                    _isSwipingBack = false;
                    if (_swipeBackXNotifier.value != 0) {
                      _swipeBackXNotifier.value = 0;
                    }
                  },
                  child: ValueListenableBuilder<double>(
                    valueListenable: _swipeBackXNotifier,
                    builder: (_, dragX, listChild) {
                      return Stack(
                        children: [
                          AnimatedContainer(
                            duration: _isSwipingBack
                                ? Duration.zero
                                : const Duration(milliseconds: 160),
                            curve: Curves.easeOutCubic,
                            transform:
                                Matrix4.translationValues(dragX * 0.52, 0, 0),
                            child: listChild,
                          ),
                          if (dragX > 14)
                            Positioned(
                              left: 10,
                              top: 0,
                              bottom: 0,
                              child: Center(
                                child: Opacity(
                                  opacity:
                                      ((dragX - 14) / 41).clamp(0.0, 1.0),
                                  child: Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: dragX > 55 ? accent : surface,
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black
                                              .withValues(alpha: 0.4),
                                          blurRadius: 10,
                                        ),
                                      ],
                                    ),
                                    child: Icon(
                                      Icons.arrow_back_rounded,
                                      size: 20,
                                      color: dragX > 55
                                          ? Colors.black
                                          : AppTheme.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                    child: RepaintBoundary(
                      child: RefreshIndicator(
                        color: accent,
                        onRefresh: () => _refreshCurrentFolder(music),
                        child: (subfolders.isEmpty && visibleTracks.isEmpty)
                            ? ListView(
                                physics: const AlwaysScrollableScrollPhysics(
                                  parent: BouncingScrollPhysics(),
                                ),
                                children: [
                                  SizedBox(
                                    height: MediaQuery.of(context).size.height *
                                        0.5,
                                    child: Center(
                                      child: Text(
                                        q.isNotEmpty
                                            ? 'ไม่พบโฟลเดอร์หรือเพลงที่ตรงกับคำค้นหา'
                                            : 'ไม่พบเพลงในโฟลเดอร์นี้',
                                        style: const TextStyle(
                                            color: AppTheme.textSecondary),
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : (subfolders.isEmpty &&
                                    visibleTracks.isNotEmpty &&
                                    !_isMultiSelect)
                                ? PowerampMorphList(
                                  tracks: visibleTracks,
                                  zoomLevel: music.zoomLevel,
                                  currentTrackPath: music.currentTrack?.path,
                                  onZoomLevelChanged: music.setZoomLevel,
                                  onPinchingChanged: (pinching) {
                                    if (_isPinching != pinching) {
                                      setState(() => _isPinching = pinching);
                                    }
                                  },
                                  onTrackTap: (index) {
                                    FocusManager.instance.primaryFocus
                                        ?.unfocus();
                                    music.playTracks(visibleTracks,
                                        startIndex: index);
                                  },
                                  onTrackLongPress: (track) {
                                    HapticFeedback.mediumImpact();
                                    AddToPlaylistSheet.show(context, track);
                                  },
                                  menuBuilder: (track,
                                          {double iconSize = 22}) =>
                                      TrackPopupMenu(
                                    track: track,
                                    iconSize: iconSize,
                                  ),
                                )
                              : ListView.builder(
                                  physics: const BouncingScrollPhysics(
                                    parent: AlwaysScrollableScrollPhysics(),
                                  ),
                                  padding:
                                      const EdgeInsets.fromLTRB(12, 6, 12, 20),
                                  itemCount:
                                      subfolders.length + visibleTracks.length,
                                  itemBuilder: (context, index) {
                                    if (index < subfolders.length) {
                                      return _buildSubfolderCard(
                                        context: context,
                                        music: music,
                                        sub: subfolders[index],
                                        accent: accent,
                                      );
                                    }

                                    final trackIndex =
                                        index - subfolders.length;
                                    final track = visibleTracks[trackIndex];
                                    final isPlayingThis =
                                        music.currentTrack?.path == track.path;
                                    final isChecked =
                                        _selectedPaths.contains(track.path);

                                    return Container(
                                      color: (_isMultiSelect && isChecked)
                                          ? accent.withValues(alpha: 0.12)
                                          : Colors.transparent,
                                      child: ListTile(
                                        contentPadding: EdgeInsets.only(
                                          left: _isMultiSelect ? 0 : 6,
                                          right: 6,
                                          top: 2,
                                          bottom: 2,
                                        ),
                                        leading: _isMultiSelect
                                            ? Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Checkbox(
                                                    value: isChecked,
                                                    activeColor: accent,
                                                    checkColor: Colors.black,
                                                    onChanged: (_) {
                                                      setState(() {
                                                        if (isChecked) {
                                                          _selectedPaths.remove(
                                                              track.path);
                                                        } else {
                                                          _selectedPaths
                                                              .add(track.path);
                                                        }
                                                      });
                                                    },
                                                  ),
                                                  TrackArtwork(
                                                      track: track,
                                                      size: 44,
                                                      borderRadius: 10),
                                                ],
                                              )
                                            : TrackArtwork(
                                                track: track,
                                                size: 48,
                                                borderRadius: 10),
                                        title: Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                track.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: isPlayingThis
                                                      ? accent
                                                      : AppTheme.textPrimary,
                                                  fontWeight: isPlayingThis
                                                      ? FontWeight.w700
                                                      : FontWeight.w500,
                                                ),
                                              ),
                                            ),
                                            if (track.showNewBadge) ...[
                                              const SizedBox(width: 6),
                                              const NewTrackBadge(
                                                  compact: true),
                                            ],
                                          ],
                                        ),
                                        subtitle: Row(
                                          children: [
                                            FormatBadge(track: track),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: Text(
                                                track.artist,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  color: AppTheme.textSecondary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        trailing: _isMultiSelect
                                            ? null
                                            : TrackPopupMenu(track: track),
                                        onTap: () {
                                          if (_isMultiSelect) {
                                            setState(() {
                                              if (isChecked) {
                                                _selectedPaths
                                                    .remove(track.path);
                                              } else {
                                                _selectedPaths.add(track.path);
                                              }
                                            });
                                          } else {
                                            music.playTracks(visibleTracks,
                                                startIndex: trackIndex);
                                          }
                                        },
                                        onLongPress: () {
                                          HapticFeedback.mediumImpact();
                                          AddToPlaylistSheet.show(
                                              context, track);
                                        },
                                      ),
                                    );
                                  },
                                ),
                      ),
                    ),
                  ),
                ),
              ),
              const MiniPlayer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSubfolderCard({
    required BuildContext context,
    required MusicProvider music,
    required _SubfolderInfo sub,
    required Color accent,
  }) {
    final isHidden = music.isSubfolderHidden(sub.fullPath);
    return Opacity(
      opacity: isHidden ? 0.55 : 1.0,
      child: Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          leading: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: (isHidden ? AppTheme.textSecondary : accent)
                  .withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              isHidden ? Icons.folder_off_outlined : Icons.folder_rounded,
              color: isHidden ? AppTheme.textSecondary : accent,
              size: 26,
            ),
          ),
          title: Text(
            sub.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            isHidden
                ? 'ปิดซ่อนอยู่ (${sub.trackCount} เพลง)'
                : (sub.subfolderCount > 0
                    ? '${sub.subfolderCount} โฟลเดอร์ย่อย • ${sub.trackCount} เพลง'
                    : '${sub.trackCount} เพลง'),
            style: const TextStyle(
              fontSize: 12,
              color: AppTheme.textSecondary,
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Switch(
                value: !isHidden,
                activeThumbColor: accent,
                onChanged: (visible) async {
                  await music.toggleSubfolderVisibility(
                    sub.fullPath,
                    visible,
                  );
                  if (!visible && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('ปิดซ่อนโฟลเดอร์ "${sub.name}" แล้ว'),
                        action: SnackBarAction(
                          label: 'เลิกทำ',
                          onPressed: () {
                            music.toggleSubfolderVisibility(
                              sub.fullPath,
                              true,
                            );
                          },
                        ),
                      ),
                    );
                  }
                },
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
          onTap: () {
            _searchCtrl.clear();
            setState(() {
              _searchQuery = '';
              _currentPath = sub.fullPath;
            });
          },
        ),
      ),
    );
  }
}

