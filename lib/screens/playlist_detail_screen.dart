import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../providers/music_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/dnd_status_badge.dart';
import '../widgets/mini_player.dart';
import '../widgets/skin_scaffold.dart';
import '../widgets/track_artwork.dart';
import '../widgets/track_popup_menu.dart';

enum _PlaylistEditMode { normal, reorder, delete }

class PlaylistDetailScreen extends StatefulWidget {
  final String title;
  final String? playlistId;
  final String? folderPath;
  final String? artistName;
  final String? albumName;
  final bool isFavorites;
  final bool isRecentlyAdded;
  final bool isMostPlayed;

  const PlaylistDetailScreen({
    super.key,
    required this.title,
    this.playlistId,
    this.folderPath,
    this.artistName,
    this.albumName,
    this.isFavorites = false,
    this.isRecentlyAdded = false,
    this.isMostPlayed = false,
  });

  @override
  State<PlaylistDetailScreen> createState() => _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends State<PlaylistDetailScreen> {
  _PlaylistEditMode _mode = _PlaylistEditMode.normal;
  final Set<String> _selectedPaths = {};
  Offset? _swipePointerDown;
  bool _isSwipingBack = false;
  final ValueNotifier<double> _swipeBackXNotifier = ValueNotifier(0.0);

  @override
  void dispose() {
    _swipeBackXNotifier.dispose();
    super.dispose();
  }

  void _setMode(_PlaylistEditMode next) {
    setState(() {
      _mode = next;
      if (next != _PlaylistEditMode.delete) {
        _selectedPaths.clear();
      }
    });
  }

  void _toggleSelected(String path) {
    setState(() {
      if (_selectedPaths.contains(path)) {
        _selectedPaths.remove(path);
      } else {
        _selectedPaths.add(path);
      }
    });
  }

  Future<void> _deleteSelected(MusicProvider music) async {
    if (widget.playlistId == null || _selectedPaths.isEmpty) return;
    final count = _selectedPaths.length;
    final toRemove = Set<String>.from(_selectedPaths);
    await music.removeTracksFromPlaylist(widget.playlistId!, toRemove);
    if (!mounted) return;
    setState(() {
      _selectedPaths.clear();
      _mode = _PlaylistEditMode.normal;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('ลบ $count เพลงออกจากเพลย์ลิสต์แล้ว')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final music = context.watch<MusicProvider>();

    List<Track> tracks;
    if (widget.isMostPlayed) {
      tracks = music.mostPlayedTracks;
    } else if (widget.isRecentlyAdded) {
      tracks = music.recentlyAddedTracks;
    } else if (widget.isFavorites) {
      tracks = music.favoriteTracks;
    } else if (widget.artistName != null) {
      tracks = music.tracksByArtist[widget.artistName!] ?? [];
    } else if (widget.albumName != null) {
      tracks = music.tracksByAlbum[widget.albumName!] ?? [];
    } else if (widget.folderPath != null) {
      tracks = music.tracksInFolder(widget.folderPath!);
    } else if (widget.playlistId != null) {
      final pl =
          music.playlists.where((p) => p.id == widget.playlistId).firstOrNull;
      tracks = pl != null ? music.tracksForPlaylist(pl) : [];
    } else {
      tracks = [];
    }

    final isEditablePlaylist = widget.playlistId != null;

    return PopScope(
      canPop: _mode == _PlaylistEditMode.normal,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _mode != _PlaylistEditMode.normal) {
          _setMode(_PlaylistEditMode.normal);
        }
      },
      child: SkinBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            title: Text(
              _mode == _PlaylistEditMode.delete
                  ? 'เลือกแล้ว ${_selectedPaths.length} เพลง'
                  : _mode == _PlaylistEditMode.reorder
                      ? 'โหมดเลื่อนลำดับเพลง'
                      : widget.title,
            ),
            leading: _mode != _PlaylistEditMode.normal
                ? IconButton(
                    icon: const Icon(Icons.close_rounded),
                    tooltip: 'ออกจากโหมด',
                    onPressed: () => _setMode(_PlaylistEditMode.normal),
                  )
                : null,
            actions: [
              const DndStatusBadge(),
              if (_mode == _PlaylistEditMode.normal) ...[
                if (isEditablePlaylist)
                  IconButton(
                    icon: const Icon(Icons.save_alt_rounded),
                    tooltip: 'บันทึกเป็นไฟล์ .m3u8',
                    onPressed: () async {
                      final pl = music.playlists
                          .where((p) => p.id == widget.playlistId)
                          .firstOrNull;
                      if (pl == null) return;
                      final ok = await music.exportPlaylistToFile(pl);
                      if (ok && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                                'บันทึกไฟล์ "${pl.name}.m3u8" เรียบร้อยแล้ว'),
                          ),
                        );
                      }
                    },
                  ),
                if (tracks.isNotEmpty)
                  IconButton(
                    icon: Icon(Icons.play_circle_fill_rounded,
                        color: Theme.of(context).colorScheme.primary, size: 30),
                    tooltip: 'เล่นทั้งหมด',
                    onPressed: () => music.playTracks(tracks, startIndex: 0),
                  ),
              ] else if (_mode == _PlaylistEditMode.reorder) ...[
                TextButton.icon(
                  onPressed: () => _setMode(_PlaylistEditMode.normal),
                  icon: Icon(Icons.check_rounded,
                      color: Theme.of(context).colorScheme.primary, size: 18),
                  label: Text(
                    'เสร็จสิ้น',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ] else if (_mode == _PlaylistEditMode.delete) ...[
                TextButton(
                  onPressed: () {
                    setState(() {
                      if (_selectedPaths.length == tracks.length) {
                        _selectedPaths.clear();
                      } else {
                        _selectedPaths
                          ..clear()
                          ..addAll(tracks.map((t) => t.path));
                      }
                    });
                  },
                  child: Text(
                    _selectedPaths.length == tracks.length && tracks.isNotEmpty
                        ? 'ไม่เลือก'
                        : 'เลือกทั้งหมด',
                    style: const TextStyle(color: AppTheme.textPrimary),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.redAccent,
                      disabledBackgroundColor:
                          Colors.redAccent.withValues(alpha: 0.25),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      minimumSize: Size.zero,
                    ),
                    onPressed: _selectedPaths.isEmpty
                        ? null
                        : () => _deleteSelected(music),
                    icon: const Icon(Icons.delete_rounded, size: 16),
                    label: Text(
                      'ลบ (${_selectedPaths.length})',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ],
          ),
          body: Column(
            children: [
              if (isEditablePlaylist && tracks.isNotEmpty)
                _buildTopModeBar(tracks),
              Expanded(
                child: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (e) {
                    if (_mode == _PlaylistEditMode.reorder) return;
                    _swipePointerDown = e.position;
                    _isSwipingBack = false;
                  },
                  onPointerMove: (e) {
                    if (_swipePointerDown == null ||
                        _mode == _PlaylistEditMode.reorder) {
                      return;
                    }
                    final dx = e.position.dx - _swipePointerDown!.dx;
                    final dy = e.position.dy - _swipePointerDown!.dy;
                    if (!_isSwipingBack && dx > 12 && dx > dy.abs() * 1.35) {
                      _isSwipingBack = true;
                    }
                    if (_isSwipingBack) {
                      _swipeBackXNotifier.value = dx.clamp(0.0, 160.0);
                    }
                  },
                  onPointerUp: (_) {
                    final dragX = _swipeBackXNotifier.value;
                    final wasSwiping = _isSwipingBack;
                    _swipePointerDown = null;
                    _isSwipingBack = false;
                    if (_swipeBackXNotifier.value != 0) {
                      _swipeBackXNotifier.value = 0;
                    }
                    if (wasSwiping && dragX > 55) {
                      HapticFeedback.lightImpact();
                      if (_mode != _PlaylistEditMode.normal) {
                        _setMode(_PlaylistEditMode.normal);
                      } else {
                        Navigator.pop(context);
                      }
                    }
                  },
                  onPointerCancel: (_) {
                    _swipePointerDown = null;
                    _isSwipingBack = false;
                    if (_swipeBackXNotifier.value != 0) {
                      _swipeBackXNotifier.value = 0;
                    }
                  },
                  child: ValueListenableBuilder<double>(
                    valueListenable: _swipeBackXNotifier,
                    builder: (ctx, dragX, listChild) {
                      final accent = Theme.of(ctx).colorScheme.primary;
                      final surface = Theme.of(ctx).colorScheme.surface;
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
                      child: tracks.isEmpty
                          ? Center(
                              child: Text(
                                widget.isMostPlayed
                                    ? 'ยังไม่มีประวัติการเล่น ลองเปิดฟังเพลงก่อนครับ'
                                    : 'ยังไม่มีเพลงในรายการนี้',
                                style: const TextStyle(
                                    color: AppTheme.textSecondary),
                              ),
                            )
                          : (isEditablePlaylist &&
                                  _mode == _PlaylistEditMode.reorder)
                              ? ReorderableListView.builder(
                                  buildDefaultDragHandles: false,
                                  physics: const BouncingScrollPhysics(
                                    parent: AlwaysScrollableScrollPhysics(),
                                  ),
                                  padding: const EdgeInsets.only(bottom: 16),
                                  itemCount: tracks.length,
                                  onReorderItem: (oldIndex, newIndex) {
                                    music.reorderPlaylist(
                                        widget.playlistId!, oldIndex, newIndex);
                                  },
                                  itemBuilder: (context, index) {
                                    final track = tracks[index];
                                    return ReorderableDelayedDragStartListener(
                                      key: ValueKey(
                                          'reorder_${widget.playlistId}_${track.path}_$index'),
                                      index: index,
                                      child: _buildTrackTile(
                                        context,
                                        music,
                                        tracks,
                                        track,
                                        index,
                                      ),
                                    );
                                  },
                                )
                              : ListView.builder(
                                  physics: const BouncingScrollPhysics(
                                    parent: AlwaysScrollableScrollPhysics(),
                                  ),
                                  padding: const EdgeInsets.only(bottom: 16),
                                  itemCount: tracks.length,
                                  itemBuilder: (context, index) {
                                    final track = tracks[index];
                                    return _buildTrackTile(
                                      context,
                                      music,
                                      tracks,
                                      track,
                                      index,
                                    );
                                  },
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

  Widget _buildTopModeBar(List<Track> tracks) {
    if (_mode == _PlaylistEditMode.normal) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (tracks.length > 1) ...[
                  _ModeChipButton(
                    icon: Icons.swap_vert_rounded,
                    label: 'โหมดเลื่อน',
                    color: AppTheme.accentCyan,
                    onTap: () => _setMode(_PlaylistEditMode.reorder),
                  ),
                  const SizedBox(width: 10),
                ],
                _ModeChipButton(
                  icon: Icons.checklist_rounded,
                  label: 'โหมดลบ',
                  color: Colors.redAccent,
                  onTap: () => _setMode(_PlaylistEditMode.delete),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'กดค้างที่เพลงเพื่อเพิ่มไปเพลย์ลิสต์อื่น',
              style: TextStyle(
                fontSize: 11.5,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    if (_mode == _PlaylistEditMode.reorder) {
      return Container(
        margin: const EdgeInsets.fromLTRB(16, 2, 16, 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppTheme.accentCyan.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: AppTheme.accentCyan.withValues(alpha: 0.35),
          ),
        ),
        child: const Row(
          children: [
            Icon(Icons.drag_indicator_rounded,
                size: 18, color: AppTheme.accentCyan),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'กดค้างที่เพลงแล้วลากขึ้น-ลง หรือจับไอคอน ≡ ด้านขวาเพื่อเลื่อนตำแหน่ง',
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textPrimary,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 2, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.redAccent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Colors.redAccent.withValues(alpha: 0.35),
        ),
      ),
      child: const Row(
        children: [
          Icon(Icons.check_box_outlined, size: 18, color: Colors.redAccent),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'ติ๊กถูกหน้าเพลงที่ต้องการลบ (เลือกได้หลายเพลงพร้อมกัน)',
              style: TextStyle(
                fontSize: 12,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrackTile(
    BuildContext context,
    MusicProvider music,
    List<Track> list,
    Track track,
    int index,
  ) {
    final isPlayingThis = music.currentTrack?.path == track.path;
    final plays = music.playCountOf(track.path);
    final isSelected = _selectedPaths.contains(track.path);

    Widget leadingWidget = TrackArtwork(track: track, size: 48, borderRadius: 10);
    if (_mode == _PlaylistEditMode.delete) {
      leadingWidget = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Checkbox(
            value: isSelected,
            activeColor: Colors.redAccent,
            checkColor: Colors.white,
            side: BorderSide(
              color: Colors.white.withValues(alpha: 0.45),
              width: 1.5,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(5),
            ),
            onChanged: (_) => _toggleSelected(track.path),
          ),
          TrackArtwork(track: track, size: 44, borderRadius: 10),
        ],
      );
    }

    Widget? trailingWidget;
    if (_mode == _PlaylistEditMode.reorder) {
      trailingWidget = ReorderableDragStartListener(
        index: index,
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Icon(
            Icons.drag_handle_rounded,
            color: AppTheme.accentCyan,
          ),
        ),
      );
    } else if (_mode == _PlaylistEditMode.normal) {
      trailingWidget = TrackPopupMenu(
        track: track,
        playlistId: widget.playlistId,
      );
    }

    return Container(
      color: (_mode == _PlaylistEditMode.delete && isSelected)
          ? Colors.redAccent.withValues(alpha: 0.12)
          : Colors.transparent,
      child: ListTile(
        contentPadding: EdgeInsets.only(
          left: _mode == _PlaylistEditMode.delete ? 4 : 16,
          right: _mode == _PlaylistEditMode.normal
              ? 4
              : _mode == _PlaylistEditMode.reorder
                  ? 8
                  : 16,
        ),
        leading: leadingWidget,
        title: Row(
          children: [
            Expanded(
              child: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isPlayingThis
                      ? Theme.of(context).colorScheme.primary
                      : AppTheme.textPrimary,
                  fontWeight:
                      isPlayingThis ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            if (widget.isMostPlayed && plays > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.accentCyan.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '$plays ครั้ง',
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.accentCyan,
                  ),
                ),
              ),
            ] else if (track.showNewBadge) ...[
              const SizedBox(width: 6),
              const NewTrackBadge(compact: true),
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
        trailing: trailingWidget,
        onTap: () {
          if (_mode == _PlaylistEditMode.delete) {
            _toggleSelected(track.path);
          } else if (_mode == _PlaylistEditMode.normal) {
            music.playTracks(list, startIndex: index);
          }
        },
        onLongPress: _mode == _PlaylistEditMode.normal
            ? () {
                HapticFeedback.mediumImpact();
                AddToPlaylistSheet.show(context, track);
              }
            : null,
      ),
    );
  }
}

class _ModeChipButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ModeChipButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color.withValues(alpha: 0.4)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
