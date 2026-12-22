import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/music_provider.dart';

/// Tiny glowing indicator shown on EVERY screen when Music DND mode is ON.
/// Tapping opens a quick toggle dialog to turn it off if desired.
class DndStatusBadge extends StatelessWidget {
  final bool showLabel;

  const DndStatusBadge({super.key, this.showLabel = false});

  @override
  Widget build(BuildContext context) {
    final music = context.watch<MusicProvider>();
    if (!music.musicDndEnabled) return const SizedBox.shrink();

    final accent = Theme.of(context).colorScheme.primary;
    return Tooltip(
      message: 'โหมดห้ามรบกวนการฟังเพลงเปิดอยู่ (แตะเพื่อปิด)',
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          await music.setMusicDndEnabled(false);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('ปิดโหมดห้ามรบกวนการฟังเพลงแล้ว'),
                duration: Duration(seconds: 2),
              ),
            );
          }
        },
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: EdgeInsets.symmetric(
            horizontal: showLabel ? 7 : 6,
            vertical: 3.5,
          ),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: accent.withValues(alpha: 0.65),
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.do_not_disturb_on_rounded,
                size: 14,
                color: accent,
              ),
              if (showLabel) ...[
                const SizedBox(width: 4),
                Text(
                  'ห้ามรบกวน',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

