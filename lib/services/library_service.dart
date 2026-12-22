import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/track.dart';

class PowerampImportResult {
  final String playlistName;
  final List<String> matchedTrackPaths;
  final List<Track> newlyDiscoveredTracks;
  final int totalEntries;

  const PowerampImportResult({
    required this.playlistName,
    required this.matchedTrackPaths,
    required this.newlyDiscoveredTracks,
    required this.totalEntries,
  });
}

class LibraryService {
  static const _foldersKey = 'sf_folders_v1';
  static const _playlistsKey = 'sf_playlists_v1';
  static const _favoritesKey = 'sf_favorites_v1';
  static const _customCoversKey = 'sf_custom_covers_v1';
  static const _eqSettingsKey = 'sf_eq_settings_v1';
  static const _zoomLevelKey = 'sf_zoom_level_v1';
  static const _playCountsKey = 'sf_play_counts_v1';

  Future<Map<String, int>> loadPlayCounts() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_playCountsKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return map.map((k, v) => MapEntry(k, (v as num).toInt()));
    } catch (_) {
      return {};
    }
  }

  Future<void> savePlayCounts(Map<String, int> counts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_playCountsKey, jsonEncode(counts));
  }

  Future<SongListZoomLevel> loadZoomLevel() async {
    final prefs = await SharedPreferences.getInstance();
    final idx = prefs.getInt(_zoomLevelKey);
    if (idx != null && idx >= 0 && idx < SongListZoomLevel.values.length) {
      return SongListZoomLevel.values[idx];
    }
    return SongListZoomLevel.normalList;
  }

  Future<void> saveZoomLevel(SongListZoomLevel level) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_zoomLevelKey, level.index);
  }

  Future<File> _getLibraryCacheFile() async {
    final appDir = await getApplicationDocumentsDirectory();
    return File(p.join(appDir.path, 'library_cache_log.json'));
  }

  Future<List<Track>> loadCachedLibrary(Map<String, String> customCovers) async {
    try {
      final cacheFile = await _getLibraryCacheFile();
      if (!await cacheFile.exists()) return [];
      final raw = await cacheFile.readAsString();
      if (raw.trim().isEmpty) return [];
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) {
            final map = e as Map<String, dynamic>;
            final path = map['path'] as String?;
            return Track.fromCacheJson(
              map,
              customCoverPath: path != null ? customCovers[path] : null,
            );
          })
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCachedLibrary(List<Track> tracks) async {
    try {
      final cacheFile = await _getLibraryCacheFile();
      final encoded = jsonEncode(tracks.map((t) => t.toCacheJson()).toList());
      await cacheFile.writeAsString(encoded, flush: true);
    } catch (_) {}
  }

  static const Set<String> supportedExtensions = {
    '.flac',
    '.mp3',
    '.wav',
    '.m4a',
    '.aac',
    '.ogg',
    '.opus',
    '.alac',
    '.aiff',
    '.wma',
  };

  Future<List<FolderConfig>> loadFolders() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_foldersKey);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => FolderConfig.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> saveFolders(List<FolderConfig> folders) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(folders.map((e) => e.toJson()).toList());
    await prefs.setString(_foldersKey, encoded);
  }

  Future<List<PlaylistModel>> loadPlaylists() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_playlistsKey);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => PlaylistModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> savePlaylists(List<PlaylistModel> playlists) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(playlists.map((e) => e.toJson()).toList());
    await prefs.setString(_playlistsKey, encoded);
  }

  /// Builds standard UTF-8 M3U8 playlist content (compatible with Poweramp & other players).
  String buildM3u8Content(PlaylistModel playlist, List<Track> allTracks) {
    final trackMap = {for (final t in allTracks) t.path: t};
    final buf = StringBuffer()..writeln('#EXTM3U');
    for (final path in playlist.trackPaths) {
      final t = trackMap[path];
      if (t != null) {
        final secs = t.duration.inSeconds;
        buf.writeln('#EXTINF:$secs,${t.artist} - ${t.title}');
      }
      buf.writeln(path);
    }
    return buf.toString();
  }

  String _sanitizeFileName(String name) {
    final cleaned = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    return cleaned.isEmpty ? 'playlist' : cleaned;
  }

  /// Auto-saves all playlists as .m3u8 files inside app storage (and attempts
  /// to mirror to /storage/emulated/0/Music/VoxenPlaylists on Android).
  Future<void> syncPlaylistsToM3u8Files(
    List<PlaylistModel> playlists,
    List<Track> allTracks,
  ) async {
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final appPlaylistsDir = Directory(p.join(appDir.path, 'playlists'));
      if (!await appPlaylistsDir.exists()) {
        await appPlaylistsDir.create(recursive: true);
      }

      final activeFileNames = <String>{};
      for (final pl in playlists) {
        final fileName = '${_sanitizeFileName(pl.name)}.m3u8';
        activeFileNames.add(fileName);
        final content = buildM3u8Content(pl, allTracks);
        await File(p.join(appPlaylistsDir.path, fileName))
            .writeAsString(content, flush: true);

        // Best-effort mirror to public Music/VoxenPlaylists on Android
        if (Platform.isAndroid) {
          try {
            final pubDir = Directory('/storage/emulated/0/Music/VoxenPlaylists');
            if (!await pubDir.exists()) {
              await pubDir.create(recursive: true);
            }
            await File(p.join(pubDir.path, fileName))
                .writeAsString(content, flush: true);
          } catch (_) {}
        }
      }

      // Clean up deleted/renamed old .m3u8 files in app storage
      await for (final entity in appPlaylistsDir.list()) {
        if (entity is File && entity.path.endsWith('.m3u8')) {
          if (!activeFileNames.contains(p.basename(entity.path))) {
            try {
              await entity.delete();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
  }

  Future<Set<String>> loadFavorites() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_favoritesKey) ?? [];
    return list.toSet();
  }

  Future<void> saveFavorites(Set<String> favorites) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_favoritesKey, favorites.toList());
  }

  Future<Map<String, String>> loadCustomCovers() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_customCoversKey);
    if (raw == null || raw.isEmpty) return {};
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return map.map((key, value) => MapEntry(key, value.toString()));
  }

  Future<void> saveCustomCovers(Map<String, String> covers) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_customCoversKey, jsonEncode(covers));
  }

  Future<Map<String, dynamic>?> loadEqSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_eqSettingsKey);
    if (raw == null || raw.isEmpty) return null;
    return jsonDecode(raw) as Map<String, dynamic>;
  }

  Future<void> saveEqSettings(Map<String, dynamic> settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_eqSettingsKey, jsonEncode(settings));
  }

  /// Incremental smart scan: reuses cached track metadata when file size & modified
  /// timestamp are unchanged, and reports live (processed, total, fileName) progress.
  Future<List<Track>> scanFolders(
    List<FolderConfig> folders,
    Map<String, String> customCovers, {
    List<Track> existingCache = const [],
    void Function(int processed, int total, String currentFile)? onProgress,
  }) async {
    // Phase 1: Fast file discovery so we know exact total count for the progress bar
    onProgress?.call(0, 0, 'กำลังค้นหาไฟล์เพลงในโฟลเดอร์...');
    final audioFiles = <File>[];
    final seenPaths = <String>{};

    for (final folder in folders) {
      if (!folder.enabled) continue;
      final dir = Directory(folder.path);
      if (!await dir.exists()) continue;

      try {
        await for (final entity
            in dir.list(recursive: true, followLinks: false)) {
          if (entity is! File) continue;
          final ext = p.extension(entity.path).toLowerCase();
          if (!supportedExtensions.contains(ext)) continue;
          if (!seenPaths.add(entity.path)) continue;
          audioFiles.add(entity);
        }
      } catch (_) {}
    }

    // Phase 2: Read metadata / reuse cache with live progress updates
    final tracks = <Track>[];
    final cacheMap = {for (final t in existingCache) t.path: t};
    final hasPreviousScan = existingCache.isNotEmpty;
    final total = audioFiles.length;
    onProgress?.call(0, total, 'พบ $total ไฟล์');

    for (int i = 0; i < total; i++) {
      final entity = audioFiles[i];
      if (i % 12 == 0 || i == total - 1) {
        onProgress?.call(i + 1, total, p.basename(entity.path));
        // Yield a micro-frame periodically so the 120Hz progress bar animates smoothly
        await Future<void>.delayed(Duration.zero);
      }

      final cached = cacheMap[entity.path];
      if (cached != null) {
        try {
          final stat = await entity.stat();
          final sameSize = stat.size == cached.fileSizeBytes;
          final sameTime = cached.dateAdded != null &&
              stat.modified.difference(cached.dateAdded!).abs().inSeconds <= 2;
          if (sameSize && sameTime) {
            tracks.add(
              cached.copyWith(
                isNewlyAdded: false,
                customCoverPath: customCovers[entity.path],
              ),
            );
            continue;
          }
        } catch (_) {}
      }

      final track = await readTrackFromFile(
        entity,
        customCoverPath: customCovers[entity.path],
        isNewlyAdded: hasPreviousScan && cached == null,
      );
      if (track != null) {
        tracks.add(track);
      }
    }

    // Default sort by newest added first
    tracks.sort((a, b) {
      final da = a.dateAdded ?? DateTime.fromMillisecondsSinceEpoch(0);
      final db = b.dateAdded ?? DateTime.fromMillisecondsSinceEpoch(0);
      return db.compareTo(da);
    });

    await saveCachedLibrary(tracks);
    return tracks;
  }

  /// Reads full metadata from file tags (prioritizing embedded title/artist/album/lyrics
  /// over raw filename) and caches embedded cover art to disk for instant future loads.
  Future<Track?> readTrackFromFile(
    File file, {
    String? customCoverPath,
    bool isNewlyAdded = false,
  }) async {
    try {
      final stat = await file.stat();
      final ext = p.extension(file.path).replaceFirst('.', '').toUpperCase();
      final fileName = p.basenameWithoutExtension(file.path);
      final folderPath = p.dirname(file.path);

      String? tagTitle;
      String? tagArtist;
      String? tagAlbum;
      String? tagLyrics;
      int? bitrate;
      int? sampleRate;
      Duration duration = Duration.zero;
      int? year;
      int? trackNumber;
      String? genre;
      Uint8List? embeddedCoverBytes;

      try {
        final meta = readMetadata(file, getImage: true);
        if (meta.title != null && meta.title!.trim().isNotEmpty) {
          tagTitle = meta.title!.trim();
        }
        if (meta.artist != null && meta.artist!.trim().isNotEmpty) {
          tagArtist = meta.artist!.trim();
        }
        if (meta.album != null && meta.album!.trim().isNotEmpty) {
          tagAlbum = meta.album!.trim();
        }
        if (meta.lyrics != null && meta.lyrics!.trim().isNotEmpty) {
          tagLyrics = meta.lyrics!.trim();
        }
        bitrate = meta.bitrate;
        sampleRate = meta.sampleRate;
        if (meta.duration != null) {
          duration = meta.duration!;
        }
        year = meta.year?.year;
        trackNumber = meta.trackNumber;
        if (meta.genres.isNotEmpty) {
          genre = meta.genres.join(', ');
        }
        if (meta.pictures.isNotEmpty) {
          embeddedCoverBytes = meta.pictures.first.bytes;
        }
      } catch (_) {}

      // Secondary deep-tag read if title or lyrics were missed by generic parser
      if (tagTitle == null || tagLyrics == null) {
        try {
          final rawTag = readAllMetadata(file);
          if (rawTag is VorbisMetadata) {
            tagTitle ??= rawTag.title.firstOrNull?.trim();
            tagArtist ??= rawTag.artist.firstOrNull?.trim();
            tagAlbum ??= rawTag.album.firstOrNull?.trim();
            tagLyrics ??= rawTag.lyric?.trim();
          } else if (rawTag is Mp3Metadata) {
            tagTitle ??= rawTag.songName?.trim();
            tagArtist ??= rawTag.leadPerformer?.trim();
            tagAlbum ??= rawTag.album?.trim();
            tagLyrics ??= rawTag.lyric?.trim();
          } else if (rawTag is Mp4Metadata) {
            tagTitle ??= rawTag.title?.trim();
            tagArtist ??= rawTag.artist?.trim();
            tagAlbum ??= rawTag.album?.trim();
            tagLyrics ??= rawTag.lyrics?.trim();
          } else if (rawTag is RiffMetadata) {
            tagTitle ??= rawTag.title?.trim();
            tagArtist ??= rawTag.artist?.trim();
            tagAlbum ??= rawTag.album?.trim();
          } else if (rawTag is ApeMetadata) {
            tagTitle ??= rawTag.title?.trim();
            tagArtist ??= rawTag.artist?.trim();
            tagAlbum ??= rawTag.album?.trim();
            tagLyrics ??= rawTag.lyric?.trim();
          }
        } catch (_) {}
      }

      final resolvedTitle = (tagTitle != null && tagTitle.isNotEmpty)
          ? tagTitle
          : fileName;
      final resolvedArtist = (tagArtist != null && tagArtist.isNotEmpty)
          ? tagArtist
          : 'Unknown Artist';
      final resolvedAlbum = (tagAlbum != null && tagAlbum.isNotEmpty)
          ? tagAlbum
          : p.basename(folderPath);

      // Cache embedded cover art to disk so future app launches load covers instantly
      String? cachedEmbeddedCoverPath;
      if (embeddedCoverBytes != null && embeddedCoverBytes.isNotEmpty) {
        try {
          final appDir = await getApplicationDocumentsDirectory();
          final coverCacheDir = Directory(p.join(appDir.path, 'cover_cache'));
          if (!await coverCacheDir.exists()) {
            await coverCacheDir.create(recursive: true);
          }
          final cacheImg = File(
            p.join(coverCacheDir.path, 'emb_${file.path.hashCode.abs()}.jpg'),
          );
          if (!await cacheImg.exists()) {
            await cacheImg.writeAsBytes(embeddedCoverBytes, flush: true);
          }
          cachedEmbeddedCoverPath = cacheImg.path;
        } catch (_) {}
      }

      // Verify custom cover still exists on disk
      String? validCustomCover = customCoverPath;
      if (validCustomCover != null && !await File(validCustomCover).exists()) {
        validCustomCover = null;
      }

      return Track(
        id: file.path,
        path: file.path,
        folderPath: folderPath,
        title: resolvedTitle,
        artist: resolvedArtist,
        album: resolvedAlbum,
        format: ext.isEmpty ? 'AUDIO' : ext,
        bitrate: bitrate,
        sampleRate: sampleRate,
        fileSizeBytes: stat.size,
        duration: duration,
        dateAdded: stat.modified,
        isNewlyAdded: isNewlyAdded,
        year: year,
        trackNumber: trackNumber,
        genre: genre,
        embeddedLyrics: tagLyrics,
        customCoverPath: validCustomCover,
        cachedEmbeddedCoverPath: cachedEmbeddedCoverPath,
        embeddedCoverBytes: cachedEmbeddedCoverPath == null
            ? embeddedCoverBytes
            : null,
      );
    } catch (_) {
      return null;
    }
  }

  /// Imports a Poweramp playlist file (.m3u, .m3u8, .pls) and matches tracks
  /// both by exact path on disk and by smart filename/parent-folder lookup.
  Future<PowerampImportResult> importPowerampPlaylistFile({
    required String playlistFilePath,
    required List<Track> existingLibrary,
    required Map<String, String> customCovers,
  }) async {
    final file = File(playlistFilePath);
    final playlistName = p.basenameWithoutExtension(playlistFilePath);
    final playlistDir = p.dirname(playlistFilePath);
    final ext = p.extension(playlistFilePath).toLowerCase();

    String rawContent;
    try {
      rawContent = await file.readAsString(encoding: utf8);
    } catch (_) {
      rawContent = await file.readAsString(encoding: latin1);
    }

    final rawEntries = <String>[];
    final lines = rawContent.replaceAll('\r\n', '\n').split('\n');

    if (ext == '.pls') {
      for (final line in lines) {
        final trimmed = line.trim();
        if (trimmed.toLowerCase().startsWith('file') && trimmed.contains('=')) {
          final eqIdx = trimmed.indexOf('=');
          final entry = trimmed.substring(eqIdx + 1).trim();
          if (entry.isNotEmpty) rawEntries.add(entry);
        }
      }
    } else {
      // .m3u / .m3u8 (Poweramp standard format)
      for (final line in lines) {
        final trimmed = line.trim();
        if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
        rawEntries.add(trimmed);
      }
    }

    // Build lookup maps for fast matching against existing library
    final byExactPath = <String, Track>{};
    final byLowerPath = <String, Track>{};
    final byFileName = <String, List<Track>>{};
    for (final t in existingLibrary) {
      byExactPath[t.path] = t;
      byLowerPath[t.path.toLowerCase()] = t;
      final nameKey = p.basename(t.path).toLowerCase();
      byFileName.putIfAbsent(nameKey, () => []).add(t);
    }

    final matchedPaths = <String>[];
    final seenMatched = <String>{};
    final newlyDiscovered = <Track>[];

    for (var entry in rawEntries) {
      // Clean file:// prefix and URI encoding if present
      if (entry.startsWith('file://')) {
        try {
          entry = Uri.parse(entry).toFilePath();
        } catch (_) {
          entry = Uri.decodeFull(entry.replaceFirst('file://', ''));
        }
      }

      // Normalize separators
      final normalized = entry.replaceAll('\\', Platform.pathSeparator);
      final candidates = <String>[
        normalized,
        if (!p.isAbsolute(normalized)) p.normalize(p.join(playlistDir, normalized)),
        // Poweramp often writes Android paths like /storage/emulated/0/... or relative SD paths
        if (normalized.startsWith('/')) normalized,
      ];

      String? resolvedPath;

      // 1. Try exact match in library
      for (final cand in candidates) {
        final found = byExactPath[cand] ?? byLowerPath[cand.toLowerCase()];
        if (found != null) {
          resolvedPath = found.path;
          break;
        }
      }

      // 2. Try checking if file exists directly on disk
      if (resolvedPath == null) {
        for (final cand in candidates) {
          final f = File(cand);
          if (await f.exists()) {
            resolvedPath = f.path;
            if (!byExactPath.containsKey(f.path)) {
              final track = await readTrackFromFile(
                f,
                customCoverPath: customCovers[f.path],
              );
              if (track != null) {
                newlyDiscovered.add(track);
                byExactPath[track.path] = track;
              }
            }
            break;
          }
        }
      }

      // 3. Smart Poweramp fallback: match by filename (and parent folder if ambiguous)
      if (resolvedPath == null) {
        final baseName = p.basename(normalized).toLowerCase();
        final matches = byFileName[baseName];
        if (matches != null && matches.isNotEmpty) {
          if (matches.length == 1) {
            resolvedPath = matches.first.path;
          } else {
            final entryParent = p.basename(p.dirname(normalized)).toLowerCase();
            final parentMatch = matches.where(
              (t) => p.basename(t.folderPath).toLowerCase() == entryParent,
            );
            resolvedPath = (parentMatch.isNotEmpty
                    ? parentMatch.first
                    : matches.first)
                .path;
          }
        }
      }

      if (resolvedPath != null && seenMatched.add(resolvedPath)) {
        matchedPaths.add(resolvedPath);
      }
    }

    // Re-read metadata for any matched track whose title still equals raw filename
    // so imported Poweramp playlists ALWAYS display proper embedded Tag titles!
    final refreshedTracks = <Track>[];
    for (final path in matchedPaths) {
      final existing = byExactPath[path];
      if (existing != null) {
        final rawFileName = p.basenameWithoutExtension(path);
        if (existing.title == rawFileName) {
          final fresh = await readTrackFromFile(
            File(path),
            customCoverPath: customCovers[path],
          );
          if (fresh != null && fresh.title != rawFileName) {
            refreshedTracks.add(fresh);
          }
        }
      }
    }

    return PowerampImportResult(
      playlistName: playlistName,
      matchedTrackPaths: matchedPaths,
      newlyDiscoveredTracks: [...newlyDiscovered, ...refreshedTracks],
      totalEntries: rawEntries.length,
    );
  }

  /// Copies the user-selected cover image into app storage and optionally
  /// attempts to embed it directly into the audio file metadata.
  Future<({String path, bool embedded})> saveCustomCoverForTrack({
    required String trackPath,
    required String sourceImagePath,
    bool embedIntoAudioFile = true,
  }) async {
    final ext = p.extension(sourceImagePath).toLowerCase();
    final safeExt =
        (ext == '.png' || ext == '.jpg' || ext == '.jpeg' || ext == '.webp')
            ? ext
            : '.jpg';
    final bytes = await File(sourceImagePath).readAsBytes();
    return saveCustomCoverBytesForTrack(
      trackPath: trackPath,
      bytes: bytes,
      extension: safeExt,
      embedIntoAudioFile: embedIntoAudioFile,
    );
  }

  /// Saves raw image bytes (e.g. downloaded from online HD cover search) as the
  /// track's custom cover and attempts to embed it into the audio file metadata.
  /// Returns `(savedCachePath, embeddedInAudioFile)`.
  Future<({String path, bool embedded})> saveCustomCoverBytesForTrack({
    required String trackPath,
    required Uint8List bytes,
    String extension = '.jpg',
    bool embedIntoAudioFile = true,
  }) async {
    final appDir = await getApplicationDocumentsDirectory();
    final coversDir = Directory(p.join(appDir.path, 'custom_covers'));
    if (!await coversDir.exists()) {
      await coversDir.create(recursive: true);
    }

    final safeExt = (extension == '.png' ||
            extension == '.jpg' ||
            extension == '.jpeg' ||
            extension == '.webp')
        ? extension
        : '.jpg';
    final hash = trackPath.hashCode.abs().toString();
    final destPath = p.join(
      coversDir.path,
      'cover_${hash}_${DateTime.now().millisecondsSinceEpoch}$safeExt',
    );

    await File(destPath).writeAsBytes(bytes, flush: true);

    bool embedded = false;
    if (embedIntoAudioFile) {
      try {
        final mime = safeExt == '.png' ? 'image/png' : 'image/jpeg';
        updateMetadata(File(trackPath), (metadata) {
          metadata.setPictures([
            Picture(bytes, mime, PictureType.coverFront),
          ]);
        });
        embedded = true;
      } catch (_) {
        embedded = false;
      }
    }

    return (path: destPath, embedded: embedded);
  }

  /// Writes edited metadata tags (title, artist, album, year, trackNumber,
  /// genre, lyrics, and optional cover art) directly into the audio file!
  Future<bool> writeTrackTagsToFile({
    required String trackPath,
    required String title,
    required String artist,
    required String album,
    int? year,
    int? trackNumber,
    String? genre,
    String? lyrics,
    Uint8List? coverBytes,
    String coverMime = 'image/jpeg',
  }) async {
    try {
      updateMetadata(File(trackPath), (metadata) {
        metadata.setTitle(title);
        metadata.setArtist(artist);
        metadata.setAlbum(album);
        if (year != null && year > 0) {
          metadata.setYear(DateTime(year));
        }
        if (trackNumber != null && trackNumber > 0) {
          metadata.setTrackNumber(trackNumber);
        }
        if (genre != null) {
          final cleaned = genre.trim();
          metadata.setGenres(cleaned.isEmpty ? [] : [cleaned]);
        }
        if (lyrics != null) {
          metadata.setLyrics(lyrics);
        }
        if (coverBytes != null && coverBytes.isNotEmpty) {
          metadata.setPictures([
            Picture(coverBytes, coverMime, PictureType.coverFront),
          ]);
        }
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Attempts to write replacement lyrics directly into the audio file's metadata tag.
  Future<bool> embedLyricsIntoAudioFile(
      String trackPath, String rawLyrics) async {
    try {
      updateMetadata(File(trackPath), (metadata) {
        metadata.setLyrics(rawLyrics);
      });
      return true;
    } catch (_) {
      return false;
    }
  }
}
