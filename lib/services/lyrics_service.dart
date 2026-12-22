import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/track.dart';

enum LyricsSourceMode {
  file, // เนื้อเพลงในไฟล์เพลง (หรือ .lrc / ที่กดแทนที่ไว้แล้ว)
  online, // เนื้อเพลงที่ดึงจากเน็ต (หลายแหล่ง)
}

class LyricsLine {
  final Duration? timestamp;
  final String text;

  const LyricsLine({this.timestamp, required this.text});
}

class LyricsResult {
  final List<LyricsLine> lines;
  final bool isSynced;
  final String sourceLabel;
  final String rawText;
  final LyricsSourceMode sourceMode;

  const LyricsResult({
    required this.lines,
    required this.isSynced,
    required this.sourceLabel,
    required this.rawText,
    required this.sourceMode,
  });

  bool get isEmpty => lines.isEmpty;
}

class OnlineLyricsCandidate {
  final String title;
  final String artist;
  final String sourceName;
  final bool isSynced;
  final String rawText;
  final int? durationSeconds;

  const OnlineLyricsCandidate({
    required this.title,
    required this.artist,
    required this.sourceName,
    required this.isSynced,
    required this.rawText,
    this.durationSeconds,
  });

  String get previewLines {
    final cleaned = rawText
        .replaceAll(RegExp(r'\[\d{1,2}:\d{2}(?:\.\d{1,3})?\]'), '')
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .take(2)
        .join(' / ');
    return cleaned;
  }
}

class LyricsService {
  static const _cachePrefix = 'sf_lyrics_cache_';
  static const _cacheSourcePrefix = 'sf_lyrics_src_';
  static const _overridePrefix = 'sf_lyrics_override_';
  static final RegExp _lrcTimeRegex =
      RegExp(r'\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]');

  static const List<String> supportedSources = [
    'LRCLIB',
    'NetEase',
    'Kugou',
    'Lyrist',
    'Lyrics.ovh',
  ];

  /// Loads lyrics from the local file (user-replaced override -> embedded tag -> .lrc sidecar).
  Future<LyricsResult?> getFileLyrics(Track track) async {
    // 1. User-replaced lyrics override (saved when user tapped "แทนที่เนื้อเพลง")
    final override = await _loadOverrideLyrics(track.path);
    if (override != null && override.trim().isNotEmpty) {
      final parsed = parseLyricsText(
        override,
        sourceLabel: 'เนื้อเพลงที่บันทึกแทนที่ไว้แล้ว',
        sourceMode: LyricsSourceMode.file,
      );
      if (!parsed.isEmpty) return parsed;
    }

    // 2. Embedded lyrics from audio file
    if (track.embeddedLyrics != null &&
        track.embeddedLyrics!.trim().isNotEmpty) {
      final parsed = parseLyricsText(
        track.embeddedLyrics!,
        sourceLabel: 'จากข้อมูลในไฟล์เพลง',
        sourceMode: LyricsSourceMode.file,
      );
      if (!parsed.isEmpty) return parsed;
    }

    // 3. Local .lrc sidecar file
    final lrcPath = p.setExtension(track.path, '.lrc');
    final lrcFile = File(lrcPath);
    if (await lrcFile.exists()) {
      try {
        final content = await lrcFile.readAsString();
        if (content.trim().isNotEmpty) {
          final parsed = parseLyricsText(
            content,
            sourceLabel: 'จากไฟล์ .lrc ในเครื่อง',
            sourceMode: LyricsSourceMode.file,
          );
          if (!parsed.isEmpty) return parsed;
        }
      } catch (_) {}
    }

    return null;
  }

  /// Loads lyrics from the internet across 5 sources in parallel (cached first unless forceRefresh).
  Future<LyricsResult?> getOnlineLyrics(
    Track track, {
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final cached = await _loadCachedLyrics(track.path);
      if (cached != null && cached.text.trim().isNotEmpty) {
        final parsed = parseLyricsText(
          cached.text,
          sourceLabel: 'จากอินเทอร์เน็ต (${cached.sourceName})',
          sourceMode: LyricsSourceMode.online,
        );
        if (!parsed.isEmpty) return parsed;
      }
    }

    final candidates = await searchAllSources(
      title: track.title,
      artist: track.artist,
      album: track.album,
      duration: track.duration,
    );

    if (candidates.isNotEmpty) {
      final best = candidates.first;
      await saveCachedOnlineLyrics(track.path, best.rawText, best.sourceName);
      final parsed = parseLyricsText(
        best.rawText,
        sourceLabel: 'ดึงจากอินเทอร์เน็ต (${best.sourceName})',
        sourceMode: LyricsSourceMode.online,
      );
      if (!parsed.isEmpty) return parsed;
    }

    return null;
  }

