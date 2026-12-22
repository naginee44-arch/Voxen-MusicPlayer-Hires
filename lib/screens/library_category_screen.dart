import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/music_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/mini_player.dart';
import '../widgets/skin_scaffold.dart';
import '../widgets/track_artwork.dart';
import 'playlist_detail_screen.dart';

enum CategoryBrowseMode { artists, albums }

class LibraryCategoryScreen extends StatelessWidget {
  final CategoryBrowseMode mode;

  const LibraryCategoryScreen({super.key, required this.mode});

  @override
  Widget build(BuildContext context) {
    final music = context.watch<MusicProvider>();
    final isArtists = mode == CategoryBrowseMode.artists;
    final grouped = isArtists ? music.tracksByArtist : music.tracksByAlbum;
    final entries = grouped.entries.toList();

    return SkinBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: Text(isArtists ? 'ศิลปิน (${entries.length})' : 'อัลบั้ม (${entries.length})'),
        ),
        body: Column(
          children: [
            Expanded(
              child: entries.isEmpty
                  ? const Center(
                      child: Text(
                        'ยังไม่มีข้อมูลในหมวดหมู่นี้',
                        style: TextStyle(color: AppTheme.textSecondary),
                      ),
                    )
                  : isArtists
                      ? ListView.builder(
                          physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          padding: const EdgeInsets.only(bottom: 16),
                          itemCount: entries.length,
                          itemBuilder: (context, index) {
                            final entry = entries[index];
                            final artistName = entry.key;
                            final tracks = entry.value;
                            return RepaintBoundary(
                              child: ListTile(
                                leading: TrackArtwork(
                                  track: tracks.first,
                                  size: 48,
                                  borderRadius: 24,
                                ),
                                title: Text(
                                  artistName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600),
                                ),
                                subtitle: Text(
                                  '${tracks.length} เพลง',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                                trailing: const Icon(Icons.chevron_right_rounded,
                                    color: AppTheme.textSecondary),
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => PlaylistDetailScreen(
                                        title: artistName,
                                        artistName: artistName,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            );
                          },
                        )
                      : GridView.builder(
                          physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 14,
                            childAspectRatio: 0.76,
                          ),
                          itemCount: entries.length,
                          itemBuilder: (context, index) {
                            final entry = entries[index];
                            final albumName = entry.key;
                            final tracks = entry.value;
                            final sampleTrack = tracks.first;
                            return RepaintBoundary(
                              child: GestureDetector(
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => PlaylistDetailScreen(
                                        title: albumName,
                                        albumName: albumName,
                                      ),
                                    ),
                                  );
                                },
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: LayoutBuilder(
                                        builder: (_, c) => TrackArtwork(
                                          track: sampleTrack,
                                          size: c.maxWidth,
                                          borderRadius: 14,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      albumName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      '${sampleTrack.artist} • ${tracks.length} เพลง',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
            ),
            const MiniPlayer(),
          ],
        ),
      ),
    );
  }
}

