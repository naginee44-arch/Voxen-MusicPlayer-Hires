import 'dart:typed_data';

enum TrackSortMode {
  recentlyAdded,
  title,
  artist,
  album,
}

enum SongListZoomLevel {
  textGrid2, // 0: เล็กสุด 2 คอลัมน์ ไม่มีรูป (ชื่อเพลง + เวลา/format)
  textList1, // 1: รายการข้อความ 1 คอลัมน์ ไม่มีรูป
  compactList, // 2: รายการรูปเล็ก (38px)
  normalList, // 3: รายการรูปกลาง (58px)
  largeList, // 4: รายการรูปใหญ่ (84px)
  grid3, // 5: ตารางปก 3 คอลัมน์
  grid2, // 6: ตารางปกใหญ่ 2 คอลัมน์
}

class Track {
  final String id;
  final String path;
  final String folderPath;
  final String title;
  final String artist;
  final String album;
  final String format;
  final int? bitrate; // bps or kbps depending on parser
  final int? sampleRate; // Hz
  final int fileSizeBytes;
  final Duration duration;
  final DateTime? dateAdded;
  final bool isNewlyAdded;
  final int? year;
  final int? trackNumber;
  final String? genre;
  final String? embeddedLyrics;
  final String? customCoverPath;
  final String? cachedEmbeddedCoverPath;
  final Uint8List? embeddedCoverBytes;

  const Track({
    required this.id,
    required this.path,
    required this.folderPath,
    required this.title,
    required this.artist,
    required this.album,
    required this.format,
    this.bitrate,
    this.sampleRate,
    required this.fileSizeBytes,
    required this.duration,
    this.dateAdded,
    this.isNewlyAdded = false,
    this.year,
    this.trackNumber,
    this.genre,
    this.embeddedLyrics,
    this.customCoverPath,
    this.cachedEmbeddedCoverPath,
    this.embeddedCoverBytes,
  });

  /// True if newly discovered in latest scan OR file was added within the last 7 days.
  bool get showNewBadge {
    if (isNewlyAdded) return true;
    if (dateAdded == null) return false;
    return DateTime.now().difference(dateAdded!).inDays <= 7;
  }

  bool get isHiRes {
    final fmt = format.toUpperCase();
    if (fmt == 'FLAC' || fmt == 'WAV' || fmt == 'ALAC' || fmt == 'AIFF') {
      return true;
    }
    if (sampleRate != null && sampleRate! > 48000) {
      return true;
    }
    return false;
  }

  String get formattedBitrate {
    if (bitrate == null || bitrate! <= 0) return '-';
    final kbps = bitrate! > 10000 ? (bitrate! / 1000).round() : bitrate!;
    return '$kbps kbps';
  }

  String get formattedSampleRate {
    if (sampleRate == null || sampleRate! <= 0) return '-';
    final khz = sampleRate! / 1000.0;
    final formatted = khz == khz.roundToDouble()
        ? khz.toInt().toString()
        : khz.toStringAsFixed(1);
    return '$formatted kHz';
  }

  String get formattedFileSize {
    if (fileSizeBytes <= 0) return '-';
    final mb = fileSizeBytes / (1024 * 1024);
    return '${mb.toStringAsFixed(2)} MB';
  }

  String get audioQualitySummary {
    final parts = <String>[format.toUpperCase()];
    if (sampleRate != null && sampleRate! > 0) {
      parts.add(formattedSampleRate);
    }
    if (bitrate != null && bitrate! > 0) {
      parts.add(formattedBitrate);
    }
    return parts.join(' • ');
  }

  /// Sample rate & bitrate without repeating the format name (e.g. "44.1 kHz • 706 kbps").
  String get audioSpecsOnly {
    final parts = <String>[];
    if (sampleRate != null && sampleRate! > 0) {
      parts.add(formattedSampleRate);
    }
    if (bitrate != null && bitrate! > 0) {
      parts.add(formattedBitrate);
    }
    return parts.join(' • ');
  }

  Track copyWith({
    String? title,
    String? artist,
    String? album,
    Duration? duration,
    bool? isNewlyAdded,
    int? year,
    int? trackNumber,
    String? genre,
    String? embeddedLyrics,
    String? customCoverPath,
    bool clearCustomCover = false,
    String? cachedEmbeddedCoverPath,
    Uint8List? embeddedCoverBytes,
  }) {
    return Track(
      id: id,
      path: path,
      folderPath: folderPath,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      format: format,
      bitrate: bitrate,
      sampleRate: sampleRate,
      fileSizeBytes: fileSizeBytes,
      duration: duration ?? this.duration,
      dateAdded: dateAdded,
      isNewlyAdded: isNewlyAdded ?? this.isNewlyAdded,
      year: year ?? this.year,
      trackNumber: trackNumber ?? this.trackNumber,
      genre: genre ?? this.genre,
      embeddedLyrics: embeddedLyrics ?? this.embeddedLyrics,
      customCoverPath: clearCustomCover
          ? null
          : (customCoverPath ?? this.customCoverPath),
      cachedEmbeddedCoverPath:
          cachedEmbeddedCoverPath ?? this.cachedEmbeddedCoverPath,
      embeddedCoverBytes: embeddedCoverBytes ?? this.embeddedCoverBytes,
    );
  }

