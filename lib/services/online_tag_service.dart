import 'dart:convert';
import 'dart:io';

class OfficialTagCandidate {
  final String title;
  final String artist;
  final String album;
  final int? year;
  final int? trackNumber;
  final String? genre;
  final String? thumbnailUrl;
  final String? hdCoverUrl;
  final String source; // e.g. 'Apple Music TH', 'Deezer', 'MusicBrainz'

  const OfficialTagCandidate({
    required this.title,
    required this.artist,
    required this.album,
    this.year,
    this.trackNumber,
    this.genre,
    this.thumbnailUrl,
    this.hdCoverUrl,
    required this.source,
  });
}

/// Searches official music metadata databases (Apple Music TH/US/JP, Deezer,
/// MusicBrainz) in parallel so users can choose from multiple official tag editions.
class OnlineTagService {
  String _cleanQuery(String raw) {
    return raw
        .replaceAll(RegExp(r'\.(flac|mp3|wav|m4a|aac|ogg|opus|alac)$', caseSensitive: false), '')
        .replaceAll(RegExp(r'[\(\[\{].*?[\)\]\}]'), ' ')
        .replaceAll(RegExp(r'\b(feat\.?|ft\.?|official|mv|hd|hq|hi-res|24bit|flac)\b', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Future<List<OfficialTagCandidate>> searchOfficialTags(String rawQuery) async {
    final query = _cleanQuery(rawQuery);
    if (query.isEmpty) return [];

    final results = await Future.wait<List<OfficialTagCandidate>>([
      _searchItunes(query, country: 'TH', label: 'Apple Music TH'),
      _searchDeezer(query),
      _searchItunes(query, country: 'US', label: 'Apple Music US'),
      _searchItunes(query, country: 'JP', label: 'Apple Music JP'),
      _searchMusicBrainz(query),
    ]);

    final combined = <OfficialTagCandidate>[];
    final seen = <String>{};
    for (final batch in results) {
      for (final item in batch) {
        final key =
            '${item.source}|${item.title.toLowerCase()}|${item.artist.toLowerCase()}|${item.album.toLowerCase()}';
        if (seen.add(key)) {
          combined.add(item);
        }
      }
    }
    return combined;
  }

  Future<List<OfficialTagCandidate>> _searchItunes(
    String query, {
    required String country,
    required String label,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.https('itunes.apple.com', '/search', {
        'term': query,
        'media': 'music',
        'entity': 'song',
        'country': country,
        'limit': '6',
      });
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader, 'VoxenMusicPlayer/1.2');
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return [];
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      final items = (decoded['results'] as List?) ?? const [];

      final out = <OfficialTagCandidate>[];
      for (final raw in items) {
        if (raw is! Map<String, dynamic>) continue;
        final title = (raw['trackName'] as String?)?.trim() ?? '';
        final artist = (raw['artistName'] as String?)?.trim() ?? '';
        final album = (raw['collectionName'] as String?)?.trim() ?? '';
        if (title.isEmpty || artist.isEmpty) continue;

        int? year;
        final releaseDate = raw['releaseDate'] as String?;
        if (releaseDate != null && releaseDate.length >= 4) {
          year = int.tryParse(releaseDate.substring(0, 4));
        }
        final trackNum = (raw['trackNumber'] as num?)?.toInt();
        final genre = (raw['primaryGenreName'] as String?)?.trim();
        final art100 = (raw['artworkUrl100'] as String?)?.trim();
        final hdArt = art100?.replaceAll('100x100bb', '1000x1000bb');

        out.add(OfficialTagCandidate(
          title: title,
          artist: artist,
          album: album.isEmpty ? title : album,
          year: year,
          trackNumber: trackNum,
          genre: genre,
          thumbnailUrl: art100,
          hdCoverUrl: hdArt,
          source: label,
        ));
      }
      return out;
    } catch (_) {
      return [];
    } finally {
      client.close(force: true);
    }
  }

  Future<List<OfficialTagCandidate>> _searchDeezer(String query) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.https('api.deezer.com', '/search', {
        'q': query,
        'limit': '6',
      });
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader, 'VoxenMusicPlayer/1.2');
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return [];
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      final items = (decoded['data'] as List?) ?? const [];

      final out = <OfficialTagCandidate>[];
      for (final raw in items) {
        if (raw is! Map<String, dynamic>) continue;
        final title = (raw['title'] as String?)?.trim() ?? '';
        final artistMap = raw['artist'] as Map<String, dynamic>?;
        final albumMap = raw['album'] as Map<String, dynamic>?;
        final artist = (artistMap?['name'] as String?)?.trim() ?? '';
        final album = (albumMap?['title'] as String?)?.trim() ?? '';
        if (title.isEmpty || artist.isEmpty) continue;

        final thumb = (albumMap?['cover_medium'] as String?)?.trim();
        final hd = (albumMap?['cover_xl'] as String?)?.trim() ?? thumb;
        final trackPos = (raw['track_position'] as num?)?.toInt();

        out.add(OfficialTagCandidate(
          title: title,
          artist: artist,
          album: album.isEmpty ? title : album,
          trackNumber: trackPos,
          thumbnailUrl: thumb,
          hdCoverUrl: hd,
          source: 'Deezer Official',
        ));
      }
      return out;
    } catch (_) {
      return [];
    } finally {
      client.close(force: true);
    }
  }

  Future<List<OfficialTagCandidate>> _searchMusicBrainz(String query) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.https('musicbrainz.org', '/ws/2/recording', {
        'query': query,
        'fmt': 'json',
        'limit': '6',
      });
      final req = await client.getUrl(uri);
      req.headers.set(
        HttpHeaders.userAgentHeader,
        'VoxenMusicPlayer/1.2 (contact@voxen.app)',
      );
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return [];
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      final recordings = (decoded['recordings'] as List?) ?? const [];

      final out = <OfficialTagCandidate>[];
      for (final rec in recordings) {
        if (rec is! Map<String, dynamic>) continue;
        final title = (rec['title'] as String?)?.trim() ?? '';
        final credits = (rec['artist-credit'] as List?) ?? const [];
        final artist = credits
            .whereType<Map<String, dynamic>>()
            .map((c) => (c['name'] as String?) ?? '')
            .join(', ')
            .trim();
        if (title.isEmpty || artist.isEmpty) continue;

        final releases = (rec['releases'] as List?) ?? const [];
        String album = title;
        int? year;
        String? releaseId;
        if (releases.isNotEmpty && releases.first is Map<String, dynamic>) {
          final rel = releases.first as Map<String, dynamic>;
          album = ((rel['title'] as String?)?.trim().isNotEmpty ?? false)
              ? (rel['title'] as String).trim()
              : title;
          final date = rel['date'] as String?;
          if (date != null && date.length >= 4) {
            year = int.tryParse(date.substring(0, 4));
          }
          releaseId = rel['id'] as String?;
        }

        final coverThumb = releaseId != null
            ? 'https://coverartarchive.org/release/$releaseId/front-250'
            : null;
        final coverHd = releaseId != null
            ? 'https://coverartarchive.org/release/$releaseId/front-500'
            : null;

        out.add(OfficialTagCandidate(
          title: title,
          artist: artist,
          album: album,
          year: year,
          thumbnailUrl: coverThumb,
          hdCoverUrl: coverHd,
          source: 'MusicBrainz',
        ));
      }
      return out;
    } catch (_) {
      return [];
    } finally {
      client.close(force: true);
    }
  }
}

