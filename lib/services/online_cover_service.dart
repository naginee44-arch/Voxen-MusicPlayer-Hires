import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class OnlineCoverCandidate {
  final String title;
  final String artist;
  final String album;
  final String thumbUrl;
  final String hdUrl;
  final String source;

  const OnlineCoverCandidate({
    required this.title,
    required this.artist,
    required this.album,
    required this.thumbUrl,
    required this.hdUrl,
    this.source = 'HD',
  });
}

class OnlineCoverService {
  static final RegExp _bracketsRegex = RegExp(r'[\(\[\{].*?[\)\]\}]');
  static final RegExp _featRegex =
      RegExp(r'\b(feat\.?|ft\.?|featuring)\b.*', caseSensitive: false);

  static String cleanQueryText(String raw) {
    return raw
        .replaceAll(_bracketsRegex, ' ')
        .replaceAll(_featRegex, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Searches high-resolution album covers across 5 public sources in parallel:
  /// 1) Apple Music / iTunes Thailand (country=TH) — 1000x1000 HD
  /// 2) Deezer Public API — 1000x1000 HD (huge Thai + global catalog)
  /// 3) MusicBrainz + Cover Art Archive — 500px/HD (indie, FLAC, Japanese, Thai)
  /// 4) Apple Music / iTunes Japan (country=JP) & US (country=US) — 1000x1000 HD
  /// 5) TheAudioDB — official album artwork
  Future<List<OnlineCoverCandidate>> searchCovers(
    String query, {
    String? fallbackTitle,
  }) async {
    final rawQuery = query.trim();
    if (rawQuery.isEmpty) return [];

    final cleaned = cleanQueryText(rawQuery);
    final effectiveQuery = cleaned.isNotEmpty ? cleaned : rawQuery;

    final primaryResults = await Future.wait([
      _searchItunes(effectiveQuery, country: 'TH'),
      _searchDeezer(effectiveQuery),
      _searchMusicBrainz(effectiveQuery),
      _searchItunes(effectiveQuery, country: 'US'),
      _searchItunes(effectiveQuery, country: 'JP'),
    ]);

    final merged = <OnlineCoverCandidate>[];
    final seenUrls = <String>{};

    void interleave(List<List<OnlineCoverCandidate>> lists) {
      int maxLen = 0;
      for (final l in lists) {
        if (l.length > maxLen) maxLen = l.length;
      }
      for (int i = 0; i < maxLen; i++) {
        for (final l in lists) {
          if (i < l.length && seenUrls.add(l[i].hdUrl)) {
            merged.add(l[i]);
          }
        }
      }
    }

    interleave(primaryResults);

    // Fallback: if few results and we have a fallbackTitle (song title alone), query again
    if (merged.length < 6 && fallbackTitle != null) {
      final cleanTitle = cleanQueryText(fallbackTitle);
      if (cleanTitle.isNotEmpty && cleanTitle != effectiveQuery) {
        final fbResults = await Future.wait([
          _searchItunes(cleanTitle, country: 'TH'),
          _searchDeezer(cleanTitle),
          _searchMusicBrainz(cleanTitle),
          _searchAudioDb(cleanTitle),
        ]);
        interleave(fbResults);
      }
    } else if (merged.length < 6) {
      final adb = await _searchAudioDb(effectiveQuery);
      interleave([adb]);
    }

    return merged;
  }

  Future<List<OnlineCoverCandidate>> _searchItunes(
    String term, {
    required String country,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 7)
      ..userAgent = 'LingLingMusicPlayerHiRes/1.0';
    try {
      final uri = Uri.https('itunes.apple.com', '/search', {
        'term': term,
        'country': country,
        'media': 'music',
        'limit': '14',
      });
      final request = await client.getUrl(uri);
      final response =
          await request.close().timeout(const Duration(seconds: 7));
      if (response.statusCode != 200) return [];

      final body = await response.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return [];

      final list = decoded['results'] as List<dynamic>? ?? [];
      final out = <OnlineCoverCandidate>[];
      final sourceTag = country == 'TH'
          ? 'Apple TH'
          : (country == 'JP' ? 'Apple JP' : 'Apple US');

      for (final item in list) {
        if (item is! Map<String, dynamic>) continue;
        final art100 = item['artworkUrl100'] as String?;
        if (art100 == null || art100.isEmpty) continue;
        out.add(
          OnlineCoverCandidate(
            title: (item['trackName'] as String?) ??
                (item['collectionName'] as String?) ??
                '',
            artist: (item['artistName'] as String?) ?? '',
            album: (item['collectionName'] as String?) ?? '',
            thumbUrl: art100.replaceAll('100x100bb', '300x300bb'),
            hdUrl: art100.replaceAll('100x100bb', '1000x1000bb'),
            source: sourceTag,
          ),
        );
      }
      return out;
    } catch (_) {
      return [];
    } finally {
      client.close(force: true);
    }
  }

  Future<List<OnlineCoverCandidate>> _searchDeezer(String query) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 7)
      ..userAgent = 'LingLingMusicPlayerHiRes/1.0';
    try {
      final uri = Uri.https('api.deezer.com', '/search', {
        'q': query,
        'limit': '14',
      });
      final request = await client.getUrl(uri);
      final response =
          await request.close().timeout(const Duration(seconds: 7));
      if (response.statusCode != 200) return [];

      final body = await response.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return [];

      final list = decoded['data'] as List<dynamic>? ?? [];
      final out = <OnlineCoverCandidate>[];
      for (final item in list) {
        if (item is! Map<String, dynamic>) continue;
        final album = item['album'] as Map<String, dynamic>?;
        final artist = item['artist'] as Map<String, dynamic>?;
        final coverXl = (album?['cover_xl'] as String?) ??
            (album?['cover_big'] as String?);
        final coverMedium = (album?['cover_medium'] as String?) ?? coverXl;
        if (coverXl == null || coverXl.isEmpty) continue;

        out.add(
          OnlineCoverCandidate(
            title: (item['title'] as String?) ?? '',
            artist: (artist?['name'] as String?) ?? '',
            album: (album?['title'] as String?) ?? '',
            thumbUrl: coverMedium ?? coverXl,
            hdUrl: coverXl,
            source: 'Deezer HD',
          ),
        );
      }
      return out;
    } catch (_) {
      return [];
    } finally {
      client.close(force: true);
    }
  }

