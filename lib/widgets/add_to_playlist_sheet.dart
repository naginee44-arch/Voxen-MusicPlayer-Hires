import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../providers/music_provider.dart';
import '../theme/app_theme.dart';

class AddToPlaylistSheet extends StatelessWidget {
  final List<Track> tracks;

  const AddToPlaylistSheet({super.key, required this.tracks});

  static Future<bool?> show(BuildContext context, Track track) {
    return showMultiple(context, [track]);
  }

  static Future<bool?> showMultiple(BuildContext context, List<Track> tracks) {
    if (tracks.isEmpty) return Future.value(false);
    return showModalBottomSheet<bool>(
      context: context,
      builder: (_) => AddToPlaylistSheet(tracks: tracks),
    );
  }

  @override
  Widget build(BuildContext context) {
    final music = context.watch<MusicProvider>();
    final accent = Theme.of(context).colorScheme.primary;
    final isMulti = tracks.length > 1;
    final paths = tracks.map((t) => t.path).toList();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Text(
              isMulti
                  ? 'เพิ่ม ${tracks.length} เพลงเข้าเพลย์ลิสต์'
                  : 'เพิ่มเข้าเพลย์ลิสต์',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              isMulti
                  ? 'เลือกเพลย์ลิสต์ปลายทาง หรือสร้างเพลย์ลิสต์ใหม่'
                  : tracks.first.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(color: AppTheme.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 14),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.add_rounded, color: accent),
              ),
              title: const Text(
                'สร้างเพลย์ลิสต์ใหม่',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              onTap: () => _showCreateAndAddDialog(context, music, paths),
            ),
            const Divider(height: 16),
            if (music.playlists.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: Text(
                    'ยังไม่มีเพลย์ลิสต์ กดด้านบนเพื่อสร้างใหม่',
                    style: TextStyle(color: AppTheme.textSecondary),
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: music.playlists.length,
                  itemBuilder: (context, index) {
                    final pl = music.playlists[index];
                    final allIn = !isMulti && pl.trackPaths.contains(paths.first);
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.queue_music_rounded,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      title: Text(pl.name),
                      subtitle: Text(
                        '${pl.trackPaths.length} เพลง',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      trailing: allIn
                          ? Icon(Icons.check_circle, color: accent)
                          : const Icon(Icons.add_circle_outline,
                              color: AppTheme.textSecondary),
                      onTap: () async {
                        final added =
                            await music.addTracksToPlaylist(pl.id, paths);
                        if (context.mounted) {
                          Navigator.pop(context, true);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                isMulti
                                    ? 'เพิ่ม $added เพลงลง "${pl.name}" แล้ว'
                                    : 'เพิ่มลง "${pl.name}" แล้ว',
                              ),
                            ),
                          );
                        }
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

  Future<void> _showCreateAndAddDialog(
    BuildContext context,
    MusicProvider music,
    List<String> paths,
  ) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('สร้างเพลย์ลิสต์ใหม่'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'ชื่อเพลย์ลิสต์ เช่น ฟังตอนขับรถ',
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
      final pl = await music.createPlaylist(name.trim());
      final added = await music.addTracksToPlaylist(pl.id, paths);
      if (context.mounted) {
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('สร้าง "${pl.name}" และเพิ่ม $added เพลงแล้ว'),
          ),
        );
      }
    }
  }
}
