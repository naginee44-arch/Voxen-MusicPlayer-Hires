import 'dart:io';

import 'package:flutter/material.dart';

import '../models/track.dart';
import '../theme/app_theme.dart';

class TrackArtwork extends StatelessWidget {
  final Track track;
  final double size;
  final double borderRadius;
  final bool showEditBadge;

  const TrackArtwork({
    super.key,
    required this.track,
    this.size = 54,
    this.borderRadius = 12,
    this.showEditBadge = false,
  });

  @override
  Widget build(BuildContext context) {
    Widget imageWidget;

    // Fixed cacheWidth bucket prevents ResizeImage from re-decoding on every morph frame!
    final int decodeWidth = size > 180 ? 720 : 320;

    // Zero synchronous disk I/O (existsSync) on UI thread for locked 120Hz scrolling!
    if (track.customCoverPath != null && track.customCoverPath!.isNotEmpty) {
      imageWidget = Image.file(
        File(track.customCoverPath!),
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: decodeWidth,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _buildPlaceholder(),
      );
    } else if (track.cachedEmbeddedCoverPath != null &&
        track.cachedEmbeddedCoverPath!.isNotEmpty) {
      imageWidget = Image.file(
        File(track.cachedEmbeddedCoverPath!),
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: decodeWidth,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _buildPlaceholder(),
      );
    } else if (track.embeddedCoverBytes != null &&
        track.embeddedCoverBytes!.isNotEmpty) {
      imageWidget = Image.memory(
        track.embeddedCoverBytes!,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: decodeWidth,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _buildPlaceholder(),
      );
    } else {
      imageWidget = _buildPlaceholder();
    }

    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: SizedBox(
            width: size,
            height: size,
            child: imageWidget,
          ),
        ),
        if (showEditBadge)
          Positioned(
            right: 10,
            bottom: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.18),
                ),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.photo_camera_outlined,
                      size: 14, color: AppTheme.accentCyan),
                  SizedBox(width: 5),
                  Text(
                    'แตะเปลี่ยนปก',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPlaceholder() {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: track.isHiRes
              ? [const Color(0xFF2B2214), const Color(0xFF1A1625)]
              : [const Color(0xFF1A2332), const Color(0xFF181529)],
        ),
      ),
      child: Icon(
        Icons.music_note_rounded,
        size: size * 0.44,
        color: track.isHiRes
            ? AppTheme.hiResGold.withValues(alpha: 0.85)
            : AppTheme.accentCyan.withValues(alpha: 0.75),
      ),
    );
  }
}

class FormatBadge extends StatelessWidget {
  final Track track;
  final bool compact;

  const FormatBadge({super.key, required this.track, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final isHiRes = track.isHiRes;
    final color = isHiRes ? AppTheme.hiResGold : AppTheme.accentCyan;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 4 : 6,
        vertical: compact ? 1 : 2,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(compact ? 4 : 6),
        border: Border.all(color: color.withValues(alpha: 0.45), width: 0.8),
      ),
      child: Text(
        track.format.toUpperCase(),
        style: TextStyle(
          color: color,
          fontSize: compact ? 8.5 : 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

class NewTrackBadge extends StatelessWidget {
  final bool compact;

  const NewTrackBadge({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    const color = Color(0xFF00E676);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 4 : 6,
        vertical: compact ? 1 : 2,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(compact ? 4 : 6),
        border: Border.all(color: color.withValues(alpha: 0.6), width: 0.8),
      ),
      child: Text(
        compact ? 'ใหม่' : 'เพิ่มมาใหม่',
        style: TextStyle(
          color: color,
          fontSize: compact ? 8.5 : 9.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