  /// Queries ALL 5 online lyrics sources in parallel and returns ranked candidates
  /// (Synced LRC first, duration-matched, then Plain text).
  /// Includes automatic Apple Music Thailand (iTunes TH) artist/title normalization
  /// so Thai songs with Thai artist tags (e.g. "ปาล์มมี่" -> "Palmy") match effortlessly!
  Future<List<OnlineLyricsCandidate>> searchAllSources({
    required String title,
    required String artist,
    String album = '',
    Duration? duration,
  }) async {
    final cleanTitle = _cleanTitle(title);
    final rawTitle = title.trim();
    final cleanArtist =
        artist == 'Unknown Artist' ? '' : _cleanArtist(artist);
    if (rawTitle.isEmpty && cleanTitle.isEmpty) return [];

    final effectiveTitle = cleanTitle.isNotEmpty ? cleanTitle : rawTitle;
    final coreTitle = _stripParentheses(effectiveTitle);

    // If song has Thai characters, quickly resolve official streaming Title & Artist
    // via Apple Music Thailand (e.g. "ซ่อนกลิ่น ปาล์มมี่" -> "ซ่อนกลิ่น" / "Palmy").
    String resolvedTitle = effectiveTitle;
    String resolvedArtist = cleanArtist;
    if (_containsThai('$effectiveTitle $cleanArtist')) {
      final resolved = await _resolveThaiOfficialMetadata(
        title: coreTitle.isNotEmpty ? coreTitle : effectiveTitle,
        artist: cleanArtist,
      );
      if (resolved != null) {
        if (resolved.title.isNotEmpty) resolvedTitle = resolved.title;
        if (resolved.artist.isNotEmpty) resolvedArtist = resolved.artist;
      }
    }

    final futures = <Future<List<OnlineLyricsCandidate>>>[
      _searchLrclib(
        title: resolvedTitle,
        coreTitle: coreTitle.isNotEmpty ? coreTitle : effectiveTitle,
        rawTitle: rawTitle,
        artist: resolvedArtist,
        rawArtist: cleanArtist,
        album: album,
        duration: duration,
      ),
      _searchNetEase(
        title: resolvedTitle,
        coreTitle: coreTitle.isNotEmpty ? coreTitle : effectiveTitle,
        artist: resolvedArtist,
      ),
      _searchKugou(
        title: resolvedTitle,
        coreTitle: coreTitle.isNotEmpty ? coreTitle : effectiveTitle,
        artist: resolvedArtist,
        duration: duration,
      ),
      _searchLyrist(
        title: resolvedTitle,
        artist: resolvedArtist,
      ),
      _searchLyricsOvh(
        title: resolvedTitle,
        artist: resolvedArtist,
      ),
    ];

    final lists = await Future.wait(futures);
    final all = <OnlineLyricsCandidate>[];
    final seenHashes = <int>{};

    for (final list in lists) {
      for (final c in list) {
        final norm = c.rawText.trim();
        if (norm.length < 20) continue;
        final key = '${c.sourceName}:${norm.hashCode}'.hashCode;
        if (seenHashes.add(key)) {
          all.add(c);
        }
      }
    }

    // Rank: Synced LRC first, then close duration match (±6s), then source priority
    int sourceRank(String s) {
      final idx = supportedSources.indexOf(s);
      return idx < 0 ? 99 : idx;
    }

    final targetSec = duration?.inSeconds ?? 0;
    bool isDurationClose(OnlineLyricsCandidate c) {
      if (targetSec <= 0 || c.durationSeconds == null) return false;
      return (c.durationSeconds! - targetSec).abs() <= 6;
    }

    all.sort((a, b) {
      if (a.isSynced != b.isSynced) return a.isSynced ? -1 : 1;
      final aClose = isDurationClose(a);
      final bClose = isDurationClose(b);
      if (aClose != bClose) return aClose ? -1 : 1;
      return sourceRank(a.sourceName).compareTo(sourceRank(b.sourceName));
    });

    return all;
  }

