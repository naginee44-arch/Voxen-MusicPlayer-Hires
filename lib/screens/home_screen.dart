import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../providers/music_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/dnd_status_badge.dart';
import '../widgets/marquee_text.dart';
import '../widgets/mini_player.dart';
import '../widgets/poweramp_morph_list.dart';
import '../widgets/skin_scaffold.dart';
import '../widgets/track_info_sheet.dart';
import '../widgets/track_popup_menu.dart';
import '../widgets/update_dialog.dart';
import 'equalizer_screen.dart';
import 'folder_browser_screen.dart';
import 'library_category_screen.dart';
import 'playlist_detail_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedTab = 0;
  final PageController _tabPageController = PageController();
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _folderSearchController = TextEditingController();
  String _folderSearchQuery = '';
  bool _isPinchingSongs = false;
  final Set<int> _homePointers = {};
  bool _isMultiSelectSongs = false;
  final Set<String> _selectedSongPaths = {};

  String _zoomLevelLabel(SongListZoomLevel level) {
    switch (level) {
      case SongListZoomLevel.textGrid2:
        return 'เล็กสุด (2 คอลัมน์ ข้อความ)';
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
  void dispose() {
    _tabPageController.dispose();
    _searchController.dispose();
    _folderSearchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final music = context.watch<MusicProvider>();

    final titles = [
      'Voxen MusicPlayer-Hires',
      'โฟลเดอร์เพลง',
      'เพลย์ลิสต์',
      'Equalizer & เสียง',
    ];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        // Move app to background instead of destroying Activity -> music keeps playing & no white screen on resume!
        await music.moveToBackground();
      },
      child: SkinBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: MarqueeText(
            titles[_selectedTab],
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
          actions: [
            const DndStatusBadge(),
            IconButton(
              icon: const Icon(Icons.system_update_rounded),
              tooltip: 'เช็คอัปเดตแอป',
              onPressed: () => UpdateCheckDialog.show(context),
            ),
            IconButton(
              icon: const Icon(Icons.settings_rounded),
              tooltip: 'ตั้งค่าทั้งหมด',
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const SettingsScreen(),
                  ),
                );
              },
            ),
          if (_selectedTab == 0)
            IconButton(
              icon: Icon(
                _isMultiSelectSongs
                    ? Icons.close_rounded
                    : Icons.checklist_rounded,
                color: _isMultiSelectSongs
                    ? Theme.of(context).colorScheme.primary
                    : null,
              ),
              tooltip: _isMultiSelectSongs
                  ? 'ออกจากโหมดเลือกหลายเพลง'
                  : 'เลือกหลายเพลงเพื่อเพิ่มเข้าเพลย์ลิสต์',
              onPressed: () {
                setState(() {
                  _isMultiSelectSongs = !_isMultiSelectSongs;
                  if (!_isMultiSelectSongs) _selectedSongPaths.clear();
                });
              },
            ),
          if (_selectedTab == 0 || _selectedTab == 1)
            IconButton(
              icon: music.isScanning
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
              tooltip: 'สแกนเพลงใหม่',
              onPressed: music.isScanning ? null : music.rescanLibrary,
            ),
          if (_selectedTab == 1)
            IconButton(
              icon: Icon(Icons.create_new_folder_outlined,
                  color: Theme.of(context).colorScheme.primary),
              tooltip: 'เพิ่มโฟลเดอร์',
              onPressed: () async {
                final added = await music.addFolderViaPicker();
                if (added && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('เพิ่มโฟลเดอร์และสแกนเพลงแล้ว')),
                  );
                }
              },
            ),
          if (_selectedTab == 2)
            IconButton(
              icon: Icon(Icons.playlist_add_rounded,
                  color: Theme.of(context).colorScheme.primary),
              tooltip: 'สร้างเพลย์ลิสต์ใหม่',
              onPressed: () => _showCreatePlaylistDialog(context, music),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Listener(
              onPointerDown: (e) {
                _homePointers.add(e.pointer);
                if (_homePointers.length >= 2 && !_isPinchingSongs) {
                  setState(() => _isPinchingSongs = true);
                }
              },
              onPointerUp: (e) {
                _homePointers.remove(e.pointer);
                if (_homePointers.isEmpty && _isPinchingSongs) {
                  setState(() => _isPinchingSongs = false);
                }
              },
              onPointerCancel: (e) {
                _homePointers.remove(e.pointer);
                if (_homePointers.isEmpty && _isPinchingSongs) {
                  setState(() => _isPinchingSongs = false);
                }
              },
              child: PageView(
                controller: _tabPageController,
                physics: (_isPinchingSongs || _homePointers.length >= 2)
                    ? const NeverScrollableScrollPhysics()
                    : const BouncingScrollPhysics(),
                onPageChanged: (i) {
                  if (_selectedTab != i) {
                    setState(() => _selectedTab = i);
                  }
                },
                children: [
                  _KeepAliveTab(child: _buildSongsTab(context, music)),
                  _KeepAliveTab(child: _buildFoldersTab(context, music)),
                  _KeepAliveTab(child: _buildPlaylistsTab(context, music)),
                  const _KeepAliveTab(
                    child: EqualizerScreen(embeddedInTab: true),
                  ),
                ],
              ),
            ),
          ),
          const MiniPlayer(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedTab,
        onDestinationSelected: (i) {
          setState(() => _selectedTab = i);
          _tabPageController.animateToPage(
            i,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
          );
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.music_note_outlined),
            selectedIcon: Icon(Icons.music_note_rounded),
            label: 'เพลง',
          ),
          NavigationDestination(
            icon: Icon(Icons.folder_outlined),
            selectedIcon: Icon(Icons.folder_rounded),
            label: 'โฟลเดอร์',
          ),
          NavigationDestination(
            icon: Icon(Icons.queue_music_outlined),
            selectedIcon: Icon(Icons.queue_music_rounded),
            label: 'เพลย์ลิสต์',
          ),
          NavigationDestination(
            icon: Icon(Icons.equalizer_outlined),
            selectedIcon: Icon(Icons.equalizer_rounded),
            label: 'EQ & เสียง',
          ),
        ],
      ),
      ),
      ),
    );
  }

  // ==================== TAB 1: ALL SONGS ====================

  Widget _buildSongsTab(BuildContext context, MusicProvider music) {
    final tracks = music.filteredTracks;

    return Column(
      children: [
        if (music.notificationPermissionDenied)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.hiResGold.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: AppTheme.hiResGold.withValues(alpha: 0.5)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.notifications_active_outlined,
                      size: 18, color: AppTheme.hiResGold),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'เปิดแจ้งเตือนเพื่อให้ตัวควบคุมขึ้นแถบสถานะ & หน้าจอล็อก',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: AppTheme.hiResGold,
                    ),
                    onPressed: () =>
                        music.checkAndRequestNotificationPermission(
                            openSettingsIfDenied: true),
                    child: const Text('เปิดสิทธิ์',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: TextField(
            controller: _searchController,
            onChanged: music.setSearchQuery,
            onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
            decoration: InputDecoration(
              hintText: 'ค้นหาชื่อเพลง, ศิลปิน, อัลบั้ม, FLAC...',
              hintStyle: const TextStyle(color: AppTheme.textSecondary, fontSize: 14),
              prefixIcon: const Icon(Icons.search_rounded, color: AppTheme.textSecondary),
              suffixIcon: music.searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      onPressed: () {
                        _searchController.clear();
                        music.setSearchQuery('');
                      },
                    )
                  : null,
              filled: true,
              fillColor: Theme.of(context).colorScheme.surface,
              contentPadding: const EdgeInsets.symmetric(vertical: 0),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        if (tracks.isNotEmpty) ...[
          // Quick Category Strip: Most Played, Recently Added, Artists, Albums, Favorites
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _categoryChip(
                  context,
                  icon: Icons.local_fire_department_rounded,
                  label: 'เล่นบ่อยสุด',
                  color: Colors.orangeAccent,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const PlaylistDetailScreen(
                          title: 'เล่นบ่อยสุด',
                          isMostPlayed: true,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 8),
                _categoryChip(
                  context,
                  icon: Icons.schedule_rounded,
                  label: 'เพิ่มมาล่าสุด (${music.recentlyAddedTracks.length})',
                  color: AppTheme.accentCyan,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const PlaylistDetailScreen(
                          title: 'เพลงที่เพิ่มมาใหม่',
                          isRecentlyAdded: true,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 8),
                _categoryChip(
                  context,
                  icon: Icons.person_outline_rounded,
                  label: 'ศิลปิน (${music.tracksByArtist.length})',
                  color: AppTheme.accentPurple,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const LibraryCategoryScreen(
                          mode: CategoryBrowseMode.artists,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 8),
                _categoryChip(
                  context,
                  icon: Icons.album_outlined,
                  label: 'อัลบั้ม (${music.tracksByAlbum.length})',
                  color: AppTheme.hiResGold,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const LibraryCategoryScreen(
                          mode: CategoryBrowseMode.albums,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 8),
                _categoryChip(
                  context,
                  icon: Icons.favorite_rounded,
                  label: 'เพลงโปรด (${music.favoriteTracks.length})',
                  color: Colors.pinkAccent,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const PlaylistDetailScreen(
                          title: 'เพลงโปรด',
                          isFavorites: true,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            child: Row(
              children: [
                PopupMenuButton<TrackSortMode>(
                  color: AppTheme.surfaceElevated,
                  onSelected: music.setSortMode,
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: TrackSortMode.recentlyAdded,
                      child: Text('เรียงตาม: เพิ่มมาใหม่ล่าสุด'),
                    ),
                    PopupMenuItem(
                      value: TrackSortMode.title,
                      child: Text('เรียงตาม: ชื่อเพลง (A-Z)'),
                    ),
                    PopupMenuItem(
                      value: TrackSortMode.artist,
                      child: Text('เรียงตาม: ศิลปิน'),
                    ),
                    PopupMenuItem(
                      value: TrackSortMode.album,
                      child: Text('เรียงตาม: อัลบั้ม'),
                    ),
                  ],
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.sort_rounded,
                          size: 16, color: AppTheme.accentCyan),
                      const SizedBox(width: 4),
                      Text(
                        _sortModeLabel(music.sortMode),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                // Quick Zoom Level Selector (7 Poweramp levels, also 2-finger pinch!)
                PopupMenuButton<SongListZoomLevel>(
                  color: AppTheme.surfaceElevated,
                  tooltip: 'ขนาดมุมมองรายการ (หรือใช้ 2 นิ้วซูม 1 ครั้ง = 1 ขนาด)',
                  onSelected: music.setZoomLevel,
                  itemBuilder: (_) => SongListZoomLevel.values
                      .map(
                        (lvl) => PopupMenuItem(
                          value: lvl,
                          child: Row(
                            children: [
                              Icon(
                                _zoomLevelIcon(lvl),
                                size: 18,
                                color: music.zoomLevel == lvl
                                    ? AppTheme.accentCyan
                                    : null,
                              ),
                              const SizedBox(width: 8),
                              Text(_zoomLevelLabel(lvl)),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Icon(
                      _zoomLevelIcon(music.zoomLevel),
                      size: 20,
                      color: AppTheme.accentCyan,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () async {
                    if (!music.shuffleEnabled) {
                      await music.toggleShuffle();
                    }
                    final startIdx = tracks.length > 1
                        ? math.Random().nextInt(tracks.length)
                        : 0;
                    await music.playTracks(tracks, startIndex: startIdx);
                  },
                  icon: const Icon(Icons.shuffle_rounded, size: 16),
                  label: const Text('สุ่มเล่น'),
                ),
              ],
            ),
          ),
        ],
        Expanded(
          child: music.isScanning
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: ValueListenableBuilder<ScanProgress>(
                      valueListenable: music.scanProgressNotifier,
                      builder: (_, prog, _) {
                        final pct = prog.fraction != null
                            ? '${(prog.fraction! * 100).round()}%'
                            : '';
                        return SkinSurface(
                          padding: const EdgeInsets.all(20),
                          borderRadius: 20,
                          elevated: true,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.library_music_rounded,
                                size: 38,
                                color: AppTheme.accentCyan,
                              ),
                              const SizedBox(height: 12),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'กำลังสแกนไฟล์เพลง...',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    prog.total > 0
                                        ? '${prog.processed} / ${prog.total} ($pct)'
                                        : 'กำลังค้นหา...',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.accentCyan,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: LinearProgressIndicator(
                                  value: prog.fraction,
                                  minHeight: 8,
                                  backgroundColor:
                                      Colors.white.withValues(alpha: 0.12),
                                  valueColor:
                                      const AlwaysStoppedAnimation<Color>(
                                    AppTheme.accentCyan,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                prog.currentFile,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                )
              : tracks.isEmpty
                  ? _buildEmptyLibraryState(context, music)
                  : _isMultiSelectSongs
                      ? Column(
                          children: [
                            Container(
                              margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: Theme.of(context)
                                    .colorScheme
                                    .primary
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .primary
                                      .withValues(alpha: 0.45),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'เลือกแล้ว ${_selectedSongPaths.length} เพลง',
                                      style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                  TextButton(
                                    style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact),
                                    onPressed: () {
                                      setState(() {
                                        if (_selectedSongPaths.length ==
                                            tracks.length) {
                                          _selectedSongPaths.clear();
                                        } else {
                                          _selectedSongPaths
                                            ..clear()
                                            ..addAll(
                                                tracks.map((t) => t.path));
                                        }
                                      });
                                    },
                                    child: Text(
                                      _selectedSongPaths.length == tracks.length
                                          ? 'ไม่เลือก'
                                          : 'เลือกทั้งหมด',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10),
                                    ),
                                    onPressed: _selectedSongPaths.isEmpty
                                        ? null
                                        : () async {
                                            final picked = tracks
                                                .where((t) => _selectedSongPaths
                                                    .contains(t.path))
                                                .toList();
                                            final added =
                                                await AddToPlaylistSheet
                                                    .showMultiple(
                                                        context, picked);
                                            if (added == true && mounted) {
                                              setState(() {
                                                _selectedSongPaths.clear();
                                                _isMultiSelectSongs = false;
                                              });
                                            }
                                          },
                                    icon: const Icon(Icons.playlist_add_rounded,
                                        size: 17),
                                    label: Text(
                                      'เพิ่ม (${_selectedSongPaths.length})',
                                      style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: ListView.builder(
                                physics: const BouncingScrollPhysics(
                                  parent: AlwaysScrollableScrollPhysics(),
                                ),
                                padding: const EdgeInsets.only(bottom: 16),
                                itemCount: tracks.length,
                                itemBuilder: (_, i) {
                                  final track = tracks[i];
                                  final checked =
                                      _selectedSongPaths.contains(track.path);
                                  final accent =
                                      Theme.of(context).colorScheme.primary;
                                  return Container(
                                    color: checked
                                        ? accent.withValues(alpha: 0.12)
                                        : Colors.transparent,
                                    child: CheckboxListTile(
                                      value: checked,
                                      activeColor: accent,
                                      checkColor: Colors.black,
                                      controlAffinity:
                                          ListTileControlAffinity.leading,
                                      title: Text(
                                        track.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600),
                                      ),
                                      subtitle: Text(
                                        '${track.artist} • ${track.format}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontSize: 12,
                                            color: AppTheme.textSecondary),
                                      ),
                                      onChanged: (_) {
                                        setState(() {
                                          if (checked) {
                                            _selectedSongPaths
                                                .remove(track.path);
                                          } else {
                                            _selectedSongPaths.add(track.path);
                                          }
                                        });
                                      },
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        )
                      : PowerampMorphList(
                      tracks: tracks,
                      zoomLevel: music.zoomLevel,
                      currentTrackPath: music.currentTrack?.path,
                      onZoomLevelChanged: music.setZoomLevel,
                      onPinchingChanged: (pinching) {
                        if (_isPinchingSongs != pinching) {
                          setState(() => _isPinchingSongs = pinching);
                        }
                      },
                      onTrackTap: (index) {
                        FocusManager.instance.primaryFocus?.unfocus();
                        music.playTracks(tracks, startIndex: index);
                      },
                      onTrackLongPress: (track) =>
                          TrackInfoSheet.show(context, track),
                      menuBuilder: (track, {double iconSize = 22}) =>
                          TrackPopupMenu(track: track, iconSize: iconSize),
                    ),
        ),
      ],
    );
  }

  IconData _zoomLevelIcon(SongListZoomLevel level) {
    switch (level) {
      case SongListZoomLevel.textGrid2:
        return Icons.view_column_rounded;
      case SongListZoomLevel.textList1:
        return Icons.view_headline_rounded;
      case SongListZoomLevel.compactList:
        return Icons.format_list_bulleted_rounded;
      case SongListZoomLevel.normalList:
        return Icons.view_list_rounded;
      case SongListZoomLevel.largeList:
        return Icons.view_agenda_outlined;
      case SongListZoomLevel.grid3:
        return Icons.apps_rounded;
      case SongListZoomLevel.grid2:
        return Icons.grid_view_rounded;
    }
  }


  String _sortModeLabel(TrackSortMode mode) {
    switch (mode) {
      case TrackSortMode.recentlyAdded:
        return 'เพิ่มมาใหม่ล่าสุด';
      case TrackSortMode.title:
        return 'ชื่อเพลง (A-Z)';
      case TrackSortMode.artist:
        return 'ศิลปิน';
      case TrackSortMode.album:
        return 'อัลบั้ม';
    }
  }

  Widget _categoryChip(
    BuildContext context, {
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return ActionChip(
      avatar: Icon(icon, size: 16, color: color),
      label: Text(
        label,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
      backgroundColor: Theme.of(context).colorScheme.surface,
      side: BorderSide(color: color.withValues(alpha: 0.35)),
      onPressed: onTap,
    );
  }

  Widget _buildEmptyLibraryState(BuildContext context, MusicProvider music) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: AppTheme.accentCyan.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.library_music_rounded,
                size: 52,
                color: AppTheme.accentCyan,
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'ยังไม่มีไฟล์เพลงในไลบรารี',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              'เลือกโฟลเดอร์ที่เก็บไฟล์ FLAC, MP3, WAV หรือ M4A ในเครื่องของคุณเพื่อเริ่มฟังเพลงได้เลย',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textSecondary, height: 1.4),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: () async {
                final added = await music.addFolderViaPicker();
                if (added && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('เพิ่มโฟลเดอร์และสแกนเพลงแล้ว')),
                  );
                }
              },
              icon: const Icon(Icons.folder_open_rounded),
              label: const Text('เลือกโฟลเดอร์เพลง'),
            ),
          ],
        ),
      ),
    );
  }

  // ==================== TAB 2: FOLDERS ====================

  Widget _buildFoldersTab(BuildContext context, MusicProvider music) {
    final q = _folderSearchQuery.trim().toLowerCase();

    final filteredRoots = q.isEmpty
        ? music.folders
        : music.folders.where((f) {
            final name = p.basename(f.path).toLowerCase();
            return name.contains(q) || f.path.toLowerCase().contains(q);
          }).toList();

    // When searching, also find matching nested subfolders across all enabled root folders!
    final matchingSubfolders = <({String name, String fullPath, String rootTitle, String rootPath, int count})>[];
    if (q.isNotEmpty) {
      final rootPaths = music.folders
          .where((f) => f.enabled)
          .map((f) => p.normalize(f.path))
          .toList();
      final seenDirs = <String, int>{};
      final dirToRoot = <String, String>{};

      for (final track in music.allTracks) {
        String dir = p.normalize(p.dirname(track.path));
        String? matchedRoot;
        for (final r in rootPaths) {
          if (dir == r || dir.startsWith('$r${p.separator}')) {
            matchedRoot = r;
            break;
          }
        }
        if (matchedRoot == null) continue;

        // Walk up intermediate subfolders up to (but excluding) matchedRoot
        while (dir.length > matchedRoot.length &&
            dir.startsWith('$matchedRoot${p.separator}')) {
          seenDirs[dir] = (seenDirs[dir] ?? 0) + 1;
          dirToRoot[dir] = matchedRoot;
          final parent = p.normalize(p.dirname(dir));
          if (parent == dir) break;
          dir = parent;
        }
      }

      for (final entry in seenDirs.entries) {
        final name = p.basename(entry.key);
        if (name.toLowerCase().contains(q) ||
            entry.key.toLowerCase().contains(q)) {
          final rPath = dirToRoot[entry.key]!;
          final rTitle = p.basename(rPath).isEmpty ? rPath : p.basename(rPath);
          matchingSubfolders.add((
            name: name,
            fullPath: entry.key,
            rootTitle: rTitle,
            rootPath: rPath,
            count: entry.value,
          ));
        }
      }
      matchingSubfolders.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        // Folder Search Bar (searches both main folders & nested subfolders!)
        TextField(
          controller: _folderSearchController,
          onChanged: (v) => setState(() => _folderSearchQuery = v),
          decoration: InputDecoration(
            hintText: 'ค้นหาโฟลเดอร์หลัก หรือโฟลเดอร์ย่อย...',
            hintStyle:
                const TextStyle(color: AppTheme.textSecondary, fontSize: 14),
            prefixIcon:
                const Icon(Icons.search_rounded, color: AppTheme.textSecondary),
            suffixIcon: _folderSearchQuery.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear_rounded, size: 18),
                    onPressed: () {
                      _folderSearchController.clear();
                      setState(() => _folderSearchQuery = '');
                    },
                  )
                : null,
            filled: true,
            fillColor: Theme.of(context).colorScheme.surface,
            contentPadding: const EdgeInsets.symmetric(vertical: 0),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(Icons.folder_special_rounded,
                    color: Theme.of(context).colorScheme.primary, size: 32),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'กำหนดโฟลเดอร์ที่จะเล่น',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'รองรับ FLAC, MP3, WAV, M4A, AAC, OGG, OPUS, ALAC',
                        style: TextStyle(
                            fontSize: 12, color: AppTheme.textSecondary),
                      ),
                    ],
                  ),
                ),
                FilledButton(
                  onPressed: () => music.addFolderViaPicker(),
                  child: const Text('เพิ่ม'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (music.folders.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 40),
            child: Center(
              child: Text(
                'ยังไม่ได้กำหนดโฟลเดอร์ กดปุ่ม "เพิ่ม" ด้านบน',
                style: TextStyle(color: AppTheme.textSecondary),
              ),
            ),
          )
        else if (filteredRoots.isEmpty && matchingSubfolders.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 40),
            child: Center(
              child: Text(
                'ไม่พบโฟลเดอร์ที่ตรงกับคำค้นหา',
                style: TextStyle(color: AppTheme.textSecondary),
              ),
            ),
          )
        else ...[
          if (matchingSubfolders.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                'โฟลเดอร์ย่อยที่พบ (${matchingSubfolders.length})',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.accentCyan,
                ),
              ),
            ),
            ...matchingSubfolders.map((sub) {
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  leading: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppTheme.accentCyan.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.subdirectory_arrow_right_rounded,
                      color: AppTheme.accentCyan,
                    ),
                  ),
                  title: Text(
                    sub.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${sub.count} เพลง • ${sub.fullPath}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 11.5, color: AppTheme.textSecondary),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => FolderBrowserScreen(
                          rootTitle: sub.rootTitle,
                          rootPath: sub.rootPath,
                          initialPath: sub.fullPath,
                        ),
                      ),
                    );
                  },
                ),
              );
            }),
            if (filteredRoots.isNotEmpty) const SizedBox(height: 10),
          ],
          ...filteredRoots.map((folder) {
            final count = music.tracksInFolder(folder.path).length;
            final folderName = p.basename(folder.path).isEmpty
                ? folder.path
                : p.basename(folder.path);

            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                leading: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: (folder.enabled
                            ? Theme.of(context).colorScheme.primary
                            : AppTheme.textSecondary)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.folder_rounded,
                    color: folder.enabled
                        ? Theme.of(context).colorScheme.primary
                        : AppTheme.textSecondary,
                  ),
                ),
                title: Text(
                  folderName,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      folder.path,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 11, color: AppTheme.textSecondary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      folder.enabled ? '$count เพลง' : 'ปิดการสแกนชั่วคราว',
                      style: TextStyle(
                        fontSize: 12,
                        color: folder.enabled
                            ? AppTheme.accentCyan
                            : AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch(
                      value: folder.enabled,
                      activeThumbColor: Theme.of(context).colorScheme.primary,
                      onChanged: (v) => music.toggleFolder(folder.path, v),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline,
                          color: Colors.redAccent, size: 20),
                      onPressed: () => music.removeFolder(folder.path),
                    ),
                  ],
                ),
                onTap: folder.enabled
                    ? () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => FolderBrowserScreen(
                              rootTitle: folderName,
                              rootPath: folder.path,
                            ),
                          ),
                        );
                      }
                    : null,
              ),
            );
          }),
        ],
      ],
    );
  }

  // ==================== TAB 3: PLAYLISTS ====================

  Widget _buildPlaylistsTab(BuildContext context, MusicProvider music) {
    return ListView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        // Most Played Category Card
        Card(
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            leading: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Colors.orangeAccent, Colors.deepOrangeAccent],
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.local_fire_department_rounded,
                  color: Colors.white),
            ),
            title: const Text(
              'เล่นบ่อยสุด (Most Played)',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              '${music.mostPlayedTracks.length} เพลง',
              style: const TextStyle(color: AppTheme.textSecondary),
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const PlaylistDetailScreen(
                    title: 'เล่นบ่อยสุด',
                    isMostPlayed: true,
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),

        // Recently Added Category Card
        Card(
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            leading: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppTheme.accentCyan, Colors.blueAccent],
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.schedule_rounded, color: Colors.black),
            ),
            title: const Text(
              'เพลงที่เพิ่มมาใหม่ (Recently Added)',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              '${music.recentlyAddedTracks.length} เพลง',
              style: const TextStyle(color: AppTheme.textSecondary),
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const PlaylistDetailScreen(
                    title: 'เพลงที่เพิ่มมาใหม่',
                    isRecentlyAdded: true,
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),

        // Favorites Card
        Card(
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            leading: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Colors.pinkAccent, Colors.deepPurpleAccent],
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.favorite_rounded, color: Colors.white),
            ),
            title: const Text(
              'เพลงโปรด (Favorites)',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              '${music.favoriteTracks.length} เพลง',
              style: const TextStyle(color: AppTheme.textSecondary),
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const PlaylistDetailScreen(
                    title: 'เพลงโปรด',
                    isFavorites: true,
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),

        // Import Poweramp Playlist Card
        Card(
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            leading: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppTheme.hiResGold.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppTheme.hiResGold.withValues(alpha: 0.45),
                ),
              ),
              child: const Icon(Icons.file_upload_outlined,
                  color: AppTheme.hiResGold),
            ),
            title: const Text(
              'นำเข้าเพลย์ลิสต์จาก Poweramp',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: const Text(
              'รองรับไฟล์ .m3u / .m3u8 / .pls',
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            ),
            trailing: FilledButton(
              onPressed: () async {
                final res = await music.importPowerampPlaylist();
                if (res != null && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'นำเข้า "${res.playlistName}" สำเร็จ (${res.matchedTrackPaths.length}/${res.totalEntries} เพลง)',
                      ),
                    ),
                  );
                }
              },
              child: const Text('นำเข้า'),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'เพลย์ลิสต์ของคุณ',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            TextButton.icon(
              onPressed: () => _showCreatePlaylistDialog(context, music),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('สร้างใหม่'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (music.playlists.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 32),
            child: Center(
              child: Text(
                'ยังไม่มีเพลย์ลิสต์ กดปุ่ม "สร้างใหม่" ด้านบน',
                style: TextStyle(color: AppTheme.textSecondary),
              ),
            ),
          )
        else
          ...music.playlists.map((pl) {
            final count = music.tracksForPlaylist(pl).length;
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                leading: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceElevated,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.queue_music_rounded,
                      color: AppTheme.accentCyan),
                ),
                title: Text(
                  pl.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  '$count เพลง',
                  style: const TextStyle(color: AppTheme.textSecondary),
                ),
                trailing: PopupMenuButton<String>(
                  color: AppTheme.surfaceElevated,
                  onSelected: (action) async {
                    if (action == 'export') {
                      final saved = await music.exportPlaylistToFile(pl);
                      if (saved && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                                'บันทึกไฟล์ "${pl.name}.m3u8" เรียบร้อยแล้ว'),
                          ),
                        );
                      }
                    } else if (action == 'rename') {
                      _showRenamePlaylistDialog(context, music, pl);
                    } else if (action == 'delete') {
                      music.deletePlaylist(pl.id);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'export',
                      child: Row(
                        children: [
                          Icon(Icons.save_alt_rounded, size: 18),
                          SizedBox(width: 8),
                          Text('บันทึกเป็นไฟล์ .m3u8'),
                        ],
                      ),
                    ),
                    PopupMenuItem(value: 'rename', child: Text('เปลี่ยนชื่อ')),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text('ลบเพลย์ลิสต์',
                          style: TextStyle(color: Colors.redAccent)),
                    ),
                  ],
                ),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PlaylistDetailScreen(
                        title: pl.name,
                        playlistId: pl.id,
                      ),
                    ),
                  );
                },
              ),
            );
          }),
      ],
    );
  }

  Future<void> _showCreatePlaylistDialog(
      BuildContext context, MusicProvider music) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surfaceElevated,
        title: const Text('สร้างเพลย์ลิสต์ใหม่'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'ชื่อเพลย์ลิสต์ เช่น Hi-Res Chill',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('สร้าง'),
          ),
        ],
      ),
    );
    if (name != null && name.trim().isNotEmpty) {
      await music.createPlaylist(name.trim());
    }
  }

  Future<void> _showRenamePlaylistDialog(
    BuildContext context,
    MusicProvider music,
    PlaylistModel pl,
  ) async {
    final controller = TextEditingController(text: pl.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surfaceElevated,
        title: const Text('เปลี่ยนชื่อเพลย์ลิสต์'),
        content: TextField(
          controller: controller,
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('บันทึก'),
          ),
        ],
      ),
    );
    if (name != null && name.trim().isNotEmpty) {
      await music.renamePlaylist(pl.id, name.trim());
    }
  }
}

class _KeepAliveTab extends StatefulWidget {
  final Widget child;
  const _KeepAliveTab({required this.child});

  @override
  State<_KeepAliveTab> createState() => _KeepAliveTabState();
}

class _KeepAliveTabState extends State<_KeepAliveTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}