  Map<String, dynamic> toCacheJson() => {
        'id': id,
        'path': path,
        'folderPath': folderPath,
        'title': title,
        'artist': artist,
        'album': album,
        'format': format,
        'bitrate': bitrate,
        'sampleRate': sampleRate,
        'fileSizeBytes': fileSizeBytes,
        'durationMs': duration.inMilliseconds,
        'dateAdded': dateAdded?.toIso8601String(),
        'isNewlyAdded': isNewlyAdded,
        'year': year,
        'trackNumber': trackNumber,
        'genre': genre,
        'embeddedLyrics': embeddedLyrics,
        'cachedEmbeddedCoverPath': cachedEmbeddedCoverPath,
      };

  factory Track.fromCacheJson(
    Map<String, dynamic> json, {
    String? customCoverPath,
  }) {
    return Track(
      id: json['id'] as String? ?? json['path'] as String,
      path: json['path'] as String,
      folderPath: json['folderPath'] as String? ?? '',
      title: json['title'] as String? ?? 'Unknown',
      artist: json['artist'] as String? ?? 'Unknown Artist',
      album: json['album'] as String? ?? '',
      format: json['format'] as String? ?? 'AUDIO',
      bitrate: (json['bitrate'] as num?)?.toInt(),
      sampleRate: (json['sampleRate'] as num?)?.toInt(),
      fileSizeBytes: (json['fileSizeBytes'] as num?)?.toInt() ?? 0,
      duration: Duration(milliseconds: (json['durationMs'] as num?)?.toInt() ?? 0),
      dateAdded: DateTime.tryParse(json['dateAdded'] as String? ?? ''),
      isNewlyAdded: json['isNewlyAdded'] as bool? ?? false,
      year: (json['year'] as num?)?.toInt(),
      trackNumber: (json['trackNumber'] as num?)?.toInt(),
      genre: json['genre'] as String?,
      embeddedLyrics: json['embeddedLyrics'] as String?,
      customCoverPath: customCoverPath,
      cachedEmbeddedCoverPath: json['cachedEmbeddedCoverPath'] as String?,
    );
  }
}

class FolderConfig {
  final String path;
  final bool enabled;

  const FolderConfig({
    required this.path,
    this.enabled = true,
  });

  FolderConfig copyWith({bool? enabled}) {
    return FolderConfig(
      path: path,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, dynamic> toJson() => {
        'path': path,
        'enabled': enabled,
      };

  factory FolderConfig.fromJson(Map<String, dynamic> json) => FolderConfig(
        path: json['path'] as String,
        enabled: json['enabled'] as bool? ?? true,
      );
}

class PlaylistModel {
  final String id;
  final String name;
  final List<String> trackPaths;
  final DateTime createdAt;

  const PlaylistModel({
    required this.id,
    required this.name,
    required this.trackPaths,
    required this.createdAt,
  });

  PlaylistModel copyWith({
    String? name,
    List<String>? trackPaths,
  }) {
    return PlaylistModel(
      id: id,
      name: name ?? this.name,
      trackPaths: trackPaths ?? this.trackPaths,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'trackPaths': trackPaths,
        'createdAt': createdAt.toIso8601String(),
      };

  factory PlaylistModel.fromJson(Map<String, dynamic> json) => PlaylistModel(
        id: json['id'] as String,
        name: json['name'] as String,
        trackPaths: (json['trackPaths'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList(),
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
            DateTime.now(),
      );
}

class EqPreset {
  final String name;
  final String labelTh;
  final List<double> gains; // 5 bands in dB (-12 to +12)
  final double bass; // -10 to +10
  final double treble; // -10 to +10

  const EqPreset({
    required this.name,
    required this.labelTh,
    required this.gains,
    this.bass = 0,
    this.treble = 0,
  });

  static const List<EqPreset> defaults = [
    EqPreset(
      name: 'Flat',
      labelTh: 'ปกติ (Flat)',
      gains: [0, 0, 0, 0, 0],
      bass: 0,
      treble: 0,
    ),
    EqPreset(
      name: 'Bass Boost',
      labelTh: 'เบสแน่น',
      gains: [6.0, 4.0, 0.0, 1.0, 2.0],
      bass: 6.5,
      treble: 1.0,
    ),
    EqPreset(
      name: 'Treble Boost',
      labelTh: 'แหลมใส',
      gains: [-1.0, 0.0, 1.5, 4.5, 6.5],
      bass: 0.0,
      treble: 6.0,
    ),
    EqPreset(
      name: 'Vocal',
      labelTh: 'เน้นเสียงร้อง',
      gains: [-2.0, 1.0, 5.0, 3.5, 0.5],
      bass: -1.0,
      treble: 2.0,
    ),
    EqPreset(
      name: 'Rock',
      labelTh: 'ร็อก (Rock)',
      gains: [4.5, 2.5, -1.5, 3.0, 5.0],
      bass: 4.0,
      treble: 4.0,
    ),
    EqPreset(
      name: 'Pop',
      labelTh: 'ป๊อป (Pop)',
      gains: [-1.0, 2.5, 4.0, 2.0, -1.0],
      bass: 2.0,
      treble: 2.5,
    ),
    EqPreset(
      name: 'Jazz',
      labelTh: 'แจ๊ส (Jazz)',
      gains: [3.0, 2.0, -1.0, 2.0, 4.0],
      bass: 2.5,
      treble: 3.0,
    ),
    EqPreset(
      name: 'Hi-Res Studio',
      labelTh: 'Hi-Res สตูดิโอ',
      gains: [2.0, 0.5, 0.0, 1.5, 3.0],
      bass: 2.0,
      treble: 2.5,
    ),
  ];
}

