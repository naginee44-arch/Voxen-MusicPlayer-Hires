import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/music_provider.dart';
import '../providers/skin_provider.dart';
import '../screens/now_playing_screen.dart';
import '../theme/app_theme.dart';
import 'skin_scaffold.dart';
import 'track_artwork.dart';

class MiniPlayer extends StatefulWidget {
  const MiniPlayer({super.key});

  @override
  State<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends State<MiniPlayer> {
  double _dragOffset = 0;

  void _openNowPlaying(BuildContext context) {
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: const Duration(milliseconds: 280),
        reverseTransitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (_, _, _) => const NowPlayingScreen(),
        transitionsBuilder: (_, animation, _, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          );
        },
      ),
    ).whenComplete(() {
      FocusManager.instance.primaryFocus?.unfocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        FocusManager.instance.primaryFocus?.unfocus();
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.watch<SkinProvider>();
    return Consumer<MusicProvider>(
      builder: (context, music, _) {
        final track = music.currentTrack;
        if (track == null) return const SizedBox.shrink();

        return RepaintBoundary(
          child: GestureDetector(
            onTap: () => _openNowPlaying(context),
            onVerticalDragUpdate: (details) {
              if (details.delta.dy < 0) {
                setState(() {
                  _dragOffset = (_dragOffset + details.delta.dy).clamp(-48.0, 0.0);
                });
              }
            },
            onVerticalDragEnd: (details) {
              final velocity = details.primaryVelocity ?? 0;
              final shouldOpen = velocity < -220 || _dragOffset < -20;
              setState(() => _dragOffset = 0);
              if (shouldOpen) {
                _openNowPlaying(context);
              }
            },
            onVerticalDragCancel: () => setState(() => _dragOffset = 0),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              transform: Matrix4.translationValues(0, _dragOffset * 0.4, 0),
              child: SkinSurface(
                margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                borderRadius: 16,
                elevated: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Subtle swipe-up handle indicator
                    Container(
                      width: 28,
                      height: 3,
                      margin: const EdgeInsets.only(top: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 5, 6, 8),
                      child: Row(
                        children: [
                          TrackArtwork(track: track, size: 46, borderRadius: 10),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        track.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14,
                                          color: AppTheme.textPrimary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    FormatBadge(track: track),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  track.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: Icon(
                              music.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: skin.accentColor,
                              size: 30,
                            ),
                            onPressed: music.togglePlayPause,
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.skip_next_rounded,
                              color: AppTheme.textPrimary,
                              size: 26,
                            ),
                            onPressed: music.next,
                          ),
                        ],
                      ),
                    ),
                    // Only rebuilds this thin progress line on position ticks -> 120Hz smooth!
                    ValueListenableBuilder<Duration>(
                      valueListenable: music.positionNotifier,
                      builder: (_, pos, _) {
                        return ValueListenableBuilder<Duration>(
                          valueListenable: music.durationNotifier,
                          builder: (_, dur, _) {
                            final totalMs = dur.inMilliseconds > 0
                                ? dur.inMilliseconds
                                : track.duration.inMilliseconds;
                            final progress = totalMs > 0
                                ? (pos.inMilliseconds / totalMs).clamp(0.0, 1.0)
                                : 0.0;
                            return LinearProgressIndicator(
                              value: progress,
                              minHeight: 2.5,
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.08),
                              valueColor: AlwaysStoppedAnimation<Color>(
                                  skin.accentColor),
                            );
                          },
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
