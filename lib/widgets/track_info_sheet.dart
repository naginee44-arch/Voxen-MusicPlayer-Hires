import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../providers/music_provider.dart';
import '../theme/app_theme.dart';
import 'online_cover_sheet.dart';
import 'tag_editor_sheet.dart';
import 'track_artwork.dart';

class TrackInfoSheet extends StatelessWidget {
  final Track track;

  const TrackInfoSheet({super.key, required this.track});

  static void show(BuildContext context, Track track) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surfaceDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => TrackInfoSheet(track: track),
    );
  }

  String _formatDuration(Duration d) {
    if (d == Duration.zero) return '-';
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (d.inHours > 0) {
      return '${d.inHours}:$m:$s';
    }
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final music = context.watch<MusicProvider>();
    // Get latest version of track in case cover just changed
    final liveTrack = music.allTracks.firstWhere(
      (t) => t.path == track.path,
      orElse: () => track,
    );

    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      expand: false,
      builder: (context, scrollController) {
        return ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 18),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                GestureDetector(
                  onTap: () async {
                    final changed = await music.changeTrackCover(liveTrack);
                    if (changed && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('เปลี่ยนรูปปกเพลงเรียบร้อยแล้ว')),
                      );
                    }
                  },
                  child: TrackArtwork(
                    track: liveTrack,
                    size: 92,
                    borderRadius: 16,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          FormatBadge(track: liveTrack),
                          if (liveTrack.isHiRes) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.hiResGold.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Text(
                                'HI-RES',
                                style: TextStyle(
                                  color: AppTheme.hiResGold,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        liveTrack.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        liveTrack.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      OnlineCoverSearchSheet.show(context, liveTrack);
                    },
                    icon: const Icon(Icons.travel_explore_rounded, size: 18),
                    label: const Text('หาปกชัดจากเน็ต'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final changed = await music.changeTrackCover(liveTrack);
                      if (changed && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('บันทึกรูปปกเพลงใหม่เรียบร้อย')),
                        );
                      }
                    },
                    icon: const Icon(Icons.image_outlined, size: 18),
                    label: const Text('รูปในเครื่อง'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: () {
                  Navigator.pop(context);
                  TagEditorSheet.show(context, liveTrack);
                },
                icon: const Icon(Icons.edit_note_rounded, size: 20),
                label: const Text('แก้ไข Tag เพลง / ค้นหา Tag เว็บทางการ'),
              ),
            ),
            if (liveTrack.customCoverPath != null) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton.icon(
                  onPressed: () async {
                    await music.resetTrackCover(liveTrack);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('คืนค่าปกเดิมแล้ว')),
                      );
                    }
                  },
                  icon: const Icon(Icons.restore_rounded, size: 18),
                  label: const Text('คืนค่าปกเดิมจากไฟล์'),
                ),
              ),
            ],
            const SizedBox(height: 20),
            const Text(
              'ข้อมูลเสียงและไฟล์ (Audio Metadata)',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppTheme.accentCyan,
              ),
            ),
            const SizedBox(height: 10),
            _infoTile('ชื่อเพลง', liveTrack.title),
            _infoTile('ศิลปิน', liveTrack.artist),
            _infoTile('อัลบั้ม', liveTrack.album),
            _infoTile('รูปแบบไฟล์ (Format)', liveTrack.format),
            _infoTile('Sample Rate', liveTrack.formattedSampleRate),
            _infoTile('Bitrate', liveTrack.formattedBitrate),
            _infoTile('ความยาว', _formatDuration(liveTrack.duration)),
            _infoTile('ขนาดไฟล์', liveTrack.formattedFileSize),
            if (liveTrack.year != null)
              _infoTile('ปีที่ออก', liveTrack.year.toString()),
            if (liveTrack.genre != null && liveTrack.genre!.isNotEmpty)
              _infoTile('แนวเพลง', liveTrack.genre!),
            if (liveTrack.trackNumber != null)
              _infoTile('ลำดับแทร็ก', '#${liveTrack.trackNumber}'),
            _infoTile('โฟลเดอร์', liveTrack.folderPath),
            _infoTile('ตำแหน่งไฟล์เต็ม', liveTrack.path),
          ],
        );
      },
    );
  }

  Widget _infoTile(String label, String value) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: AppTheme.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

