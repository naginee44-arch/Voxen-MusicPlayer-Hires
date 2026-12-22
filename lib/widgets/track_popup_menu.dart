import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../providers/music_provider.dart';
import '../theme/app_theme.dart';
import 'add_to_playlist_sheet.dart';
import 'online_cover_sheet.dart';
import 'tag_editor_sheet.dart';
import 'track_info_sheet.dart';

/// Shared `⋮` popup menu for any track row (All Songs, Playlists, Folders, etc.)
class TrackPopupMenu extends StatelessWidget {
  final Track track;
  final double iconSize;
  final String? playlistId;

  const TrackPopupMenu({
    super.key,
    required this.track,
    this.iconSize = 22,
    this.playlistId,
  });

  @override
  Widget build(BuildContext context) {
    final music = context.read<MusicProvider>();

    return PopupMenuButton<String>(
      color: AppTheme.surfaceElevated,
      padding: EdgeInsets.zero,
      icon: Icon(
        Icons.more_vert_rounded,
        size: iconSize,
        color: AppTheme.textSecondary,
      ),
      onSelected: (action) async {
        if (action == 'play_next') {
          await music.playNext(track);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('แทรก "${track.title}" เล่นถัดไปแล้ว')),
            );
          }
        } else if (action == 'add_queue') {
          await music.addToQueue(track);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('เพิ่ม "${track.title}" ต่อท้ายคิวแล้ว')),
            );
          }
        } else if (action == 'info') {
          TrackInfoSheet.show(context, track);
        } else if (action == 'tag') {
          TagEditorSheet.show(context, track);
        } else if (action == 'cover') {
          CoverPickerMenu.show(context, track);
        } else if (action == 'playlist') {
          AddToPlaylistSheet.show(context, track);
        } else if (action == 'remove_from_playlist' && playlistId != null) {
          await music.removeTracksFromPlaylist(playlistId!, {track.path});
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('เอา "${track.title}" ออกจากเพลย์ลิสต์แล้ว'),
              ),
            );
          }
        } else if (action == 'fav') {
          await music.toggleFavorite(track.path);
        } else if (action == 'share') {
          await music.shareTrack(track);
        } else if (action == 'ringtone') {
          final res = await music.setTrackAsRingtone(track);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  res == 'OK'
                      ? 'ตั้ง "${track.title}" เป็นเสียงเรียกเข้าแล้ว!'
                      : res == 'NEED_PERMISSION'
                          ? 'กรุณาเปิดสิทธิ์ "แก้ไขการตั้งค่าระบบ" แล้วกดตั้งเสียงเรียกเข้าอีกครั้ง'
                          : 'ตั้งเสียงเรียกเข้าไม่สำเร็จ ($res)',
                ),
              ),
            );
          }
        } else if (action == 'delete') {
          final confirm = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('ลบไฟล์เพลงออกจากเครื่อง?'),
              content: Text(
                'ต้องการลบไฟล์ "${track.title}" ออกจากเครื่องถาวรใช่หรือไม่?',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('ยกเลิก'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('ลบถาวร'),
                ),
              ],
            ),
          );
          if (confirm == true) {
            final ok = await music.deleteTrackFromDevice(track);
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    ok
                        ? 'ลบไฟล์ "${track.title}" ออกจากเครื่องแล้ว'
                        : 'ลบไฟล์ไม่สำเร็จ (กรุณาเปิดสิทธิ์จัดการไฟล์ทั้งหมด)',
                  ),
                ),
              );
            }
          }
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: 'play_next',
          child: Row(
            children: [
              Icon(Icons.playlist_play_rounded, size: 20),
              SizedBox(width: 10),
              Text('เล่นต่อถัดไป (Play Next)'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'add_queue',
          child: Row(
            children: [
              Icon(Icons.add_to_queue_rounded, size: 18),
              SizedBox(width: 10),
              Text('เพิ่มต่อท้ายคิว'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'info',
          child: Row(
            children: [
              Icon(Icons.info_outline, size: 18),
              SizedBox(width: 10),
              Text('ข้อมูลไฟล์เพลง'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'tag',
          child: Row(
            children: [
              Icon(Icons.edit_note_rounded, size: 18, color: AppTheme.accentCyan),
              SizedBox(width: 10),
              Text('แก้ไข Tag เพลง'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'cover',
          child: Row(
            children: [
              Icon(Icons.image_outlined, size: 18),
              SizedBox(width: 10),
              Text('เปลี่ยนรูปปกเพลง'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'playlist',
          child: Row(
            children: [
              Icon(Icons.playlist_add, size: 18),
              SizedBox(width: 10),
              Text('เพิ่มเข้าเพลย์ลิสต์'),
            ],
          ),
        ),
        if (playlistId != null)
          const PopupMenuItem(
            value: 'remove_from_playlist',
            child: Row(
              children: [
                Icon(Icons.playlist_remove_rounded,
                    size: 18, color: Colors.orangeAccent),
                SizedBox(width: 10),
                Text('เอาออกจากเพลย์ลิสต์นี้',
                    style: TextStyle(color: Colors.orangeAccent)),
              ],
            ),
          ),
        PopupMenuItem(
          value: 'fav',
          child: Row(
            children: [
              Icon(
                music.isFavorite(track.path)
                    ? Icons.favorite
                    : Icons.favorite_border,
                size: 18,
                color: Colors.pinkAccent,
              ),
              const SizedBox(width: 10),
              Text(music.isFavorite(track.path)
                  ? 'เอาออกจากเพลงโปรด'
                  : 'เพิ่มเป็นเพลงโปรด'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'share',
          child: Row(
            children: [
              Icon(Icons.share_outlined, size: 18),
              SizedBox(width: 10),
              Text('แชร์ไฟล์เพลง'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'ringtone',
          child: Row(
            children: [
              Icon(Icons.ring_volume_outlined, size: 18),
              SizedBox(width: 10),
              Text('ตั้งเป็นเสียงเรียกเข้า'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'delete',
          child: Row(
            children: [
              Icon(Icons.delete_forever_outlined,
                  size: 18, color: Colors.redAccent),
              SizedBox(width: 10),
              Text('ลบไฟล์จากเครื่อง',
                  style: TextStyle(color: Colors.redAccent)),
            ],
          ),
        ),
      ],
    );
  }
}