  static bool _containsThai(String s) => RegExp(r'[\u0E00-\u0E7F]').hasMatch(s);

  static String _stripParentheses(String raw) {
    final stripped = raw
        .replaceAll(RegExp(r'\s*[\(\[\{].*?[\)\]\}]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return stripped.isNotEmpty ? stripped : raw.trim();
  }

  /// Resolves Thai song title + Thai artist name to official streaming metadata
  /// via Apple Music Thailand (e.g. "ซ่อนกลิ่น ปาล์มมี่" -> "ซ่อนกลิ่น" / "Palmy").
  Future<({String title, String artist})?> _resolveThaiOfficialMetadata({
    required String title,
    required String artist,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 3)
      ..userAgent = 'VoxenMusicPlayerHiRes/1.0 (Flutter)';
    try {
      final term = artist.isNotEmpty ? '$title $artist' : title;
      final uri = Uri.https('itunes.apple.com', '/search', {
        'term': term,
        'country': 'TH',
        'entity': 'song',
        'limit': '1',
      });
      final json = await _getJson(client, uri);
      if (json is Map<String, dynamic>) {
        final results = json['results'] as List?;
        if (results != null && results.isNotEmpty && results.first is Map) {
          final first = results.first as Map;
          final t = (first['trackName'] as String?)?.trim() ?? '';
          final a = (first['artistName'] as String?)?.trim() ?? '';
          if (t.isNotEmpty || a.isNotEmpty) {
            return (title: _stripParentheses(t), artist: a);
          }
        }
      }
    } catch (_) {
    } finally {
      client.close(force: true);
    }
    return null;
  }

  /// Saves the online lyrics as the permanent replacement for this track.
  Future<void> saveReplacedLyrics(String trackPath, String rawLyrics) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_overridePrefix${trackPath.hashCode}', rawLyrics);
  }

  /// Saves selected online lyrics to cache for fast reload.
  Future<void> saveCachedOnlineLyrics(
    String trackPath,
    String lyrics,
    String sourceName,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_cachePrefix${trackPath.hashCode}', lyrics);
    await prefs.setString('$_cacheSourcePrefix${trackPath.hashCode}', sourceName);
  }

  // ==================== 1. LRCLIB (Synced + Plain) ====================

  Future<List<OnlineLyricsCandidate>> _searchLrclib({
    required String title,
    required String coreTitle,
    required String rawTitle,
    required String artist,
    required String rawArtist,
    required String album,
    Duration? duration,
  }) async {
    final out = <OnlineLyricsCandidate>[];
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..userAgent = 'VoxenMusicPlayerHiRes/1.0 (Flutter)';

    try {
      // 1. Exact match with resolved official Title + Artist
      if (artist.isNotEmpty) {
        final params = <String, String>{
          'track_name': title,
          'artist_name': artist,
          if (album.isNotEmpty) 'album_name': album,
          if (duration != null && duration.inSeconds > 0)
            'duration': duration.inSeconds.toString(),
        };
        final uri = Uri.https('lrclib.net', '/api/get', params);
        final json = await _getJson(client, uri);
        if (json is Map<String, dynamic>) {
          _addLrclibItem(out, json);
        }
      }

      // 2. Fuzzy search with resolved title + artist
      final query = artist.isNotEmpty ? '$title $artist' : title;
      final searchUri = Uri.https('lrclib.net', '/api/search', {'q': query});
      final results = await _getJson(client, searchUri);
      if (results is List) {
        for (final item in results.take(5)) {
          if (item is Map<String, dynamic>) {
            _addLrclibItem(out, item);
          }
        }
      }

      // 3. Thai-friendly title-only fallback (catches songs where artist tag is
      //    in Thai vs English or has different romanization, e.g. "ซ่อนกลิ่น")
      if (out.isEmpty && coreTitle.isNotEmpty) {
        final titleOnlyUri =
            Uri.https('lrclib.net', '/api/search', {'q': coreTitle});
        final titleResults = await _getJson(client, titleOnlyUri);
        if (titleResults is List) {
          for (final item in titleResults.take(6)) {
            if (item is Map<String, dynamic>) {
              _addLrclibItem(out, item);
            }
          }
        }
      }
    } catch (_) {
    } finally {
      client.close(force: true);
    }

    return out;
  }

  void _addLrclibItem(
    List<OnlineLyricsCandidate> out,
    Map<String, dynamic> item,
  ) {
    final t = (item['trackName'] as String?)?.trim() ?? '';
    final a = (item['artistName'] as String?)?.trim() ?? '';
    final dur = (item['duration'] as num?)?.round();
    final synced = (item['syncedLyrics'] as String?)?.trim();
    final plain = (item['plainLyrics'] as String?)?.trim();

    if (synced != null && synced.isNotEmpty) {
      out.add(OnlineLyricsCandidate(
        title: t,
        artist: a,
        sourceName: 'LRCLIB',
        isSynced: true,
        rawText: synced,
        durationSeconds: dur,
      ));
    } else if (plain != null && plain.isNotEmpty) {
      out.add(OnlineLyricsCandidate(
        title: t,
        artist: a,
        sourceName: 'LRCLIB',
        isSynced: false,
        rawText: plain,
        durationSeconds: dur,
      ));
    }
  }

  // ==================== 2. NetEase Cloud Music (Synced LRC — great for TH/JP/KR/EN) ====================

  Future<List<OnlineLyricsCandidate>> _searchNetEase({
    required String title,
    required String coreTitle,
    required String artist,
  }) async {
    final out = <OnlineLyricsCandidate>[];
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..userAgent =
          'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/120.0 Mobile Safari/537.36';

    try {
      final queries = <String>[
        if (artist.isNotEmpty) '$title $artist',
        if (coreTitle.isNotEmpty) coreTitle,
      ];
      List? songs;
      for (final q in queries) {
        final searchUri = Uri.https('music.163.com', '/api/search/get/web', {
          's': q,
          'type': '1',
          'limit': '4',
        });
        final searchJson = await _getJson(
          client,
          searchUri,
          headers: const {'Referer': 'https://music.163.com/'},
        );
        songs = (searchJson is Map<String, dynamic>)
            ? (searchJson['result']?['songs'] as List?)
            : null;
        if (songs != null && songs.isNotEmpty) break;
      }
      if (songs == null || songs.isEmpty) return out;

      for (final s in songs.take(3)) {
        if (s is! Map<String, dynamic>) continue;
        final id = s['id'];
        if (id == null) continue;
        final songName = (s['name'] as String?)?.trim() ?? title;
        final artists = (s['artists'] as List?)
                ?.whereType<Map>()
                .map((e) => (e['name'] ?? '').toString())
                .where((n) => n.isNotEmpty)
                .join(', ') ??
            artist;
        final durMs = (s['duration'] as num?)?.toInt();

        final lyricUri = Uri.https('music.163.com', '/api/song/lyric', {
          'id': id.toString(),
          'lv': '1',
          'kv': '1',
          'tv': '-1',
        });
        final lyricJson = await _getJson(
          client,
          lyricUri,
          headers: const {'Referer': 'https://music.163.com/'},
        );
        if (lyricJson is Map<String, dynamic>) {
          final lrcText =
              (lyricJson['lrc']?['lyric'] as String?)?.trim() ?? '';
          if (lrcText.isNotEmpty) {
            final hasSync = _lrcTimeRegex.hasMatch(lrcText);
            out.add(OnlineLyricsCandidate(
              title: songName,
              artist: artists,
              sourceName: 'NetEase',
              isSynced: hasSync,
              rawText: lrcText,
              durationSeconds: durMs != null ? (durMs / 1000).round() : null,
            ));
          }
        }
      }
    } catch (_) {
    } finally {
      client.close(force: true);
    }

    return out;
  }

  // ==================== 3. Kugou LRC (Synced LRC) ====================

  Future<List<OnlineLyricsCandidate>> _searchKugou({
    required String title,
    required String coreTitle,
    required String artist,
    Duration? duration,
  }) async {
    final out = <OnlineLyricsCandidate>[];
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..userAgent = 'VoxenMusicPlayerHiRes/1.0 (Flutter)';

    try {
      final keywords = <String>[
        if (artist.isNotEmpty) '$artist - $title',
        if (coreTitle.isNotEmpty) coreTitle,
      ];
      List? candidates;
      for (final keyword in keywords) {
        final params = <String, String>{
          'ver': '1',
          'man': 'yes',
          'client': 'pc',
          'keyword': keyword,
          if (duration != null && duration.inMilliseconds > 0)
            'duration': duration.inMilliseconds.toString(),
        };
        final searchUri = Uri.https('lyrics.kugou.com', '/search', params);
        final searchJson = await _getJson(client, searchUri);
        candidates = (searchJson is Map<String, dynamic>)
            ? (searchJson['candidates'] as List?)
            : null;
        if (candidates != null && candidates.isNotEmpty) break;
      }
      if (candidates == null || candidates.isEmpty) return out;

      for (final c in candidates.take(2)) {
        if (c is! Map<String, dynamic>) continue;
        final id = c['id']?.toString();
        final accesskey = c['accesskey']?.toString();
        if (id == null || accesskey == null) continue;

        final dlUri = Uri.https('lyrics.kugou.com', '/download', {
          'ver': '1',
          'client': 'pc',
          'id': id,
          'accesskey': accesskey,
          'fmt': 'lrc',
          'charset': 'utf8',
        });
        final dlJson = await _getJson(client, dlUri);
        if (dlJson is Map<String, dynamic>) {
          final b64 = (dlJson['content'] as String?)?.trim() ?? '';
          if (b64.isEmpty) continue;
          final decoded = utf8.decode(base64Decode(b64), allowMalformed: true).trim();
          if (decoded.isNotEmpty) {
            final songName = (c['song'] as String?)?.trim() ?? title;
            final singer = (c['singer'] as String?)?.trim() ?? artist;
            final durMs = (c['duration'] as num?)?.toInt();
            out.add(OnlineLyricsCandidate(
              title: songName,
              artist: singer,
              sourceName: 'Kugou',
              isSynced: _lrcTimeRegex.hasMatch(decoded),
              rawText: decoded,
              durationSeconds: durMs != null ? (durMs / 1000).round() : null,
            ));
          }
        }
      }
    } catch (_) {
    } finally {
      client.close(force: true);
    }

    return out;
  }

  // ==================== 4. Lyrist (Plain Lyrics — fast global catalog) ====================

  Future<List<OnlineLyricsCandidate>> _searchLyrist({
    required String title,
    required String artist,
  }) async {
    final out = <OnlineLyricsCandidate>[];
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..userAgent = 'VoxenMusicPlayerHiRes/1.0 (Flutter)';

    try {
      final path = artist.isNotEmpty
          ? '/api/${Uri.encodeComponent(title)}/${Uri.encodeComponent(artist)}'
          : '/api/${Uri.encodeComponent(title)}';
      final uri = Uri.https('lyrist.vercel.app', path);
      final json = await _getJson(client, uri);
      if (json is Map<String, dynamic>) {
        final text = (json['lyrics'] as String?)?.trim() ?? '';
        if (text.isNotEmpty) {
          out.add(OnlineLyricsCandidate(
            title: (json['title'] as String?)?.trim() ?? title,
            artist: (json['artist'] as String?)?.trim() ?? artist,
            sourceName: 'Lyrist',
            isSynced: _lrcTimeRegex.hasMatch(text),
            rawText: text,
          ));
        }
      }
    } catch (_) {
    } finally {
      client.close(force: true);
    }

    return out;
  }

  // ==================== 5. Lyrics.ovh (Plain Lyrics fallback) ====================

  Future<List<OnlineLyricsCandidate>> _searchLyricsOvh({
    required String title,
    required String artist,
  }) async {
    if (artist.isEmpty) return const [];
    final out = <OnlineLyricsCandidate>[];
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..userAgent = 'VoxenMusicPlayerHiRes/1.0 (Flutter)';

    try {
      final path =
          '/v1/${Uri.encodeComponent(artist)}/${Uri.encodeComponent(title)}';
      final uri = Uri.https('api.lyrics.ovh', path);
      final json = await _getJson(client, uri);
      if (json is Map<String, dynamic>) {
        final text = (json['lyrics'] as String?)?.trim() ?? '';
        if (text.isNotEmpty) {
          out.add(OnlineLyricsCandidate(
            title: title,
            artist: artist,
            sourceName: 'Lyrics.ovh',
            isSynced: false,
            rawText: text,
          ));
        }
      }
    } catch (_) {
    } finally {
      client.close(force: true);
    }

    return out;
  }

  // ==================== Helpers ====================

  static String _cleanTitle(String raw) {
    var s = raw.trim();
    // Remove common noise tags (both English & Thai)
    s = s.replaceAll(
      RegExp(
        r'[\(\[\{].*?(official|mv|video|lyric|audio|remaster|feat\.|ft\.|hd|hq|flac|24bit|hi-res|live|ver\.|version|เนื้อเพลง|ร้องสด|ต้นฉบับ|เวอร์ชัน).*?[\)\]\}]',
        caseSensitive: false,
      ),
      '',
    );
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s;
  }

  static String _cleanArtist(String raw) {
    var s = raw.trim();
    // Take primary artist before feat. / ft. / & / ,
    s = s.replaceAll(RegExp(r'\s+(feat\.|ft\.|featuring)\s+.*$', caseSensitive: false), '');
    return s.trim();
  }

  Future<dynamic> _getJson(
    HttpClient client,
    Uri uri, {
    Map<String, String>? headers,
  }) async {
    final request = await client.getUrl(uri);
    headers?.forEach((k, v) => request.headers.set(k, v));
    final response = await request.close().timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) return null;
    final body = await response.transform(utf8.decoder).join();
    return jsonDecode(body);
  }