  Future<List<OnlineCoverCandidate>> _searchMusicBrainz(String query) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 7)
      ..userAgent = 'LingLingMusicPlayerHiRes/1.0 (https://musicbrainz.org)';
    try {
      final uri = Uri.https('musicbrainz.org', '/ws/2/release', {
        'query': query,
        'fmt': 'json',
        'limit': '8',
      });
      final request = await client.getUrl(uri);
      final response =
          await request.close().timeout(const Duration(seconds: 7));
      if (response.statusCode != 200) return [];

      final body = await response.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return [];

      final releases = decoded['releases'] as List<dynamic>? ?? [];
      final out = <OnlineCoverCandidate>[];
      for (final r in releases) {
        if (r is! Map<String, dynamic>) continue;
        final id = r['id'] as String?;
        if (id == null || id.isEmpty) continue;
        final title = (r['title'] as String?) ?? '';
        String artistName = '';
        final credits = r['artist-credit'] as List<dynamic>?;
        if (credits != null && credits.isNotEmpty) {
          final first = credits.first;
          if (first is Map<String, dynamic>) {
            artistName = (first['name'] as String?) ?? '';
          }
        }
        out.add(
          OnlineCoverCandidate(
            title: title,
            artist: artistName,
            album: title,
            thumbUrl: 'https://coverartarchive.org/release/$id/front-250',
            hdUrl: 'https://coverartarchive.org/release/$id/front-500',
            source: 'Archive',
          ),
        );
      }
      return out;
    } catch (_) {
      return [];
    } finally {
      client.close(force: true);
    }
  }

  Future<List<OnlineCoverCandidate>> _searchAudioDb(String query) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 7)
      ..userAgent = 'LingLingMusicPlayerHiRes/1.0';
    try {
      final uri = Uri.https(
        'www.theaudiodb.com',
        '/api/v1/json/2/searchalbum.php',
        {'a': query},
      );
      final request = await client.getUrl(uri);
      final response =
          await request.close().timeout(const Duration(seconds: 7));
      if (response.statusCode != 200) return [];

      final body = await response.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return [];

      final albums = decoded['album'] as List<dynamic>? ?? [];
      final out = <OnlineCoverCandidate>[];
      for (final a in albums) {
        if (a is! Map<String, dynamic>) continue;
        final thumb = a['strAlbumThumb'] as String?;
        if (thumb == null || thumb.isEmpty) continue;
        out.add(
          OnlineCoverCandidate(
            title: (a['strAlbum'] as String?) ?? '',
            artist: (a['strArtist'] as String?) ?? '',
            album: (a['strAlbum'] as String?) ?? '',
            thumbUrl: '$thumb/preview',
            hdUrl: thumb,
            source: 'AudioDB',
          ),
        );
      }
      return out;
    } catch (_) {
      return [];
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads image bytes from the selected HD artwork URL.
  Future<Uint8List?> downloadImageBytes(String url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final uri = Uri.parse(url);
      final request = await client.getUrl(uri);
      final response =
          await request.close().timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) return null;

      final builder = BytesBuilder(copy: false);
      await for (final chunk in response) {
        builder.add(chunk);
      }
      return builder.takeBytes();
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