  Future<({String text, String sourceName})?> _loadCachedLyrics(
      String trackPath) async {
    final prefs = await SharedPreferences.getInstance();
    final text = prefs.getString('$_cachePrefix${trackPath.hashCode}');
    if (text == null || text.trim().isEmpty) return null;
    final src =
        prefs.getString('$_cacheSourcePrefix${trackPath.hashCode}') ?? 'LRCLIB';
    return (text: text, sourceName: src);
  }

  Future<String?> _loadOverrideLyrics(String trackPath) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('$_overridePrefix${trackPath.hashCode}');
  }

  /// Parses LRC synced lyrics or plain text lyrics.
  static LyricsResult parseLyricsText(
    String rawText, {
    required String sourceLabel,
    LyricsSourceMode sourceMode = LyricsSourceMode.file,
  }) {
    final rawLines = rawText.replaceAll('\r\n', '\n').split('\n');
    final syncedLines = <LyricsLine>[];

    for (final line in rawLines) {
      final matches = _lrcTimeRegex.allMatches(line).toList();
      if (matches.isEmpty) continue;
      final text = line.replaceAll(_lrcTimeRegex, '').trim();
      for (final m in matches) {
        final min = int.tryParse(m.group(1) ?? '0') ?? 0;
        final sec = int.tryParse(m.group(2) ?? '0') ?? 0;
        final fracStr = m.group(3) ?? '0';
        final ms = fracStr.length == 2
            ? (int.tryParse(fracStr) ?? 0) * 10
            : (fracStr.length == 1
                ? (int.tryParse(fracStr) ?? 0) * 100
                : (int.tryParse(fracStr) ?? 0));
        syncedLines.add(
          LyricsLine(
            timestamp: Duration(minutes: min, seconds: sec, milliseconds: ms),
            text: text.isEmpty ? '♪' : text,
          ),
        );
      }
    }

    if (syncedLines.isNotEmpty) {
      syncedLines.sort((a, b) => a.timestamp!.compareTo(b.timestamp!));
      return LyricsResult(
        lines: syncedLines,
        isSynced: true,
        sourceLabel: sourceLabel,
        rawText: rawText,
        sourceMode: sourceMode,
      );
    }

    final plainLines = rawLines
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .map((l) => LyricsLine(text: l))
        .toList();

    return LyricsResult(
      lines: plainLines,
      isSynced: false,
      sourceLabel: sourceLabel,
      rawText: rawText,
      sourceMode: sourceMode,
    );
  }
}
