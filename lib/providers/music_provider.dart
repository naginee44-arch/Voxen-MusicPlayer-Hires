import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_session/audio_session.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/track.dart';
import '../services/audio_fx_bridge.dart';
import '../services/library_service.dart';
import '../services/lyrics_service.dart';
import '../services/online_cover_service.dart';
import 'skin_provider.dart';

class ScanProgress {
  final int processed;
  final int total;
  final String currentFile;

  const ScanProgress({
    this.processed = 0,
    this.total = 0,
    this.currentFile = '',
  });

  double? get fraction =>
      total > 0 ? (processed / total).clamp(0.0, 1.0) : null;
}

class MusicProvider extends ChangeNotifier {
  final LibraryService _libraryService = LibraryService();
  final LyricsService _lyricsService = LyricsService();
  final OnlineCoverService _onlineCoverService = OnlineCoverService();
  final AudioFxBridge _audioFxBridge = AudioFxBridge();
  final ImagePicker _imagePicker = ImagePicker();
  SkinProvider? _skinProvider;
  Timer? _skinNotifDebounce;

  void attachSkinProvider(SkinProvider skin) {
    _skinProvider?.removeListener(_onSkinChanged);
    _skinProvider = skin;
    _skinProvider!.addListener(_onSkinChanged);
  }

  void _onSkinChanged() {
    if (currentTrack == null) return;
    _skinNotifDebounce?.cancel();
    _skinNotifDebounce = Timer(const Duration(milliseconds: 180), () {
      _syncNativeMediaNotification();
    });
  }

  late final AudioPlayer _deckA;
  late final AudioPlayer _deckB;
  int _activeDeck = 0; // 0 = _deckA, 1 = _deckB
  AudioPlayer get _player => _activeDeck == 0 ? _deckA : _deckB;
  AudioPlayer get _standbyPlayer => _activeDeck == 0 ? _deckB : _deckA;
  bool _activeDeckHasFullQueue = false;
  int _playRequestId = 0;
  int _queueUpdateDepth = 0;
  String? _preloadedTrackPath;
  int? _preloadedQueueIndex;
  bool _isPreloadingXfade = false;
  bool _isStartingCrossfade = false;
  Timer? _xfadeTimer;
  final Set<int> _initializedSessionIds = <int>{};
  static const int maxCrossfadeSeconds = 20;
  AndroidEqualizer? _eqA;
  AndroidEqualizer? _eqB;
  AndroidLoudnessEnhancer? _loudA;
  AndroidLoudnessEnhancer? _loudB;
  AndroidEqualizer? get _androidEqualizer => _activeDeck == 0 ? _eqA : _eqB;
  AndroidEqualizerParameters? _eqParameters;

  // High-frequency ValueNotifiers (prevents rebuilding HomeScreen on every tick -> smooth 120Hz!)
  final ValueNotifier<Duration> positionNotifier = ValueNotifier(Duration.zero);
  final ValueNotifier<Duration> durationNotifier = ValueNotifier(Duration.zero);
  final ValueNotifier<ScanProgress> scanProgressNotifier =
      ValueNotifier(const ScanProgress());
  final ValueNotifier<Duration?> sleepTimerRemainingNotifier =
      ValueNotifier(null);
  final ValueNotifier<int> stemProgressNotifier = ValueNotifier(0);
  final ValueNotifier<int> hqPitchProgressNotifier = ValueNotifier(0);

  // Playback advanced features: Sleep Timer, Speed/Pitch, Crossfade, Per-Device EQ, Resume
  Timer? _sleepTimer;
  DateTime? _sleepEndTime;
  bool _sleepAfterCurrentTrack = false;
  double _playbackSpeed = 1.0; // 0.50 .. 2.00
  double _playbackPitch = 1.0; // 0.50 .. 2.00 (-12 .. +12 semitones)
  bool _linkPitchTempo = false;
  int _crossfadeSeconds = 0; // 0 .. 20
  Duration? _abPointA;
  Duration? _abPointB;
  DateTime _lastAbJumpAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _compressorEnabled = false;
  double _compressorStrength = 0.5;
  bool _reverbEnabled = false;
  int _reverbPreset = 5; // 1=SmallRoom..5=LargeHall, 6=Plate
  int _muteMode = 0; // 0=Off, 1=Mute Bass, 2=Reduce Vocals, 3=Vocal Focus
  String? _activeStemMode; // 'fast_no_vocals', 'ultra_no_vocals', 'fast_no_music', 'ultra_no_music'
  bool _isProcessingVocalRemoval = false;
  String? _activeInstrumentalSourcePath;
  String? _activeStemOutputPath;
  bool _hqPitchEnabled = true;
  bool _isProcessingHqPitch = false;
  double? _activeHqPitchSemitones;
  String? _activeHqPitchSourcePath;
  String? _hqPitchError;
  Timer? _hqPitchDebounce;
  int _hqPitchRequestId = 0;
  List<Map<String, dynamic>> _savedEffectPresets = [];
  bool _isCrossfading = false;
  DateTime _lastSavedPosAt = DateTime.fromMillisecondsSinceEpoch(0);
  String _activeAudioDevice = 'ลำโพงเครื่อง';
  bool _perDeviceEqEnabled = true;
  bool _musicDndEnabled = false;
  Map<String, Map<String, dynamic>> _deviceEqProfiles = {};

  // Library state
  List<FolderConfig> _folders = [];
  Set<String> _hiddenSubfolders = {};
  List<Track> _allTracks = [];
  List<PlaylistModel> _playlists = [];
  Set<String> _favorites = {};
  Map<String, String> _customCovers = {};
  Map<String, int> _playCounts = {};
  bool _isScanning = false;
  String _searchQuery = '';
  TrackSortMode _sortMode = TrackSortMode.recentlyAdded;
  SongListZoomLevel _zoomLevel = SongListZoomLevel.normalList;
  bool _notificationPermissionDenied = false;

  // Memoized derived library lists (prevents sorting 3,000+ tracks on every UI build!)
  List<Track>? _cachedFilteredTracks;
  List<Track>? _cachedRecentlyAdded;
  List<Track>? _cachedFavorites;
  Map<String, List<Track>>? _cachedArtists;
  Map<String, List<Track>>? _cachedAlbums;

  void _invalidateLibraryCaches() {
    _cachedFilteredTracks = null;
    _cachedRecentlyAdded = null;
    _cachedFavorites = null;
    _cachedArtists = null;
    _cachedAlbums = null;
  }

  // Playback state
  List<Track> _queue = [];
  List<int> _shuffleOrder = [];
  final math.Random _rng = math.Random();
  int _currentIndex = -1;
  bool _isPlaying = false;
  bool _pausedByCall = false;
  bool _shuffleEnabled = false;
  LoopMode _loopMode = LoopMode.off;

  void _rebuildShuffleOrder() {
    _shuffleOrder = List<int>.generate(_queue.length, (i) => i);
    if (_shuffleOrder.length > 1) {
      _shuffleOrder.shuffle(_rng);
    }
  }

  // Lyrics state (dual-source: File vs Online)
  LyricsSourceMode _activeLyricsSource = LyricsSourceMode.file;
  LyricsResult? _fileLyrics;
  LyricsResult? _onlineLyrics;
  bool _isLoadingLyrics = false;
  String? _lyricsTrackPath;

  // EQ & DSP state
  bool _eqEnabled = true;
  String _selectedPreset = 'Flat';
  List<double> _bandGains = [0.0, 0.0, 0.0, 0.0, 0.0];
  List<String> _bandLabels = ['60Hz', '230Hz', '910Hz', '3.6kHz', '14kHz'];
  double _minBandDb = -12.0;
  double _maxBandDb = 12.0;
  double _bassLevel = 0.0;
  double _trebleLevel = 0.0;
  double _virtualizerLevel = 0.0;
  double _loudnessGainDb = 0.0;

  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<int?>? _indexSub;
  StreamSubscription<int?>? _sessionSub;
  StreamSubscription<PlaybackEvent>? _eventSub;
  final Set<String> _compatAttemptedPaths = {};
  final Map<String, String> _compatResolvedCache = {};
  final Set<String> _knownNativePlayablePaths = {};
  bool _isHandlingTrackCompletion = false;
  Timer? _prewarmTimer;

  bool _isPotentiallyCompatFormat(String path) {
    if (_knownNativePlayablePaths.contains(path)) return false;
    return path.toLowerCase().endsWith('.m4a');
  }

  void _schedulePrewarmNextCompatTrack() {
    _prewarmTimer?.cancel();
    _prewarmTimer = null;
    if (!_isAndroid) return;
    final upcoming = nextTrack;
    if (upcoming == null || !_isPotentiallyCompatFormat(upcoming.path)) return;
    final existing = _compatResolvedCache[upcoming.path];
    if (existing != null && File(existing).existsSync()) return;
    final targetPath = upcoming.path;
    _prewarmTimer = Timer(const Duration(milliseconds: 1500), () async {
      try {
        final resolved = await _audioFxBridge.prewarmPlayableAudio(targetPath);
        if (resolved == targetPath) {
          _knownNativePlayablePaths.add(targetPath);
        } else {
          _compatResolvedCache[targetPath] = resolved;
        }
      } catch (_) {}
    });
  }

  bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  // Getters
  List<FolderConfig> get folders => List.unmodifiable(_folders);
  Set<String> get hiddenSubfolders => Set.unmodifiable(_hiddenSubfolders);
  List<Track> get allTracks => List.unmodifiable(_allTracks);

  String _normPath(String raw) {
    final cleaned = p.normalize(raw);
    if (cleaned.length > 1 &&
        (cleaned.endsWith('/') || cleaned.endsWith('\\'))) {
      return cleaned.substring(0, cleaned.length - 1);
    }
    return cleaned;
  }

  bool isSubfolderHidden(String folderPath) {
    if (_hiddenSubfolders.isEmpty) return false;
    final norm = _normPath(folderPath);
    if (_hiddenSubfolders.contains(norm)) return true;
    final sep = Platform.pathSeparator;
    for (final h in _hiddenSubfolders) {
      if (norm.startsWith('$h$sep')) return true;
    }
    return false;
  }

  bool isTrackInHiddenSubfolder(String trackPath) {
    if (_hiddenSubfolders.isEmpty) return false;
    final norm = _normPath(trackPath);
    final sep = Platform.pathSeparator;
    for (final h in _hiddenSubfolders) {
      if (norm.startsWith('$h$sep')) return true;
    }
    return false;
  }

  List<Track> get _visibleAllTracks => _hiddenSubfolders.isEmpty
      ? _allTracks
      : _allTracks.where((t) => !isTrackInHiddenSubfolder(t.path)).toList();

  Future<void> toggleSubfolderVisibility(String folderPath, bool visible) async {
    final norm = _normPath(folderPath);
    if (visible) {
      _hiddenSubfolders.remove(norm);
    } else {
      _hiddenSubfolders.add(norm);
    }
    _invalidateLibraryCaches();
    notifyListeners();
    await _savePlaybackPrefs();
  }

  Future<void> unhideAllSubfolders() async {
    if (_hiddenSubfolders.isEmpty) return;
    _hiddenSubfolders.clear();
    _invalidateLibraryCaches();
    notifyListeners();
    await _savePlaybackPrefs();
  }
  List<PlaylistModel> get playlists => List.unmodifiable(_playlists);
  Set<String> get favorites => Set.unmodifiable(_favorites);
  bool get isScanning => _isScanning;
  String get searchQuery => _searchQuery;
  TrackSortMode get sortMode => _sortMode;
  SongListZoomLevel get zoomLevel => _zoomLevel;
  bool get notificationPermissionDenied => _notificationPermissionDenied;

  List<Track> get recentlyAddedTracks {
    if (_cachedRecentlyAdded != null) return _cachedRecentlyAdded!;
    final sorted = List<Track>.from(_visibleAllTracks);
    sorted.sort((a, b) {
      final da = a.dateAdded ?? DateTime.fromMillisecondsSinceEpoch(0);
      final db = b.dateAdded ?? DateTime.fromMillisecondsSinceEpoch(0);
      return db.compareTo(da);
    });
    return _cachedRecentlyAdded = sorted;
  }

  List<Track> get filteredTracks {
    if (_cachedFilteredTracks != null) return _cachedFilteredTracks!;
    final source = _visibleAllTracks;
    final base = _searchQuery.trim().isEmpty
        ? List<Track>.from(source)
        : source.where((t) {
            final q = _searchQuery.toLowerCase();
            return t.title.toLowerCase().contains(q) ||
                t.artist.toLowerCase().contains(q) ||
                t.album.toLowerCase().contains(q) ||
                t.format.toLowerCase().contains(q);
          }).toList();

    switch (_sortMode) {
      case TrackSortMode.recentlyAdded:
        base.sort((a, b) {
          final da = a.dateAdded ?? DateTime.fromMillisecondsSinceEpoch(0);
          final db = b.dateAdded ?? DateTime.fromMillisecondsSinceEpoch(0);
          return db.compareTo(da);
        });
        break;
      case TrackSortMode.title:
        base.sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        break;
      case TrackSortMode.artist:
        base.sort(
            (a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()));
        break;
      case TrackSortMode.album:
        base.sort(
            (a, b) => a.album.toLowerCase().compareTo(b.album.toLowerCase()));
        break;
    }
    return _cachedFilteredTracks = base;
  }

  List<Track> get favoriteTracks => _cachedFavorites ??=
      _visibleAllTracks.where((t) => _favorites.contains(t.path)).toList();

  int playCountOf(String trackPath) => _playCounts[trackPath] ?? 0;

  /// Most Played tracks sorted by highest play count first.
  List<Track> get mostPlayedTracks {
    final played =
        _visibleAllTracks.where((t) => (_playCounts[t.path] ?? 0) > 0).toList();
    played.sort((a, b) =>
        (_playCounts[b.path] ?? 0).compareTo(_playCounts[a.path] ?? 0));
    return played;
  }

  /// Tracks grouped by Artist name (sorted A-Z).
  Map<String, List<Track>> get tracksByArtist {
    if (_cachedArtists != null) return _cachedArtists!;
    final map = <String, List<Track>>{};
    for (final t in _visibleAllTracks) {
      final key = t.artist.trim().isEmpty ? 'Unknown Artist' : t.artist.trim();
      map.putIfAbsent(key, () => []).add(t);
    }
    final sortedKeys = map.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return _cachedArtists = {for (final k in sortedKeys) k: map[k]!};
  }

  /// Tracks grouped by Album name (sorted A-Z).
  Map<String, List<Track>> get tracksByAlbum {
    if (_cachedAlbums != null) return _cachedAlbums!;
    final map = <String, List<Track>>{};
    for (final t in _visibleAllTracks) {
      final key = t.album.trim().isEmpty ? 'Unknown Album' : t.album.trim();
      map.putIfAbsent(key, () => []).add(t);
    }
    final sortedKeys = map.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return _cachedAlbums = {for (final k in sortedKeys) k: map[k]!};
  }

  List<Track> get queue => List.unmodifiable(_queue);
  int get currentIndex => _currentIndex;
  Track? get currentTrack =>
      (_currentIndex >= 0 && _currentIndex < _queue.length)
          ? _queue[_currentIndex]
          : null;
  bool get isPlaying => _isPlaying;
  bool get shuffleEnabled => _shuffleEnabled;
  LoopMode get loopMode => _loopMode;
  Duration get position => positionNotifier.value;
  Duration get duration => durationNotifier.value;

  LyricsSourceMode get activeLyricsSource => _activeLyricsSource;
  LyricsResult? get fileLyrics => _fileLyrics;
  LyricsResult? get onlineLyrics => _onlineLyrics;
  LyricsResult? get currentLyrics =>
      _activeLyricsSource == LyricsSourceMode.file
          ? _fileLyrics
          : _onlineLyrics;
  bool get hasFileLyrics => _fileLyrics != null && !_fileLyrics!.isEmpty;
  bool get hasOnlineLyrics => _onlineLyrics != null && !_onlineLyrics!.isEmpty;
  bool get isLoadingLyrics => _isLoadingLyrics;

  bool get eqEnabled => _eqEnabled;
  String get selectedPreset => _selectedPreset;
  List<double> get bandGains => List.unmodifiable(_bandGains);
  List<String> get bandLabels => List.unmodifiable(_bandLabels);
  double get minBandDb => _minBandDb;
  double get maxBandDb => _maxBandDb;
  double get bassLevel => _bassLevel;
  double get trebleLevel => _trebleLevel;
  double get virtualizerLevel => _virtualizerLevel;
  double get loudnessGainDb => _loudnessGainDb;
  bool get isNativeDspSupported => _isAndroid;

  bool get sleepAfterCurrentTrack => _sleepAfterCurrentTrack;
  bool get hasSleepTimer =>
      _sleepAfterCurrentTrack || sleepTimerRemainingNotifier.value != null;
  double get playbackSpeed => _playbackSpeed;
  double get playbackPitch => _playbackPitch;
  bool get linkPitchTempo => _linkPitchTempo;
  double get pitchSemitones =>
      (12.0 * (math.log(_playbackPitch.clamp(0.5, 2.0)) / math.ln2))
          .clamp(-12.0, 12.0);
  double get tempoPercent => (_playbackSpeed * 100.0).clamp(50.0, 200.0);
  int get crossfadeSeconds => _crossfadeSeconds;
  Duration? get abPointA => _abPointA;
  Duration? get abPointB => _abPointB;
  bool get isAbRepeatActive => _abPointA != null && _abPointB != null;
  bool get compressorEnabled => _compressorEnabled;
  double get compressorStrength => _compressorStrength;
  bool get reverbEnabled => _reverbEnabled;
  int get reverbPreset => _reverbPreset;
  int get muteMode => _muteMode;
  String? get activeStemMode => _activeStemMode;
  bool get proVocalRemoverEnabled => _activeStemMode != null;
  bool get isProcessingVocalRemoval => _isProcessingVocalRemoval;
  bool get isAnyVocalRemoverActive => _activeStemMode != null || _muteMode == 2 || _muteMode == 3;
  bool get hqPitchEnabled => _hqPitchEnabled;
  bool get isProcessingHqPitch => _isProcessingHqPitch;
  double? get activeHqPitchSemitones => _activeHqPitchSemitones;
  String? get hqPitchError => _hqPitchError;
  bool get isHqPitchActiveForCurrentTrack =>
      _activeHqPitchSemitones != null &&
      _activeHqPitchSourcePath != null &&
      _activeHqPitchSourcePath == currentTrack?.path;
  bool get _needsHqPitch =>
      _isAndroid &&
      _hqPitchEnabled &&
      !_linkPitchTempo &&
      pitchSemitones.abs() >= 0.45;
  double get _effectivePlayerPitch =>
      isHqPitchActiveForCurrentTrack ? 1.0 : _playbackPitch;
  List<Map<String, dynamic>> get savedEffectPresets =>
      List.unmodifiable(_savedEffectPresets);
  String get activeAudioDevice => _activeAudioDevice;
  bool get perDeviceEqEnabled => _perDeviceEqEnabled;
  bool get musicDndEnabled => _musicDndEnabled;
  Map<String, Map<String, dynamic>> get deviceEqProfiles =>
      Map.unmodifiable(_deviceEqProfiles);

  Future<void> init() async {
    if (_isAndroid) {
      _eqA = AndroidEqualizer();
      _loudA = AndroidLoudnessEnhancer();
      _eqB = AndroidEqualizer();
      _loudB = AndroidLoudnessEnhancer();
      // handleInterruptions: false -> Games, YouTube, and other media apps
      // NEVER pause Voxen! Only phone/VoIP calls pause playback via native AudioManager mode watcher.
      _deckA = AudioPlayer(
        handleInterruptions: false,
        audioPipeline: AudioPipeline(
          androidAudioEffects: [_eqA!, _loudA!],
        ),
      );
      _deckB = AudioPlayer(
        handleInterruptions: false,
        audioPipeline: AudioPipeline(
          androidAudioEffects: [_eqB!, _loudB!],
        ),
      );
    } else {
      _deckA = AudioPlayer(handleInterruptions: false);
      _deckB = AudioPlayer(handleInterruptions: false);
    }

    try {
      final session = await AudioSession.instance;
      await session.configure(
        const AudioSessionConfiguration(
          avAudioSessionCategory: AVAudioSessionCategory.playback,
          avAudioSessionCategoryOptions:
              AVAudioSessionCategoryOptions.mixWithOthers,
          androidAudioAttributes: AndroidAudioAttributes(
            contentType: AndroidAudioContentType.music,
            usage: AndroidAudioUsage.media,
          ),
          androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
          androidWillPauseWhenDucked: false,
        ),
      );
    } catch (_) {}

    _bindActivePlayerStreams();

    // Listen to native Lock Screen, Status Bar, Headset Buttons, Call Mode & Audio Device events
    _audioFxBridge.setMediaActionHandler(
      (action, seekMs) {
        switch (action) {
          case 'play':
            _pausedByCall = false;
            _player.play();
            break;
          case 'pause':
            _pausedByCall = false;
            _player.pause();
            break;
          case 'toggle_play_pause':
            _pausedByCall = false;
            togglePlayPause();
            break;
          case 'call_pause':
            if (_isPlaying) {
              _pausedByCall = true;
              _player.pause();
            }
            break;
          case 'call_resume':
            if (_pausedByCall) {
              _pausedByCall = false;
              _player.play();
            }
            break;
          case 'next':
            next();
            break;
          case 'previous':
            previous();
            break;
          case 'shuffle':
            toggleShuffle();
            break;
          case 'seek':
            if (seekMs != null) {
              seek(Duration(milliseconds: seekMs));
            }
            break;
          case 'close':
            _pausedByCall = false;
            _player.pause();
            break;
        }
      },
      onAudioDeviceChanged: (deviceName) {
        _handleAudioDeviceChanged(deviceName);
      },
      onStemProgress: (pct) {
        stemProgressNotifier.value = pct.clamp(0, 100);
      },
      onPitchProgress: (pct) {
        hqPitchProgressNotifier.value = pct.clamp(0, 100);
      },
    );

    _folders = await _libraryService.loadFolders();
    _playlists = await _libraryService.loadPlaylists();
    _favorites = await _libraryService.loadFavorites();
    _customCovers = await _libraryService.loadCustomCovers();
    _playCounts = await _libraryService.loadPlayCounts();
    _zoomLevel = await _libraryService.loadZoomLevel();
    await _loadSavedEqSettings();
    await _loadSavedPlaybackPrefs();

    // Load previously scanned library cache log instantly (no rescan needed on startup!)
    _allTracks = await _libraryService.loadCachedLibrary(_customCovers);
    _invalidateLibraryCaches();

    // Detect active audio device & load per-device EQ profile if enabled
    if (_isAndroid) {
      _activeAudioDevice = await _audioFxBridge.getActiveAudioDeviceName();
      await _loadDeviceEqProfiles();
    }

    // Restore last played track & position into MiniPlayer silently
    await _restoreLastPlaybackState();

    if (_folders.isEmpty && _isAndroid) {
      const defaultMusic = '/storage/emulated/0/Music';
      if (await Directory(defaultMusic).exists()) {
        _folders = [const FolderConfig(path: defaultMusic, enabled: true)];
        await _libraryService.saveFolders(_folders);
      }
    }

    notifyListeners();
  }

  /// Called right after runApp() so startup is instant with zero white screen.
  /// Only scans automatically if there is no cached library log yet.
  Future<void> postLaunchInit() async {
    if (_isAndroid) {
      await checkAndRequestNotificationPermission();
    }
    if (_allTracks.isEmpty && _folders.isNotEmpty) {
      await rescanLibrary();
    }
  }

  Future<bool> checkAndRequestNotificationPermission({
    bool openSettingsIfDenied = false,
  }) async {
    if (!_isAndroid) return true;
    try {
      var status = await Permission.notification.status;
      if (!status.isGranted) {
        status = await Permission.notification.request();
      }
      _notificationPermissionDenied = !status.isGranted;
      notifyListeners();
      if (!status.isGranted && openSettingsIfDenied) {
        await openAppSettings();
      }
      return status.isGranted;
    } catch (_) {
      return true;
    }
  }

  Future<void> moveToBackground() => _audioFxBridge.moveToBackground();

  Future<void> _initAndroidEqualizerParams() async {
    if (_androidEqualizer == null) return;
    try {
      _eqParameters = await _androidEqualizer!.parameters;
      if (_eqParameters != null && _eqParameters!.bands.isNotEmpty) {
        _minBandDb = _eqParameters!.minDecibels;
        _maxBandDb = _eqParameters!.maxDecibels;
        _bandLabels = _eqParameters!.bands.map((b) {
          final hz = b.centerFrequency.round();
          if (hz >= 1000) {
            final khz = hz / 1000.0;
            return '${khz == khz.roundToDouble() ? khz.toInt() : khz.toStringAsFixed(1)}kHz';
          }
          return '${hz}Hz';
        }).toList();
        if (_bandGains.length != _eqParameters!.bands.length) {
          _bandGains = List<double>.filled(_eqParameters!.bands.length, 0.0);
        }
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> _loadSavedEqSettings() async {
    final saved = await _libraryService.loadEqSettings();
    if (saved == null) return;
    _eqEnabled = saved['enabled'] as bool? ?? true;
    _selectedPreset = saved['preset'] as String? ?? 'Flat';
    final gains = (saved['gains'] as List<dynamic>?)
        ?.map((e) => (e as num).toDouble())
        .toList();
    if (gains != null && gains.length == _bandGains.length) {
      _bandGains = gains;
    }
    _bassLevel = (saved['bass'] as num?)?.toDouble() ?? 0.0;
    _trebleLevel = (saved['treble'] as num?)?.toDouble() ?? 0.0;
    _virtualizerLevel = (saved['virtualizer'] as num?)?.toDouble() ?? 0.0;
    _loudnessGainDb = (saved['loudness'] as num?)?.toDouble() ?? 0.0;
  }

  Future<void> _saveEqSettings() async {
    await _libraryService.saveEqSettings({
      'enabled': _eqEnabled,
      'preset': _selectedPreset,
      'gains': _bandGains,
      'bass': _bassLevel,
      'treble': _trebleLevel,
      'virtualizer': _virtualizerLevel,
      'loudness': _loudnessGainDb,
    });
    await _saveCurrentDeviceEqProfile();
  }

  Future<void> _applyDeckEqAndLoudness(
    AndroidEqualizer? eq,
    AndroidLoudnessEnhancer? loud,
    AudioPlayer deck,
  ) async {
    if (!_isAndroid) return;
    // CRITICAL: Never await eq.parameters on an uninitialized standby deck
    // (no audioSessionId yet) — in just_audio that Future hangs forever!
    final sid = deck.androidAudioSessionId;
    if (sid == null || sid <= 0) return;
    try {
      final needEq = _eqEnabled || _muteMode != 0;
      await eq?.setEnabled(needEq);
      if (eq != null && needEq) {
        final params = await eq.parameters
            .timeout(const Duration(milliseconds: 400));
        final bands = params.bands;
        for (int i = 0; i < bands.length; i++) {
          double gain =
              (_eqEnabled && i < _bandGains.length) ? _bandGains[i] : 0.0;
          if (_eqEnabled) {
            if (i == 0) {
              gain += _bassLevel * 0.6;
            } else if (i == 1) {
              gain += _bassLevel * 0.25;
            } else if (i == bands.length - 1) {
              gain += _trebleLevel * 0.65;
            } else if (i == bands.length - 2) {
              gain += _trebleLevel * 0.3;
            }
          }
          // Apply Mute Bass / Remove Vocals / Vocal Focus directly on hardware EQ
          // so it works reliably on 100% of Android devices even without DynamicsProcessing!
          if (_muteMode == 1) {
            // Mute Bass
            if (i == 0) gain = params.minDecibels;
            if (i == 1) gain = params.minDecibels * 0.75;
          } else if (_muteMode == 2) {
            // Remove Vocals (cut mid/vocal frequency range aggressively)
            if (i == 2 || i == 3) gain = params.minDecibels;
            if (i == 1) gain -= 4.0;
          } else if (_muteMode == 3) {
            // Vocal Focus (cut bass & ultra-high, boost vocal mids)
            if (i == 0 || i == bands.length - 1) gain = params.minDecibels * 0.7;
            if (i == 2 || i == 3) gain += 5.0;
          }
          final clamped = gain.clamp(params.minDecibels, params.maxDecibels);
          await bands[i].setGain(clamped);
        }
      }
      await loud?.setEnabled(_eqEnabled && _loudnessGainDb > 0.1);
      if (_eqEnabled && _loudnessGainDb > 0.1) {
        await loud?.setTargetGain(_loudnessGainDb / 10.0);
      }
    } catch (_) {}
  }

  Future<void> _applyAllDspSettings() async {
    if (!_isAndroid) return;
    try {
      final activeSid = _player.androidAudioSessionId;
      if (activeSid != null && activeSid > 0) {
        await _audioFxBridge.initEffects(activeSid);
      }
      await _applyDeckEqAndLoudness(_eqA, _loudA, _deckA);
      await _applyDeckEqAndLoudness(_eqB, _loudB, _deckB);

      final bassStrength = _bassLevel > 0 ? (_bassLevel * 100).round() : 0;
      await _audioFxBridge.setBassBoost(
        strength: bassStrength,
        enabled: _eqEnabled && bassStrength > 0 && _muteMode != 1,
      );

      final virtStrength = _muteMode == 2
          ? 850
          : (_virtualizerLevel * 10).round();
      await _audioFxBridge.setVirtualizer(
        strength: virtStrength,
        enabled: (_eqEnabled && virtStrength > 0) || _muteMode == 2,
      );

      await _audioFxBridge.setReverb(
        enabled: _reverbEnabled,
        preset: _reverbPreset,
      );
      await _audioFxBridge.setCompressor(
        enabled: _compressorEnabled,
        strength: _compressorStrength,
      );
      await _audioFxBridge.setMuteMode(_muteMode);
    } catch (_) {}
  }

  // ==================== Lyrics Engine (File + Online + Replace) ====================

  Future<void> _loadLyricsForCurrentTrack({bool forceOnline = false}) async {
    final track = currentTrack;
    if (track == null) {
      _fileLyrics = null;
      _onlineLyrics = null;
      _lyricsTrackPath = null;
      _isLoadingLyrics = false;
      notifyListeners();
      return;
    }

    if (!forceOnline && _lyricsTrackPath == track.path) {
      return;
    }

    _lyricsTrackPath = track.path;
    _isLoadingLyrics = true;
    if (!forceOnline) {
      _fileLyrics = null;
      _onlineLyrics = null;
    }
    notifyListeners();

    // 1. Always check local file lyrics first (prefer embedded/saved over internet)
    if (!forceOnline) {
      final local = await _lyricsService.getFileLyrics(track);
      if (currentTrack?.path != track.path) return;
      _fileLyrics = local;

      if (local != null && !local.isEmpty) {
        _activeLyricsSource = LyricsSourceMode.file;
        _isLoadingLyrics = false;
        notifyListeners();
        return;
      }
    }

    // 2. If no file lyrics (or user forced online fetch), auto-fetch from internet
    _activeLyricsSource = LyricsSourceMode.online;
    notifyListeners();

    final online = await _lyricsService.getOnlineLyrics(
      track,
      forceRefresh: forceOnline,
    );

    if (currentTrack?.path == track.path) {
      _onlineLyrics = online;
      _isLoadingLyrics = false;
      notifyListeners();
    }
  }

  /// Switch between viewing File lyrics and Online lyrics.
  Future<void> setLyricsSource(LyricsSourceMode mode) async {
    final track = currentTrack;
    if (track == null) return;

    _activeLyricsSource = mode;
    notifyListeners();

    if (mode == LyricsSourceMode.online && _onlineLyrics == null) {
      _isLoadingLyrics = true;
      notifyListeners();
      final online = await _lyricsService.getOnlineLyrics(track);
      if (currentTrack?.path == track.path) {
        _onlineLyrics = online;
        _isLoadingLyrics = false;
        notifyListeners();
      }
    } else if (mode == LyricsSourceMode.file && _fileLyrics == null) {
      final local = await _lyricsService.getFileLyrics(track);
      if (currentTrack?.path == track.path) {
        _fileLyrics = local;
        notifyListeners();
      }
    }
  }

  /// Requests "All files access" (MANAGE_EXTERNAL_STORAGE) on Android 11+
  /// so Voxen can write Tags, Cover Art, and Lyrics directly into audio files!
  Future<bool> ensureFileWritePermission() async {
    if (!_isAndroid) return true;
    try {
      final status = await Permission.manageExternalStorage.status;
      if (status.isGranted) return true;
      final requested = await Permission.manageExternalStorage.request();
      return requested.isGranted;
    } catch (_) {
      return await requestStoragePermissions();
    }
  }

  /// Replaces the track's file lyrics with the currently fetched online lyrics
  /// and writes them directly into the audio file's metadata tag.
  Future<({bool ok, bool writtenToFile})> replaceFileLyricsWithOnline() async {
    final track = currentTrack;
    final online = _onlineLyrics;
    if (track == null || online == null || online.isEmpty) {
      return (ok: false, writtenToFile: false);
    }

    await ensureFileWritePermission();
    await _lyricsService.saveReplacedLyrics(track.path, online.rawText);
    final written = await _libraryService.embedLyricsIntoAudioFile(
        track.path, online.rawText);

    _updateTrackInLists(
      track.path,
      (t) => t.copyWith(embeddedLyrics: online.rawText),
    );
    await _libraryService.saveCachedLibrary(_allTracks);

    _fileLyrics = LyricsService.parseLyricsText(
      online.rawText,
      sourceLabel: written
          ? 'ฝังเนื้อเพลงลงไฟล์เพลงแล้ว'
          : 'แทนที่ด้วยเนื้อเพลงจากเน็ตแล้ว',
      sourceMode: LyricsSourceMode.file,
    );
    _activeLyricsSource = LyricsSourceMode.file;
    notifyListeners();
    return (ok: true, writtenToFile: written);
  }

  /// Imports a .lrc or .txt lyrics file and embeds it directly into the audio file.
  Future<({bool ok, bool writtenToFile, String? lyricsText})>
      importLyricsFileForTrack(Track track) async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['lrc', 'txt'],
      dialogTitle: 'เลือกไฟล์เนื้อเพลง (.lrc หรือ .txt)',
    );
    final filePath = picked?.path;
    if (filePath == null || filePath.isEmpty) {
      return (ok: false, writtenToFile: false, lyricsText: null);
    }

    final rawText = (await File(filePath).readAsString()).trim();
    if (rawText.isEmpty) {
      return (ok: false, writtenToFile: false, lyricsText: null);
    }

    await ensureFileWritePermission();
    await _lyricsService.saveReplacedLyrics(track.path, rawText);
    final written =
        await _libraryService.embedLyricsIntoAudioFile(track.path, rawText);

    _updateTrackInLists(
      track.path,
      (t) => t.copyWith(embeddedLyrics: rawText),
    );
    await _libraryService.saveCachedLibrary(_allTracks);

    if (currentTrack?.path == track.path) {
      _fileLyrics = LyricsService.parseLyricsText(
        rawText,
        sourceLabel: written
            ? 'นำเข้าและฝังลงไฟล์เพลงแล้ว'
            : 'นำเข้าเนื้อเพลงเรียบร้อยแล้ว',
        sourceMode: LyricsSourceMode.file,
      );
      _activeLyricsSource = LyricsSourceMode.file;
    }
    notifyListeners();
    return (ok: true, writtenToFile: written, lyricsText: rawText);
  }

  /// Edits metadata tags (and optional cover/lyrics) and writes directly into the audio file!
  Future<({bool ok, bool writtenToFile})> updateTrackMetadata({
    required Track track,
    required String title,
    required String artist,
    required String album,
    int? year,
    int? trackNumber,
    String? genre,
    String? lyrics,
    String? officialCoverUrl,
  }) async {
    await ensureFileWritePermission();

    Uint8List? coverBytes;
    String? savedCoverPath;
    if (officialCoverUrl != null && officialCoverUrl.isNotEmpty) {
      coverBytes = await _onlineCoverService.downloadImageBytes(officialCoverUrl);
      if (coverBytes != null && coverBytes.isNotEmpty) {
        final res = await _libraryService.saveCustomCoverBytesForTrack(
          trackPath: track.path,
          bytes: coverBytes,
          extension: '.jpg',
          embedIntoAudioFile: false, // embedded below together with all tags
        );
        savedCoverPath = res.path;
        _customCovers[track.path] = savedCoverPath;
        await _libraryService.saveCustomCovers(_customCovers);
      }
    }

    final cleanTitle = title.trim().isEmpty ? track.title : title.trim();
    final cleanArtist = artist.trim().isEmpty ? 'Unknown Artist' : artist.trim();
    final cleanAlbum = album.trim().isEmpty ? track.album : album.trim();

    final written = await _libraryService.writeTrackTagsToFile(
      trackPath: track.path,
      title: cleanTitle,
      artist: cleanArtist,
      album: cleanAlbum,
      year: year,
      trackNumber: trackNumber,
      genre: genre,
      lyrics: lyrics,
      coverBytes: coverBytes,
    );

    if (lyrics != null && lyrics.trim().isNotEmpty) {
      await _lyricsService.saveReplacedLyrics(track.path, lyrics.trim());
    }

    _updateTrackInLists(
      track.path,
      (t) => t.copyWith(
        title: cleanTitle,
        artist: cleanArtist,
        album: cleanAlbum,
        year: year ?? t.year,
        trackNumber: trackNumber ?? t.trackNumber,
        genre: genre ?? t.genre,
        embeddedLyrics: lyrics ?? t.embeddedLyrics,
        customCoverPath: savedCoverPath ?? t.customCoverPath,
      ),
    );
    await _libraryService.saveCachedLibrary(_allTracks);

    if (currentTrack?.path == track.path) {
      if (lyrics != null && lyrics.trim().isNotEmpty) {
        _fileLyrics = LyricsService.parseLyricsText(
          lyrics.trim(),
          sourceLabel:
              written ? 'ฝังเนื้อเพลงลงไฟล์เพลงแล้ว' : 'บันทึกเนื้อเพลงแล้ว',
          sourceMode: LyricsSourceMode.file,
        );
        _activeLyricsSource = LyricsSourceMode.file;
      }
      await _syncNativeMediaNotification();
    }

    notifyListeners();
    return (ok: true, writtenToFile: written);
  }

  Future<void> refreshLyrics() async {
    await _loadLyricsForCurrentTrack(forceOnline: true);
  }

  /// Searches all 5 online lyrics sources in parallel for user selection.
  Future<List<OnlineLyricsCandidate>> searchOnlineLyricsCandidates({
    required String title,
    required String artist,
    String album = '',
    Duration? duration,
  }) {
    return _lyricsService.searchAllSources(
      title: title,
      artist: artist,
      album: album,
      duration: duration,
    );
  }

  /// Applies a chosen online lyrics candidate to the current track's lyrics view.
  Future<void> selectOnlineLyricsCandidate(
      OnlineLyricsCandidate candidate) async {
    final track = currentTrack;
    if (track == null) return;
    await _lyricsService.saveCachedOnlineLyrics(
      track.path,
      candidate.rawText,
      candidate.sourceName,
    );
    _onlineLyrics = LyricsService.parseLyricsText(
      candidate.rawText,
      sourceLabel: 'ดึงจากอินเทอร์เน็ต (${candidate.sourceName})',
      sourceMode: LyricsSourceMode.online,
    );
    _activeLyricsSource = LyricsSourceMode.online;
    _isLoadingLyrics = false;
    notifyListeners();
  }

  // ==================== Permissions & Folder Management ====================

  Future<bool> requestStoragePermissions() async {
    if (!_isAndroid) return true;
    final audioStatus = await Permission.audio.request();
    if (audioStatus.isGranted) return true;
    final storageStatus = await Permission.storage.request();
    return storageStatus.isGranted;
  }

  Future<bool> addFolderViaPicker() async {
    await requestStoragePermissions();
    // ignore: deprecated_member_use
    final selectedDir = await FilePicker.getDirectoryPath(
      dialogTitle: 'เลือกโฟลเดอร์เพลง',
    );
    if (selectedDir == null || selectedDir.isEmpty) return false;

    final exists = _folders.any((f) => f.path == selectedDir);
    if (!exists) {
      _folders = [..._folders, FolderConfig(path: selectedDir, enabled: true)];
      await _libraryService.saveFolders(_folders);
      notifyListeners();
      await rescanLibrary();
      return true;
    }
    return false;
  }

  Future<void> toggleFolder(String folderPath, bool enabled) async {
    _folders = _folders
        .map((f) => f.path == folderPath ? f.copyWith(enabled: enabled) : f)
        .toList();
    await _libraryService.saveFolders(_folders);
    notifyListeners();
    await rescanLibrary();
  }

  Future<void> removeFolder(String folderPath) async {
    _folders = _folders.where((f) => f.path != folderPath).toList();
    await _libraryService.saveFolders(_folders);
    notifyListeners();
    await rescanLibrary();
  }

  Future<void> rescanLibrary() async {
    _isScanning = true;
    scanProgressNotifier.value =
        const ScanProgress(currentFile: 'กำลังค้นหาไฟล์เพลง...');
    notifyListeners();

    await requestStoragePermissions();
    _allTracks = await _libraryService.scanFolders(
      _folders,
      _customCovers,
      existingCache: _allTracks,
      onProgress: (processed, total, fileName) {
        scanProgressNotifier.value = ScanProgress(
          processed: processed,
          total: total,
          currentFile: fileName,
        );
      },
    );
    _invalidateLibraryCaches();

    _isScanning = false;
    notifyListeners();
  }

  /// Fast targeted rescan of a single folder/subfolder without rescanning the entire library.
  Future<({int added, int removed, int total})> rescanSubfolder(
      String folderPath) async {
    final normTarget = _normPath(folderPath);
    final sep = Platform.pathSeparator;
    bool isInTarget(Track t) {
      final np = _normPath(t.path);
      return np.startsWith('$normTarget$sep') || _normPath(t.folderPath) == normTarget;
    }

    await requestStoragePermissions();

    final existingInTarget = _allTracks.where(isInTarget).toList();
    final oldPaths = existingInTarget.map((t) => t.path).toSet();

    final scanned = await _libraryService.scanFolders(
      [FolderConfig(path: folderPath, enabled: true)],
      _customCovers,
      existingCache: existingInTarget,
    );

    final newPaths = scanned.map((t) => t.path).toSet();

    final addedCount = newPaths.difference(oldPaths).length;
    final removedCount = oldPaths.difference(newPaths).length;

    final keptOutside = _allTracks.where((t) => !isInTarget(t)).toList();
    final mergedByPath = <String, Track>{
      for (final t in keptOutside) t.path: t,
      for (final t in scanned) t.path: t,
    };

    _allTracks = mergedByPath.values.toList();
    _invalidateLibraryCaches();
    await _libraryService.saveCachedLibrary(_allTracks);
    notifyListeners();

    return (
      added: addedCount,
      removed: removedCount,
      total: scanned.length,
    );
  }

  Future<void> setZoomLevel(SongListZoomLevel level) async {
    if (_zoomLevel == level) return;
    _zoomLevel = level;
    // Notify synchronously BEFORE async SharedPreferences write -> ZERO 1-frame flash!
    notifyListeners();
    await _libraryService.saveZoomLevel(level);
  }

  Future<void> zoomIn() async {
    final nextIdx = (_zoomLevel.index + 1).clamp(0, SongListZoomLevel.values.length - 1);
    await setZoomLevel(SongListZoomLevel.values[nextIdx]);
  }

  Future<void> zoomOut() async {
    final prevIdx = (_zoomLevel.index - 1).clamp(0, SongListZoomLevel.values.length - 1);
    await setZoomLevel(SongListZoomLevel.values[prevIdx]);
  }

  List<Track> tracksInFolder(String folderPath, {bool includeHidden = false}) {
    final source = includeHidden ? _allTracks : _visibleAllTracks;
    return source
        .where((t) =>
            t.folderPath == folderPath ||
            t.path.startsWith('$folderPath${Platform.pathSeparator}'))
        .toList();
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    _cachedFilteredTracks = null;
    notifyListeners();
  }

  void setSortMode(TrackSortMode mode) {
    _sortMode = mode;
    _cachedFilteredTracks = null;
    notifyListeners();
    _savePlaybackPrefs();
  }

  Future<void> _loadSavedPlaybackPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final sortIdx = prefs.getInt('voxen_sort_mode_v1');
      if (sortIdx != null &&
          sortIdx >= 0 &&
          sortIdx < TrackSortMode.values.length) {
        _sortMode = TrackSortMode.values[sortIdx];
      }
      _shuffleEnabled = prefs.getBool('voxen_shuffle_v1') ?? false;
      final loopIdx = prefs.getInt('voxen_loop_mode_v1');
      if (loopIdx != null &&
          loopIdx >= 0 &&
          loopIdx < LoopMode.values.length) {
        _loopMode = LoopMode.values[loopIdx];
      }
      _playbackSpeed = (prefs.getDouble('voxen_speed_v1') ?? 1.0).clamp(0.5, 2.0);
      _playbackPitch = (prefs.getDouble('voxen_pitch_v1') ?? 1.0).clamp(0.5, 2.0);
      _linkPitchTempo = prefs.getBool('voxen_link_pitch_tempo_v1') ?? false;
      _hqPitchEnabled = prefs.getBool('voxen_hq_pitch_v1') ?? true;
      _crossfadeSeconds =
          (prefs.getInt('voxen_crossfade_v1') ?? 0).clamp(0, maxCrossfadeSeconds);
      _perDeviceEqEnabled = prefs.getBool('voxen_per_device_eq_v1') ?? true;
      _musicDndEnabled = prefs.getBool('voxen_music_dnd_v1') ?? false;
      if (_musicDndEnabled && _isAndroid) {
        final res = await _audioFxBridge.setMusicDndMode(
          true,
          openSettings: false,
        );
        if (res != 'OK') {
          _musicDndEnabled = false;
        }
      }
      _compressorEnabled = prefs.getBool('voxen_comp_en_v1') ?? false;
      _compressorStrength =
          (prefs.getDouble('voxen_comp_str_v1') ?? 0.5).clamp(0.0, 1.0);
      _reverbEnabled = prefs.getBool('voxen_reverb_en_v1') ?? false;
      _reverbPreset = (prefs.getInt('voxen_reverb_preset_v1') ?? 5).clamp(1, 6);
      _muteMode = (prefs.getInt('voxen_mute_mode_v1') ?? 0).clamp(0, 3);
      final presetsRaw = prefs.getString('voxen_fx_presets_v1');
      if (presetsRaw != null && presetsRaw.isNotEmpty) {
        final decoded = jsonDecode(presetsRaw);
        if (decoded is List) {
          _savedEffectPresets = decoded
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList();
        }
      }
      final hiddenList = prefs.getStringList('voxen_hidden_subfolders_v1');
      if (hiddenList != null) {
        _hiddenSubfolders = hiddenList.map(_normPath).toSet();
      }
      await _player.setShuffleModeEnabled(_shuffleEnabled);
      await _player.setLoopMode(_loopMode);
      await _player.setSpeed(_playbackSpeed);
      if (_isAndroid) {
        await _player.setPitch(_playbackPitch);
      }
    } catch (_) {}
  }

  Future<void> _savePlaybackPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('voxen_sort_mode_v1', _sortMode.index);
      await prefs.setBool('voxen_shuffle_v1', _shuffleEnabled);
      await prefs.setInt('voxen_loop_mode_v1', _loopMode.index);
      await prefs.setDouble('voxen_speed_v1', _playbackSpeed);
      await prefs.setDouble('voxen_pitch_v1', _playbackPitch);
      await prefs.setBool('voxen_link_pitch_tempo_v1', _linkPitchTempo);
      await prefs.setBool('voxen_hq_pitch_v1', _hqPitchEnabled);
      await prefs.setInt('voxen_crossfade_v1', _crossfadeSeconds);
      await prefs.setBool('voxen_per_device_eq_v1', _perDeviceEqEnabled);
      await prefs.setBool('voxen_music_dnd_v1', _musicDndEnabled);
      await prefs.setBool('voxen_comp_en_v1', _compressorEnabled);
      await prefs.setDouble('voxen_comp_str_v1', _compressorStrength);
      await prefs.setBool('voxen_reverb_en_v1', _reverbEnabled);
      await prefs.setInt('voxen_reverb_preset_v1', _reverbPreset);
      await prefs.setInt('voxen_mute_mode_v1', _muteMode);
      await prefs.setString(
          'voxen_fx_presets_v1', jsonEncode(_savedEffectPresets));
      await prefs.setStringList(
          'voxen_hidden_subfolders_v1', _hiddenSubfolders.toList());
    } catch (_) {}
  }

  // ==================== Sleep Timer, Speed/Pitch, Crossfade, Resume ====================

  void setSleepTimer(Duration duration) {
    _sleepTimer?.cancel();
    _sleepAfterCurrentTrack = false;
    _sleepEndTime = DateTime.now().add(duration);
    sleepTimerRemainingNotifier.value = duration;
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      final end = _sleepEndTime;
      if (end == null) {
        timer.cancel();
        return;
      }
      final left = end.difference(DateTime.now());
      if (left <= Duration.zero) {
        timer.cancel();
        _sleepEndTime = null;
        sleepTimerRemainingNotifier.value = null;
        await _player.pause();
        await _player.setVolume(1.0);
        notifyListeners();
      } else {
        sleepTimerRemainingNotifier.value = left;
        // Smooth 5-second volume fade-out before sleeping
        if (left.inSeconds <= 5 && _isPlaying) {
          await _player.setVolume((left.inSeconds / 5.0).clamp(0.1, 1.0));
        }
      }
    });
    notifyListeners();
  }

  void setSleepAfterCurrentTrack() {
    _sleepTimer?.cancel();
    _sleepEndTime = null;
    sleepTimerRemainingNotifier.value = null;
    _sleepAfterCurrentTrack = true;
    notifyListeners();
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepEndTime = null;
    _sleepAfterCurrentTrack = false;
    sleepTimerRemainingNotifier.value = null;
    _player.setVolume(1.0);
    notifyListeners();
  }

  Future<void> setPlaybackSpeed(double speed) async {
    _playbackSpeed = speed.clamp(0.5, 2.0);
    if (_linkPitchTempo) {
      _playbackPitch = _playbackSpeed;
      _cancelHqPitchRender();
      await _restoreFromHqPitchIfNeeded();
    }
    notifyListeners();
    try {
      await _player.setSpeed(_playbackSpeed);
    } catch (_) {}
    if (_linkPitchTempo && _isAndroid) {
      try {
        await _player.setPitch(_effectivePlayerPitch);
      } catch (_) {}
    }
    await _savePlaybackPrefs();
  }

  Future<void> setPlaybackPitch(double pitch) async {
    _playbackPitch = pitch.clamp(0.5, 2.0);
    if (_linkPitchTempo) {
      _playbackSpeed = _playbackPitch;
      _cancelHqPitchRender();
      await _restoreFromHqPitchIfNeeded();
    }
    notifyListeners();
    if (_linkPitchTempo) {
      if (_isAndroid) {
        try {
          await _player.setPitch(_playbackPitch);
        } catch (_) {}
      }
      try {
        await _player.setSpeed(_playbackSpeed);
      } catch (_) {}
    } else if (_needsHqPitch) {
      // Live preview while dragging slider, then auto-render crystal-clear
      // Phase-Locked Vocoder HQ Pitch 450ms after settling!
      if (_isAndroid) {
        try {
          if (isHqPitchActiveForCurrentTrack && _activeHqPitchSemitones != null) {
            final deltaSt = pitchSemitones - _activeHqPitchSemitones!;
            final relPitch =
                math.pow(2.0, deltaSt / 12.0).toDouble().clamp(0.5, 2.0);
            await _player.setPitch(relPitch);
          } else {
            await _player.setPitch(_playbackPitch);
          }
        } catch (_) {}
      }
      _scheduleHqPitchRender();
    } else {
      _cancelHqPitchRender();
      await _restoreFromHqPitchIfNeeded();
      if (_isAndroid) {
        try {
          await _player.setPitch(_playbackPitch);
        } catch (_) {}
      }
    }
    await _savePlaybackPrefs();
  }

  Future<void> setPitchSemitones(double semitones) async {
    final st = semitones.clamp(-12.0, 12.0);
    final factor = math.pow(2.0, st / 12.0).toDouble().clamp(0.5, 2.0);
    await setPlaybackPitch(factor);
  }

  Future<void> setTempoPercent(double percent) async {
    await setPlaybackSpeed((percent / 100.0).clamp(0.5, 2.0));
  }

  Future<void> toggleLinkPitchTempo() async {
    _linkPitchTempo = !_linkPitchTempo;
    if (_linkPitchTempo) {
      _cancelHqPitchRender();
      await _restoreFromHqPitchIfNeeded();
      if (_isAndroid) {
        try {
          await _player.setPitch(_playbackPitch);
        } catch (_) {}
      }
    } else if (_needsHqPitch) {
      _scheduleHqPitchRender(immediate: true);
    }
    await _savePlaybackPrefs();
    notifyListeners();
  }

  Future<void> setHqPitchEnabled(bool enabled) async {
    if (_hqPitchEnabled == enabled) return;
    _hqPitchEnabled = enabled;
    notifyListeners();
    await _savePlaybackPrefs();
    if (enabled && _needsHqPitch) {
      _scheduleHqPitchRender(immediate: true);
    } else if (!enabled) {
      _cancelHqPitchRender();
      await _restoreFromHqPitchIfNeeded();
      if (_isAndroid) {
        try {
          await _player.setPitch(_playbackPitch);
        } catch (_) {}
      }
    }
  }

  void _cancelHqPitchRender() {
    _hqPitchDebounce?.cancel();
    _hqPitchDebounce = null;
    _hqPitchRequestId++;
    if (_isProcessingHqPitch) {
      _isProcessingHqPitch = false;
      hqPitchProgressNotifier.value = 0;
      unawaited(_audioFxBridge.cancelHqPitch());
      notifyListeners();
    }
  }

  Future<void> _restoreFromHqPitchIfNeeded() async {
    if (_activeHqPitchSourcePath == null) return;
    final track = currentTrack;
    _activeHqPitchSourcePath = null;
    _activeHqPitchSemitones = null;
    if (track == null) return;
    final restorePath = (_activeStemMode != null && _activeStemOutputPath != null)
        ? _activeStemOutputPath!
        : track.path;
    final curPos = positionNotifier.value;
    final wasPlaying = _isPlaying;
    await _cancelCrossfade();
    try {
      _activeDeckHasFullQueue = false;
      await _player.setVolume(1.0);
      await _player.setFilePath(restorePath, initialPosition: curPos);
      await _player.setSpeed(_playbackSpeed);
      if (_isAndroid) await _player.setPitch(_playbackPitch);
      await _player.setLoopMode(_loopMode);
      notifyListeners();
      if (wasPlaying) {
        unawaited(_player.play());
      }
    } catch (_) {}
  }

  void _scheduleHqPitchRender({bool immediate = false}) {
    _hqPitchDebounce?.cancel();
    _hqPitchDebounce = null;
    final track = currentTrack;
    if (!_needsHqPitch || track == null) return;
    final targetSt = pitchSemitones;
    if (isHqPitchActiveForCurrentTrack &&
        (_activeHqPitchSemitones! - targetSt).abs() < 0.05) {
      return;
    }
    if (_isProcessingHqPitch) {
      unawaited(_audioFxBridge.cancelHqPitch());
    }
    _hqPitchError = null;
    final reqId = ++_hqPitchRequestId;
    _hqPitchDebounce = Timer(
      immediate
          ? const Duration(milliseconds: 60)
          : const Duration(milliseconds: 400),
      () {
        unawaited(_renderAndApplyHqPitch(reqId, track.path, targetSt));
      },
    );
  }

  Future<void> _renderAndApplyHqPitch(
    int reqId,
    String trackPath,
    double semitones,
  ) async {
    if (reqId != _hqPitchRequestId ||
        currentTrack?.path != trackPath ||
        !_needsHqPitch) {
      return;
    }
    _hqPitchError = null;
    _isProcessingHqPitch = true;
    hqPitchProgressNotifier.value = 1;
    notifyListeners();

    final srcPath = (_activeStemMode != null && _activeStemOutputPath != null)
        ? _activeStemOutputPath!
        : trackPath;

    final wavPath = await _audioFxBridge.processHqPitch(
      srcPath,
      semitones: semitones,
    );

    if (reqId != _hqPitchRequestId ||
        currentTrack?.path != trackPath ||
        !_needsHqPitch) {
      if (_isProcessingHqPitch) {
        _isProcessingHqPitch = false;
        hqPitchProgressNotifier.value = 0;
        notifyListeners();
      }
      return;
    }

    if (wavPath == null || wavPath.isEmpty || wavPath.startsWith('ERROR:')) {
      _isProcessingHqPitch = false;
      hqPitchProgressNotifier.value = 0;
      if (wavPath != null && wavPath.startsWith('ERROR:')) {
        _hqPitchError = wavPath.substring(6);
      }
      notifyListeners();
      return;
    }

    final curPos = positionNotifier.value;
    final wasPlaying = _isPlaying;
    await _cancelCrossfade();
    if (reqId != _hqPitchRequestId || currentTrack?.path != trackPath) {
      _isProcessingHqPitch = false;
      hqPitchProgressNotifier.value = 0;
      notifyListeners();
      return;
    }

    try {
      _activeDeckHasFullQueue = false;
      await _player.setVolume(1.0);
      await _player.setFilePath(wavPath, initialPosition: curPos);
      await _player.setSpeed(_playbackSpeed);
      // Bypass ExoPlayer's WSOLA pitch shifter (1.0) since WAV is already HQ pitch-shifted!
      if (_isAndroid) await _player.setPitch(1.0);
      await _player.setLoopMode(_loopMode);
      _activeHqPitchSemitones = semitones;
      _activeHqPitchSourcePath = trackPath;
      _isProcessingHqPitch = false;
      hqPitchProgressNotifier.value = 100;
      notifyListeners();
      if (wasPlaying) {
        unawaited(_player.play());
      }
    } catch (_) {
      _isProcessingHqPitch = false;
      hqPitchProgressNotifier.value = 0;
      notifyListeners();
    }
  }

  Future<void> setCompressorEnabled(bool enabled) async {
    _compressorEnabled = enabled;
    notifyListeners();
    await _applyAllDspSettings();
    await _savePlaybackPrefs();
  }

  Future<void> setCompressorStrength(double strength) async {
    _compressorStrength = strength.clamp(0.0, 1.0);
    notifyListeners();
    if (_compressorEnabled) {
      await _applyAllDspSettings();
    }
    await _savePlaybackPrefs();
  }

  Future<void> setReverbEnabled(bool enabled) async {
    _reverbEnabled = enabled;
    notifyListeners();
    await _applyAllDspSettings();
    await _savePlaybackPrefs();
  }

  Future<void> setReverbPreset(int preset) async {
    _reverbPreset = preset.clamp(1, 6);
    notifyListeners();
    if (_reverbEnabled) {
      await _applyAllDspSettings();
    }
    await _savePlaybackPrefs();
  }

  Future<void> setMuteMode(int mode) async {
    final nextMode = mode.clamp(0, 3);
    if ((nextMode == 2 || nextMode == 3) && _activeStemMode != null) {
      await setStemSeparationMode(null);
    }
    _muteMode = nextMode;
    notifyListeners();
    await _applyAllDspSettings();
    await _savePlaybackPrefs();
  }

  /// Offline Native Stem Separation:
  /// [mode]: null (off/original), 'fast_no_vocals', 'ultra_no_vocals',
  /// 'fast_no_music', or 'ultra_no_music'.
  Future<bool> setStemSeparationMode(String? mode) async {
    final track = currentTrack;
    if (track == null) return false;

    // Tapping the already-active mode turns it OFF and restores the original track!
    final targetMode = (mode != null &&
            mode == _activeStemMode &&
            _activeInstrumentalSourcePath == track.path)
        ? null
        : mode;

    if (targetMode == null) {
      final wasActive = _activeStemMode != null;
      _activeStemMode = null;
      _activeInstrumentalSourcePath = null;
      _activeStemOutputPath = null;
      _activeHqPitchSourcePath = null;
      _activeHqPitchSemitones = null;
      _isProcessingVocalRemoval = false;
      stemProgressNotifier.value = 0;
      notifyListeners();
      if (wasActive) {
        final curPos = positionNotifier.value;
        final wasPlaying = _isPlaying;
        await _cancelCrossfade();
        try {
          _activeDeckHasFullQueue = false;
          await _player.setVolume(1.0);
          await _player.setFilePath(track.path, initialPosition: curPos);
          await _player.setSpeed(_playbackSpeed);
          if (_isAndroid) await _player.setPitch(_playbackPitch);
          await _player.setLoopMode(_loopMode);
          if (wasPlaying) {
            unawaited(_player.play());
          }
          if (_needsHqPitch) {
            _scheduleHqPitchRender(immediate: true);
          }
        } catch (_) {}
      }
      return true;
    }

    if (_isProcessingVocalRemoval) return false;
    // Clear EQ-only vocal/music cut so it doesn't double-filter the clean stem
    if (_muteMode == 2 || _muteMode == 3) {
      _muteMode = 0;
      await _applyAllDspSettings();
    }

    _isProcessingVocalRemoval = true;
    stemProgressNotifier.value = 1;
    notifyListeners();

    final stemPath = await _audioFxBridge.processStemSeparation(
      track.path,
      mode: targetMode,
    );
    if (currentTrack?.path != track.path) {
      _isProcessingVocalRemoval = false;
      stemProgressNotifier.value = 0;
      notifyListeners();
      return false;
    }
    if (stemPath == null || stemPath.isEmpty) {
      _isProcessingVocalRemoval = false;
      stemProgressNotifier.value = 0;
      notifyListeners();
      return false;
    }

    final curPos = positionNotifier.value;
    final wasPlaying = _isPlaying;
    await _cancelCrossfade();
    try {
      _activeDeckHasFullQueue = false;
      await _player.setVolume(1.0);
      await _player.setFilePath(stemPath, initialPosition: curPos);
      await _player.setSpeed(_playbackSpeed);
      if (_isAndroid) await _player.setPitch(_playbackPitch);
      await _player.setLoopMode(_loopMode);
      _activeStemMode = targetMode;
      _activeInstrumentalSourcePath = track.path;
      _activeStemOutputPath = stemPath;
      _activeHqPitchSourcePath = null;
      _activeHqPitchSemitones = null;
      _isProcessingVocalRemoval = false;
      stemProgressNotifier.value = 100;
      notifyListeners();
      if (wasPlaying) {
        unawaited(_player.play());
      }
      if (_needsHqPitch) {
        _scheduleHqPitchRender(immediate: true);
      }
      return true;
    } catch (_) {
      _isProcessingVocalRemoval = false;
      stemProgressNotifier.value = 0;
      notifyListeners();
      return false;
    }
  }

  Future<void> applyStudioPreset(String id) async {
    switch (id) {
      case 'slowed_reverb':
        final alreadyActive = _reverbEnabled && _playbackSpeed < 0.92;
        if (alreadyActive) {
          _linkPitchTempo = false;
          _playbackSpeed = 1.0;
          _playbackPitch = 1.0;
          _reverbEnabled = false;
        } else {
          _linkPitchTempo = true;
          _playbackSpeed = 0.85;
          _playbackPitch = 0.85;
          _reverbEnabled = true;
          _reverbPreset = 5; // Large Hall
        }
        break;
      case 'nightcore':
        final alreadyActive = _playbackSpeed > 1.18 && _playbackPitch > 1.18;
        if (alreadyActive) {
          _linkPitchTempo = false;
          _playbackSpeed = 1.0;
          _playbackPitch = 1.0;
        } else {
          _linkPitchTempo = true;
          _playbackSpeed = 1.25;
          _playbackPitch = 1.25;
          _reverbEnabled = false;
        }
        break;
      case 'remove_vocals':
        _muteMode = _muteMode == 2 ? 0 : 2;
        break;
      case 'mute_bass':
        _muteMode = _muteMode == 1 ? 0 : 1;
        break;
      case 'reset':
      default:
        _linkPitchTempo = false;
        _playbackSpeed = 1.0;
        _playbackPitch = 1.0;
        _compressorEnabled = false;
        _reverbEnabled = false;
        _muteMode = 0;
        break;
    }
    // Notify UI immediately (0ms lag) before applying async native player/DSP calls!
    notifyListeners();
    _cancelHqPitchRender();
    await _restoreFromHqPitchIfNeeded();
    try {
      await _player.setSpeed(_playbackSpeed);
    } catch (_) {}
    if (_isAndroid) {
      try {
        await _player.setPitch(_playbackPitch);
      } catch (_) {}
    }
    if (_needsHqPitch) {
      _scheduleHqPitchRender(immediate: true);
    }
    await _applyAllDspSettings();
    await _savePlaybackPrefs();
  }

  Future<void> saveEffectPreset(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    _savedEffectPresets.removeWhere((p) => p['name'] == clean);
    _savedEffectPresets.insert(0, {
      'name': clean,
      'speed': _playbackSpeed,
      'pitch': _playbackPitch,
      'link': _linkPitchTempo,
      'compEn': _compressorEnabled,
      'compStr': _compressorStrength,
      'reverbEn': _reverbEnabled,
      'reverbPreset': _reverbPreset,
      'muteMode': _muteMode,
      'eqEn': _eqEnabled,
    });
    await _savePlaybackPrefs();
    notifyListeners();
  }

  Future<void> loadEffectPreset(Map<String, dynamic> preset) async {
    _linkPitchTempo = preset['link'] as bool? ?? false;
    _playbackSpeed = (preset['speed'] as num?)?.toDouble().clamp(0.5, 2.0) ?? 1.0;
    _playbackPitch = (preset['pitch'] as num?)?.toDouble().clamp(0.5, 2.0) ?? 1.0;
    _compressorEnabled = preset['compEn'] as bool? ?? false;
    _compressorStrength =
        (preset['compStr'] as num?)?.toDouble().clamp(0.0, 1.0) ?? 0.5;
    _reverbEnabled = preset['reverbEn'] as bool? ?? false;
    _reverbPreset = (preset['reverbPreset'] as num?)?.toInt().clamp(1, 6) ?? 5;
    _muteMode = (preset['muteMode'] as num?)?.toInt().clamp(0, 3) ?? 0;
    if (preset['eqEn'] is bool) _eqEnabled = preset['eqEn'] as bool;
    await _player.setSpeed(_playbackSpeed);
    if (_isAndroid) {
      await _player.setPitch(_playbackPitch);
    }
    await _applyAllDspSettings();
    await _savePlaybackPrefs();
    notifyListeners();
  }

  Future<void> deleteEffectPreset(String name) async {
    _savedEffectPresets.removeWhere((p) => p['name'] == name);
    await _savePlaybackPrefs();
    notifyListeners();
  }

  Future<void> setCrossfadeSeconds(int seconds) async {
    _crossfadeSeconds = seconds.clamp(0, maxCrossfadeSeconds);
    if (_crossfadeSeconds == 0) {
      await _cancelCrossfade();
      await _player.setVolume(1.0);
    }
    await _savePlaybackPrefs();
    notifyListeners();
  }

  /// 1-tap A-B Repeat cycle: Set A -> Set B (start loop) -> Clear.
  Future<void> cycleAbRepeat() async {
    final pos = positionNotifier.value;
    if (_abPointA == null) {
      _abPointA = pos;
      _abPointB = null;
      notifyListeners();
      return;
    }
    if (_abPointB == null) {
      await setAbPointB(pos);
      return;
    }
    clearAbRepeat();
  }

  void setAbPointA(Duration pos) {
    _abPointA = pos;
    if (_abPointB != null && _abPointB! <= _abPointA!) {
      _abPointB = null;
    }
    notifyListeners();
  }

  Future<void> setAbPointB(Duration pos) async {
    if (_abPointA == null) {
      _abPointA = Duration.zero;
    }
    Duration a = _abPointA!;
    Duration b = pos;
    if (b < a) {
      final tmp = a;
      a = b;
      b = tmp;
    }
    if ((b - a).inMilliseconds < 500) {
      b = a + const Duration(seconds: 1);
    }
    _abPointA = a;
    _abPointB = b;
    _lastAbJumpAt = DateTime.now();
    await _player.seek(a);
    positionNotifier.value = a;
    notifyListeners();
  }

  void clearAbRepeat() {
    if (_abPointA == null && _abPointB == null) return;
    _abPointA = null;
    _abPointB = null;
    notifyListeners();
  }

  void _bindActivePlayerStreams() {
    _posSub?.cancel();
    _durSub?.cancel();
    _stateSub?.cancel();
    _indexSub?.cancel();
    _sessionSub?.cancel();
    _eventSub?.cancel();

    final p = _player;

    _eventSub = p.playbackEventStream.listen(
      (_) {},
      onError: (Object e, StackTrace _) {
        debugPrint('ExoPlayer playback error: $e');
        final track = currentTrack;
        // Only run compat fallback when the current track actually failed to play
        // (never interrupt a healthy playing track when background queue preloading errors on another item!)
        if (track != null &&
            _isAndroid &&
            !p.playing &&
            !_compatAttemptedPaths.contains(track.path)) {
          unawaited(_tryPlayCompatFallback(track, _playRequestId));
        }
      },
    );

    // Update ValueNotifiers directly without triggering global notifyListeners()
    _posSub = p.positionStream.listen((pos) {
      positionNotifier.value = pos;
      final now = DateTime.now();

      // A-B Repeat: loop seamlessly back to Point A when reaching Point B
      if (_abPointA != null &&
          _abPointB != null &&
          _isPlaying &&
          pos >= _abPointB! &&
          now.difference(_lastAbJumpAt).inMilliseconds > 300) {
        _lastAbJumpAt = now;
        p.seek(_abPointA!);
        positionNotifier.value = _abPointA!;
        return;
      }

      // Save last position every 5s for instant Resume on next launch
      if (_isPlaying && now.difference(_lastSavedPosAt).inSeconds >= 5) {
        _lastSavedPosAt = now;
        _saveLastPlaybackState();
      }

      // True Zero-Stutter Ping-Pong Dual-Deck Crossfade (up to 20s)!
      if (_crossfadeSeconds > 0 &&
          _isPlaying &&
          !_isCrossfading &&
          !_isStartingCrossfade &&
          _loopMode != LoopMode.one &&
          !isAbRepeatActive &&
          !_sleepAfterCurrentTrack) {
        final durMs = durationNotifier.value.inMilliseconds;
        if (durMs > 4000) {
          final speed = _playbackSpeed.clamp(0.5, 2.0);
          final requestedTrackFadeMs = (_crossfadeSeconds * 1000 * speed).round();
          // On short tracks, cap fade to 45% of track length so it still blends smoothly
          final effectiveTrackFadeMs =
              math.min(requestedTrackFadeMs, (durMs * 0.45).round());
          final remainingTrackMs = durMs - pos.inMilliseconds;
          // 1) Silently preload & warm up DSP on standby deck 5s before crossfade!
          if (remainingTrackMs > effectiveTrackFadeMs &&
              remainingTrackMs <= effectiveTrackFadeMs + 5000) {
            _preloadNextForCrossfade();
          }
          // 2) Start zero-stutter overlapping crossfade right on cue!
          if (remainingTrackMs > 350 &&
              remainingTrackMs <= effectiveTrackFadeMs) {
            _startSeamlessDualDeckCrossfade(remainingTrackMs);
          }
        }
      }
    });

    _durSub = p.durationStream.listen((dur) {
      if (dur != null) {
        durationNotifier.value = dur;
        _syncNativeMediaNotification();
      }
    });

    _stateSub = p.playerStateStream.listen((state) {
      // During dual-deck handoff, ignore the brief initial playing=false event
      // from the newly bound incoming deck so it never cancels the crossfade!
      if (_isStartingCrossfade && !state.playing) {
        return;
      }
      if (_isPlaying != state.playing) {
        _isPlaying = state.playing;
        if (!_isPlaying) {
          _saveLastPlaybackState();
        }
        notifyListeners();
        _syncNativeMediaNotification();
      }
      // Handle natural track completion when active deck is in single-track / compat mode
      if (!_activeDeckHasFullQueue &&
          !_isHandlingTrackCompletion &&
          state.processingState == ProcessingState.completed) {
        if (_sleepAfterCurrentTrack) {
          _sleepAfterCurrentTrack = false;
          p.pause();
          notifyListeners();
          return;
        }
        if (_loopMode == LoopMode.one) {
          _isHandlingTrackCompletion = true;
          unawaited(Future<void>(() async {
            try {
              await p.seek(Duration.zero);
              await p.play();
            } catch (_) {} finally {
              await Future<void>.delayed(const Duration(milliseconds: 250));
              _isHandlingTrackCompletion = false;
            }
          }));
        } else {
          final nextIdx = nextQueueIndex;
          final atEnd = _loopMode == LoopMode.off &&
              !_shuffleEnabled &&
              _currentIndex >= _queue.length - 1;
          if (nextIdx != null && !atEnd) {
            _isHandlingTrackCompletion = true;
            unawaited(Future<void>(() async {
              try {
                await _jumpToQueueIndex(nextIdx, autoPlay: true);
              } catch (e) {
                debugPrint('Completion advance error: $e');
              } finally {
                _isHandlingTrackCompletion = false;
              }
            }));
          }
        }
      }
    });

    _indexSub = p.currentIndexStream.listen((index) {
      if (!_activeDeckHasFullQueue || _queueUpdateDepth > 0) return;
      if (index != null && index >= 0 && index < _queue.length) {
        if (_currentIndex != index) {
          if (_sleepAfterCurrentTrack) {
            _sleepAfterCurrentTrack = false;
            p.pause();
            notifyListeners();
            return;
          }
          _currentIndex = index;
          _abPointA = null;
          _abPointB = null;
          _activeStemMode = null;
          _activeInstrumentalSourcePath = null;
          _activeStemOutputPath = null;
          _activeHqPitchSourcePath = null;
          _activeHqPitchSemitones = null;
          _cancelHqPitchRender();
          _preloadedTrackPath = null;
          _preloadedQueueIndex = null;
          _incrementPlayCount(_queue[index].path);
          _saveLastPlaybackState();
          if (!_isCrossfading && p.volume < 0.99) {
            p.setVolume(1.0);
          }
          notifyListeners();
          _loadLyricsForCurrentTrack();
          _syncNativeMediaNotification();
          if (_needsHqPitch) {
            _scheduleHqPitchRender(immediate: true);
          }
        }
      }
    });

    if (_isAndroid) {
      _sessionSub = p.androidAudioSessionIdStream.listen((sessionId) async {
        if (sessionId != null &&
            sessionId > 0 &&
            !_initializedSessionIds.contains(sessionId)) {
          _initializedSessionIds.add(sessionId);
          await _audioFxBridge.initEffects(sessionId);
          await _initAndroidEqualizerParams();
          await _applyAllDspSettings();
        }
      });
    }
  }

  Future<void> _cancelCrossfade() async {
    _xfadeTimer?.cancel();
    _xfadeTimer = null;
    _isStartingCrossfade = false;
    _preloadedTrackPath = null;
    _preloadedQueueIndex = null;
    if (_isCrossfading) {
      _isCrossfading = false;
      try {
        await _standbyPlayer.stop();
      } catch (_) {}
      try {
        await _player.setVolume(1.0);
      } catch (_) {}
    }
  }

  /// Silently decodes, buffers, and warms up DSP for the incoming track on the
  /// standby deck 5s BEFORE crossfade so there is ZERO stutter at transition!
  Future<void> _preloadNextForCrossfade() async {
    if (_isPreloadingXfade || _isCrossfading || _isStartingCrossfade) return;
    final targetIdx = nextQueueIndex;
    if (targetIdx == null) return;
    if (_loopMode == LoopMode.off &&
        !_shuffleEnabled &&
        _currentIndex >= _queue.length - 1) {
      return;
    }
    final nextTrack = _queue[targetIdx];
    if (_preloadedTrackPath == nextTrack.path &&
        _preloadedQueueIndex == targetIdx) {
      return;
    }

    _isPreloadingXfade = true;
    try {
      final standby = _standbyPlayer;
      final standbyEq = _activeDeck == 0 ? _eqB : _eqA;
      final standbyLoud = _activeDeck == 0 ? _loudB : _loudA;
      await standby.stop();
      await standby.setVolume(0.0);
      await standby.setFilePath(nextTrack.path);
      await standby.setSpeed(_playbackSpeed);
      if (_isAndroid) {
        await standby.setPitch(_playbackPitch);
        // Pre-initialize native AudioEffects & EQ on standby deck while silent
        // so ZERO effect creation happens at the crossfade transition moment!
        final sid = standby.androidAudioSessionId;
        if (sid != null && sid > 0 && !_initializedSessionIds.contains(sid)) {
          _initializedSessionIds.add(sid);
          await _audioFxBridge.initEffects(sid);
        }
        await _applyDeckEqAndLoudness(standbyEq, standbyLoud, standby);
      }
      await standby.setLoopMode(LoopMode.off);
      _preloadedTrackPath = nextTrack.path;
      _preloadedQueueIndex = targetIdx;
    } catch (_) {
      _preloadedTrackPath = null;
      _preloadedQueueIndex = null;
    } finally {
      _isPreloadingXfade = false;
    }
  }

  /// True Zero-Stutter Ping-Pong Dual-Deck Equal-Power Crossfade!
  /// Neither Track 1 nor Track 2 is EVER stopped or seeked during playback:
  /// - Outgoing deck stays playing continuously while fading 1.0 -> 0.0 (cos)
  /// - Incoming deck (already preloaded & DSP-warmed at 0:00) starts at 0.0 -> 1.0 (sin)
  Future<void> _startSeamlessDualDeckCrossfade(int remainingTrackMs) async {
    if (_isCrossfading || _isStartingCrossfade) return;
    final targetIdx = nextQueueIndex;
    if (targetIdx == null) return;
    if (_loopMode == LoopMode.off &&
        !_shuffleEnabled &&
        _currentIndex >= _queue.length - 1) {
      return;
    }

    _isStartingCrossfade = true;
    _isCrossfading = true;
    final incomingTrack = _queue[targetIdx];
    final outgoingDeck = _player;
    final incomingDeck = _standbyPlayer;
    final incomingEq = _activeDeck == 0 ? _eqB : _eqA;
    final incomingLoud = _activeDeck == 0 ? _loudB : _loudA;

    try {
      // Ensure incoming track is preloaded on standby deck (instant if already preloaded!)
      if (_preloadedTrackPath != incomingTrack.path ||
          _preloadedQueueIndex != targetIdx) {
        await incomingDeck.stop();
        await incomingDeck.setVolume(0.0);
        await incomingDeck.setFilePath(incomingTrack.path);
        await incomingDeck.setSpeed(_playbackSpeed);
        if (_isAndroid) {
          await incomingDeck.setPitch(_playbackPitch);
          final sid = incomingDeck.androidAudioSessionId;
          if (sid != null && sid > 0 && !_initializedSessionIds.contains(sid)) {
            _initializedSessionIds.add(sid);
            await _audioFxBridge.initEffects(sid);
          }
          await _applyDeckEqAndLoudness(incomingEq, incomingLoud, incomingDeck);
        }
        await incomingDeck.setLoopMode(LoopMode.off);
      } else {
        // Sync speed/pitch in case user tweaked them after preload
        await incomingDeck.setSpeed(_playbackSpeed);
        if (_isAndroid) {
          await incomingDeck.setPitch(_playbackPitch);
        }
      }

      if (!_isCrossfading || !_isPlaying) {
        await _cancelCrossfade();
        return;
      }

      // 1. Start incoming deck silently at volume 0.0 and wait until ExoPlayer
      // actually begins audio output (outgoingDeck keeps playing uninterrupted!).
      await incomingDeck.setVolume(0.0);
      unawaited(incomingDeck.play());
      if (!incomingDeck.playing) {
        try {
          await incomingDeck.playerStateStream
              .firstWhere((s) => s.playing)
              .timeout(const Duration(milliseconds: 450));
        } catch (_) {}
      }

      if (!_isCrossfading || !_isPlaying) {
        await _cancelCrossfade();
        return;
      }

      // Compute exact wall-clock fade duration accounting for playbackSpeed and
      // a 250ms safety buffer so outgoingDeck finishes fading to 0.0 and stops
      // BEFORE it can ever hit end-of-track or auto-advance in full-queue mode!
      final speed = _playbackSpeed.clamp(0.5, 2.0);
      final outDurMs = outgoingDeck.duration?.inMilliseconds ??
          durationNotifier.value.inMilliseconds;
      final outPosMs = outgoingDeck.position.inMilliseconds;
      final freshRemTrackMs =
          outDurMs > outPosMs ? (outDurMs - outPosMs) : remainingTrackMs;
      final realRemainingMs = (freshRemTrackMs / speed).round();
      final maxAllowedMs = _crossfadeSeconds * 1000;
      final actualFadeMs = math
          .min(maxAllowedMs, realRemainingMs - 250)
          .clamp(500, maxCrossfadeSeconds * 1000);

      // 2. Ping-pong active deck to incomingDeck so UI/Seekbar update immediately!
      _activeDeck = 1 - _activeDeck;
      _activeDeckHasFullQueue = false;
      _preloadedTrackPath = null;
      _preloadedQueueIndex = null;
      _currentIndex = targetIdx;
      _abPointA = null;
      _abPointB = null;
      positionNotifier.value = incomingDeck.position;
      durationNotifier.value = incomingDeck.duration ?? incomingTrack.duration;
      _bindActivePlayerStreams();
      _isStartingCrossfade = false;
      notifyListeners();

      // 3. Smooth 25Hz (40ms) Equal-Power Cosine/Sine crossfade curve ->
      // silky smooth volume ramp without flooding Android's main Looper!
      final startedAt = DateTime.now();
      _xfadeTimer?.cancel();
      _xfadeTimer = Timer.periodic(const Duration(milliseconds: 40), (timer) {
        if (!_isCrossfading || !_isPlaying) {
          timer.cancel();
          _cancelCrossfade();
          return;
        }
        final elapsed = DateTime.now().difference(startedAt).inMilliseconds;
        final t = (elapsed / actualFadeMs).clamp(0.0, 1.0);
        final outVol = math.cos(t * math.pi * 0.5).clamp(0.0, 1.0);
        final inVol = math.sin(t * math.pi * 0.5).clamp(0.0, 1.0);
        outgoingDeck.setVolume(outVol);
        incomingDeck.setVolume(inVol);

        if (t >= 1.0) {
          timer.cancel();
          _xfadeTimer = null;
          _isCrossfading = false;
          outgoingDeck.stop();
          incomingDeck.setVolume(1.0);
        }
      });

      // 4. Stagger disk I/O, lyrics loading & notification bitmap rendering by 220ms
      // so the transition frame itself stays 100% stutter-free!
      final trackPath = incomingTrack.path;
      Timer(const Duration(milliseconds: 220), () {
        if (currentTrack?.path != trackPath) return;
        _incrementPlayCount(trackPath);
        _saveLastPlaybackState();
        _loadLyricsForCurrentTrack();
        _syncNativeMediaNotification();
      });
    } catch (_) {
      await _cancelCrossfade();
    } finally {
      _isStartingCrossfade = false;
    }
  }

  Future<void> _saveLastPlaybackState() async {
    final track = currentTrack;
    if (track == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('voxen_last_track_path_v1', track.path);
      await prefs.setInt(
          'voxen_last_pos_ms_v1', positionNotifier.value.inMilliseconds);
    } catch (_) {}
  }

  Future<void> _restoreLastPlaybackState() async {
    if (_allTracks.isEmpty) return;
    final int requestId = ++_playRequestId;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (requestId != _playRequestId) return;
      final lastPath = prefs.getString('voxen_last_track_path_v1');
      final lastPosMs = prefs.getInt('voxen_last_pos_ms_v1') ?? 0;
      if (lastPath == null || lastPath.isEmpty) return;

      final idx = _allTracks.indexWhere((t) => t.path == lastPath);
      if (idx < 0) return;

      _queue = List<Track>.from(_allTracks);
      _rebuildShuffleOrder();
      _currentIndex = idx;
      final initialPos = Duration(milliseconds: lastPosMs.clamp(0, 86400000));
      positionNotifier.value = initialPos;
      final sources = _queue.map((t) => AudioSource.file(t.path)).toList();
      _queueUpdateDepth++;
      _activeDeckHasFullQueue = false;
      try {
        await _player.setAudioSources(
          sources,
          initialIndex: _currentIndex,
          initialPosition: initialPos,
        );
        if (requestId != _playRequestId) return;
        _activeDeckHasFullQueue = true;
      } finally {
        _queueUpdateDepth--;
      }
      await _player.setSpeed(_playbackSpeed);
      if (_isAndroid) {
        await _player.setPitch(_playbackPitch);
      }
      if (requestId != _playRequestId) return;
      _loadLyricsForCurrentTrack();
      // Activate MediaSession immediately so headset buttons work everywhere even before tapping Play!
      await _syncNativeMediaNotification();
    } catch (_) {}
  }

  // ==================== Queue Actions, Delete, Share, Ringtone ====================

  Future<void> playNext(Track track) async {
    if (_queue.isEmpty || _currentIndex < 0) {
      await playTracks([track], startIndex: 0);
      return;
    }
    final insertIdx = (_currentIndex + 1).clamp(0, _queue.length);
    _queue.insert(insertIdx, track);
    _rebuildShuffleOrder();
    if (_activeDeckHasFullQueue) {
      try {
        await _player.insertAudioSource(insertIdx, AudioSource.file(track.path));
      } catch (_) {
        _activeDeckHasFullQueue = false;
      }
    }
    notifyListeners();
  }

  Future<void> addToQueue(Track track) async {
    if (_queue.isEmpty) {
      await playTracks([track], startIndex: 0);
      return;
    }
    _queue.add(track);
    _rebuildShuffleOrder();
    if (_activeDeckHasFullQueue) {
      try {
        await _player.addAudioSource(AudioSource.file(track.path));
      } catch (_) {
        _activeDeckHasFullQueue = false;
      }
    }
    notifyListeners();
  }

  Future<bool> deleteTrackFromDevice(Track track) async {
    await ensureFileWritePermission();
    try {
      final f = File(track.path);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {
      return false;
    }

    if (currentTrack?.path == track.path) {
      await _player.stop();
    }
    _activeDeckHasFullQueue = false;
    _allTracks = _allTracks.where((t) => t.path != track.path).toList();
    _queue = _queue.where((t) => t.path != track.path).toList();
    _rebuildShuffleOrder();
    if (_currentIndex >= _queue.length) {
      _currentIndex = _queue.isEmpty ? -1 : _queue.length - 1;
    }
    _favorites.remove(track.path);
    _playCounts.remove(track.path);
    _customCovers.remove(track.path);
    _playlists = _playlists
        .map((pl) => pl.copyWith(
              trackPaths:
                  pl.trackPaths.where((tp) => tp != track.path).toList(),
            ))
        .toList();

    _invalidateLibraryCaches();
    await _libraryService.saveCachedLibrary(_allTracks);
    await _libraryService.saveFavorites(_favorites);
    await _libraryService.savePlayCounts(_playCounts);
    await _libraryService.saveCustomCovers(_customCovers);
    await _persistPlaylistsAndFiles();
    notifyListeners();
    return true;
  }

  Future<bool> shareTrack(Track track) =>
      _audioFxBridge.shareAudioFile(track.path, track.title);

  Future<String> setTrackAsRingtone(Track track) =>
      _audioFxBridge.setAsRingtone(track.path, track.title);

  // ==================== Per-Device Auto EQ Profiles ====================

  Future<void> setPerDeviceEqEnabled(bool enabled) async {
    _perDeviceEqEnabled = enabled;
    await _savePlaybackPrefs();
    if (enabled) {
      await _saveCurrentDeviceEqProfile();
    }
    notifyListeners();
  }

  /// Enables/disables Music Do-Not-Disturb mode (persisted across app launches).
  /// Returns 'OK', 'NEED_PERMISSION', or 'ERROR:...'.
  Future<String> setMusicDndEnabled(bool enabled) async {
    final res = await _audioFxBridge.setMusicDndMode(
      enabled,
      openSettings: enabled,
    );
    if (res == 'OK') {
      _musicDndEnabled = enabled;
      notifyListeners();
      await _savePlaybackPrefs();
    }
    return res;
  }

  Future<void> _loadDeviceEqProfiles() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('voxen_device_eq_profiles_v1');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        _deviceEqProfiles = decoded.map(
          (k, v) => MapEntry(k, Map<String, dynamic>.from(v as Map)),
        );
      }
    } catch (_) {}
  }

  Future<void> _saveCurrentDeviceEqProfile() async {
    if (!_perDeviceEqEnabled || _activeAudioDevice.isEmpty) return;
    _deviceEqProfiles[_activeAudioDevice] = {
      'eqEnabled': _eqEnabled,
      'selectedPreset': _selectedPreset,
      'bandGains': List<double>.from(_bandGains),
      'bassLevel': _bassLevel,
      'trebleLevel': _trebleLevel,
      'virtualizerLevel': _virtualizerLevel,
      'loudnessGainDb': _loudnessGainDb,
    };
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'voxen_device_eq_profiles_v1',
        jsonEncode(_deviceEqProfiles),
      );
    } catch (_) {}
  }

  Future<void> _handleAudioDeviceChanged(String deviceName) async {
    if (deviceName == _activeAudioDevice) return;
    _activeAudioDevice = deviceName;
    if (_perDeviceEqEnabled && _deviceEqProfiles.containsKey(deviceName)) {
      final p = _deviceEqProfiles[deviceName]!;
      if (p['eqEnabled'] is bool) _eqEnabled = p['eqEnabled'] as bool;
      if (p['selectedPreset'] is String) {
        _selectedPreset = p['selectedPreset'] as String;
      }
      if (p['bandGains'] is List) {
        final raw = (p['bandGains'] as List)
            .whereType<num>()
            .map((e) => e.toDouble().clamp(_minBandDb, _maxBandDb))
            .toList();
        if (raw.length == _bandGains.length) _bandGains = raw;
      }
      if (p['bassLevel'] is num) {
        _bassLevel = (p['bassLevel'] as num).toDouble().clamp(-10.0, 10.0);
      }
      if (p['trebleLevel'] is num) {
        _trebleLevel = (p['trebleLevel'] as num).toDouble().clamp(-10.0, 10.0);
      }
      if (p['virtualizerLevel'] is num) {
        _virtualizerLevel =
            (p['virtualizerLevel'] as num).toDouble().clamp(0.0, 100.0);
      }
      if (p['loudnessGainDb'] is num) {
        _loudnessGainDb =
            (p['loudnessGainDb'] as num).toDouble().clamp(0.0, 10.0);
      }
      await _applyAllDspSettings();
    }
    notifyListeners();
  }

  /// Exports ALL music, EQ, folder, playlist, and playback settings for Profile Backup.
  Map<String, dynamic> exportProfileMap() => {
        'zoomLevel': _zoomLevel.name,
        'sortMode': _sortMode.name,
        'shuffleEnabled': _shuffleEnabled,
        'loopMode': _loopMode.name,
        'musicDndEnabled': _musicDndEnabled,
        'eqEnabled': _eqEnabled,
        'selectedPreset': _selectedPreset,
        'bandGains': _bandGains,
        'bassLevel': _bassLevel,
        'trebleLevel': _trebleLevel,
        'virtualizerLevel': _virtualizerLevel,
        'loudnessGainDb': _loudnessGainDb,
        'folders': _folders.map((f) => f.toJson()).toList(),
        'hiddenSubfolders': _hiddenSubfolders.toList(),
        'playlists': _playlists.map((p) => p.toJson()).toList(),
        'favorites': _favorites.toList(),
        'playCounts': _playCounts,
      };

  /// Restores ALL music, EQ, folder, playlist, and playback settings from a Profile file.
  Future<void> importProfileMap(Map<String, dynamic> data) async {
    final zoomName = data['zoomLevel'] as String?;
    if (zoomName != null) {
      final z = SongListZoomLevel.values.where((e) => e.name == zoomName);
      if (z.isNotEmpty) {
        _zoomLevel = z.first;
        await _libraryService.saveZoomLevel(_zoomLevel);
      }
    }

    final sortName = data['sortMode'] as String?;
    if (sortName != null) {
      final s = TrackSortMode.values.where((e) => e.name == sortName);
      if (s.isNotEmpty) _sortMode = s.first;
    }

    if (data['shuffleEnabled'] is bool) {
      _shuffleEnabled = data['shuffleEnabled'] as bool;
      await _player.setShuffleModeEnabled(_shuffleEnabled);
    }

    final loopName = data['loopMode'] as String?;
    if (loopName != null) {
      final l = LoopMode.values.where((e) => e.name == loopName);
      if (l.isNotEmpty) {
        _loopMode = l.first;
        await _player.setLoopMode(_loopMode);
      }
    }
    if (data['musicDndEnabled'] is bool) {
      await setMusicDndEnabled(data['musicDndEnabled'] as bool);
    }
    await _savePlaybackPrefs();

    if (data['eqEnabled'] is bool) _eqEnabled = data['eqEnabled'] as bool;
    if (data['selectedPreset'] is String) {
      _selectedPreset = data['selectedPreset'] as String;
    }
    if (data['bandGains'] is List) {
      final raw = (data['bandGains'] as List)
          .whereType<num>()
          .map((e) => e.toDouble().clamp(_minBandDb, _maxBandDb))
          .toList();
      if (raw.length == _bandGains.length) {
        _bandGains = raw;
      }
    }
    if (data['bassLevel'] is num) {
      _bassLevel = (data['bassLevel'] as num).toDouble().clamp(-10.0, 10.0);
    }
    if (data['trebleLevel'] is num) {
      _trebleLevel = (data['trebleLevel'] as num).toDouble().clamp(-10.0, 10.0);
    }
    if (data['virtualizerLevel'] is num) {
      _virtualizerLevel =
          (data['virtualizerLevel'] as num).toDouble().clamp(0.0, 100.0);
    }
    if (data['loudnessGainDb'] is num) {
      _loudnessGainDb =
          (data['loudnessGainDb'] as num).toDouble().clamp(0.0, 10.0);
    }
    await _applyAllDspSettings();
    await _saveEqSettings();

    if (data['folders'] is List) {
      _folders = (data['folders'] as List)
          .whereType<Map>()
          .map((m) => FolderConfig.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      await _libraryService.saveFolders(_folders);
    }

    if (data['hiddenSubfolders'] is List) {
      _hiddenSubfolders = (data['hiddenSubfolders'] as List)
          .whereType<String>()
          .map(_normPath)
          .toSet();
      await _savePlaybackPrefs();
    }

    if (data['playlists'] is List) {
      _playlists = (data['playlists'] as List)
          .whereType<Map>()
          .map((m) => PlaylistModel.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      await _persistPlaylistsAndFiles();
    }

    if (data['favorites'] is List) {
      _favorites = (data['favorites'] as List).whereType<String>().toSet();
      await _libraryService.saveFavorites(_favorites);
    }

    if (data['playCounts'] is Map) {
      _playCounts = (data['playCounts'] as Map).map(
        (k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 0),
      );
      await _libraryService.savePlayCounts(_playCounts);
    }

    _invalidateLibraryCaches();
    notifyListeners();
    await _syncNativeMediaNotification();
  }

  // ==================== Poweramp Playlist Importer ====================

  Future<PowerampImportResult?> importPowerampPlaylist() async {
    await requestStoragePermissions();
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['m3u', 'm3u8', 'pls'],
      dialogTitle: 'เลือกไฟล์เพลย์ลิสต์ Poweramp (.m3u / .m3u8 / .pls)',
    );
    final filePath = picked?.path;
    if (filePath == null || filePath.isEmpty) return null;

    final result = await _libraryService.importPowerampPlaylistFile(
      playlistFilePath: filePath,
      existingLibrary: _allTracks,
      customCovers: _customCovers,
    );

    // Merge newly discovered or refreshed tag-titled tracks into library & cache
    if (result.newlyDiscoveredTracks.isNotEmpty) {
      final refreshedMap = {
        for (final t in result.newlyDiscoveredTracks) t.path: t,
      };
      final existingPaths = <String>{};
      _allTracks = _allTracks.map((t) {
        existingPaths.add(t.path);
        return refreshedMap[t.path] ?? t;
      }).toList();
      final brandNew = result.newlyDiscoveredTracks
          .where((t) => !existingPaths.contains(t.path))
          .toList();
      if (brandNew.isNotEmpty) {
        _allTracks = [...brandNew, ..._allTracks];
      }
      await _libraryService.saveCachedLibrary(_allTracks);
      _invalidateLibraryCaches();
    }

    final playlist = PlaylistModel(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: result.playlistName,
      trackPaths: result.matchedTrackPaths,
      createdAt: DateTime.now(),
    );
    _playlists = [playlist, ..._playlists];
    await _libraryService.savePlaylists(_playlists);
    notifyListeners();
    return result;
  }

  // ==================== Playback Controls ====================

  Future<String?> _resolveNotificationArtPath(Track track) async {
    if (track.customCoverPath != null &&
        await File(track.customCoverPath!).exists()) {
      return track.customCoverPath!;
    }
    if (track.cachedEmbeddedCoverPath != null &&
        await File(track.cachedEmbeddedCoverPath!).exists()) {
      return track.cachedEmbeddedCoverPath!;
    }
    if (track.embeddedCoverBytes != null &&
        track.embeddedCoverBytes!.isNotEmpty) {
      try {
        final tmpDir = await getTemporaryDirectory();
        final artDir = Directory(p.join(tmpDir.path, 'media_art'));
        if (!await artDir.exists()) {
          await artDir.create(recursive: true);
        }
        final artFile =
            File(p.join(artDir.path, 'art_${track.path.hashCode.abs()}.jpg'));
        if (!await artFile.exists()) {
          await artFile.writeAsBytes(track.embeddedCoverBytes!, flush: true);
        }
        return artFile.path;
      } catch (_) {}
    }
    return null;
  }

  Future<void> _syncNativeMediaNotification() async {
    if (!_isAndroid) return;
    final track = currentTrack;
    if (track == null) return;
    final artPath = await _resolveNotificationArtPath(track);
    final effectiveDurationMs = durationNotifier.value.inMilliseconds > 0
        ? durationNotifier.value.inMilliseconds
        : track.duration.inMilliseconds;
    final skin = _skinProvider;
    final skinTypeName = skin?.skinType.name ?? 'dark';
    int skinPrimary = 0xFF0C0D12;
    int skinSecondary = 0xFF00E5FF;
    String? skinBgPath;
    if (skin != null) {
      skinSecondary = skin.accentColor.toARGB32();
      switch (skin.skinType) {
        case AppSkinType.duoTone:
          skinPrimary = skin.duoPrimary.toARGB32();
          skinSecondary = skin.duoSecondary.toARGB32();
          break;
        case AppSkinType.cool:
          skinPrimary = 0xFF1E083E;
          break;
        case AppSkinType.clearGlass:
          skinPrimary = 0xFF0A2444;
          break;
        case AppSkinType.frosted:
          skinPrimary = 0xFF252A3C;
          break;
        case AppSkinType.customPhoto:
          skinPrimary = 0xFF121622;
          skinBgPath = skin.customBgPath;
          break;
        case AppSkinType.dark:
          skinPrimary = 0xFF0C0D12;
          break;
      }
    }

    await _audioFxBridge.updateMediaNotification(
      title: track.title,
      artist: track.artist,
      album: track.album,
      artPath: artPath,
      durationMs: effectiveDurationMs,
      positionMs: positionNotifier.value.inMilliseconds,
      isPlaying: _isPlaying,
      shuffle: _shuffleEnabled,
      skinType: skinTypeName,
      skinPrimaryColor: skinPrimary,
      skinSecondaryColor: skinSecondary,
      skinBgPath: skinBgPath,
      useCustomNotiCard: skin?.useCustomNotiCard ?? true,
    );
  }

  Future<void> _incrementPlayCount(String trackPath) async {
    _playCounts[trackPath] = (_playCounts[trackPath] ?? 0) + 1;
    await _libraryService.savePlayCounts(_playCounts);
  }

  bool _isSameQueue(List<Track> tracks) {
    if (_queue.length != tracks.length) return false;
    for (int i = 0; i < tracks.length; i++) {
      if (_queue[i].path != tracks[i].path) return false;
    }
    return true;
  }

  /// Starts playback on [_player] without blocking on just_audio's play() Future
  /// (which only resolves when playback pauses/stops/completes), guarantees
  /// volume is 1.0, retries once if ExoPlayer misses the transition, and syncs
  /// the native media notification immediately.
  Future<void> _startPlaybackAndSync(int requestId) async {
    if (requestId != _playRequestId) return;
    try {
      await _player.setVolume(1.0);
    } catch (_) {}
    if (requestId != _playRequestId) return;

    unawaited(_player.play().catchError((Object e) {
      debugPrint('Player play() error: $e');
    }));

    if (!_player.playing) {
      try {
        await _player.playerStateStream
            .firstWhere((s) => s.playing)
            .timeout(const Duration(milliseconds: 350));
      } catch (_) {
        if (requestId == _playRequestId && !_player.playing) {
          unawaited(_player.play().catchError((Object e) {
            debugPrint('Player play() retry error: $e');
          }));
        }
      }
    }

    if (requestId != _playRequestId) return;
    if (_isPlaying != _player.playing) {
      _isPlaying = _player.playing;
      notifyListeners();
    }
    unawaited(_syncNativeMediaNotification());
    _schedulePrewarmNextCompatTrack();
  }

  Future<bool> _tryPlayCompatFallback(Track track, int requestId) async {
    if (!_isAndroid) return false;
    if (_compatAttemptedPaths.contains(track.path)) return false;
    _compatAttemptedPaths.add(track.path);
    try {
      final resolved = await _audioFxBridge.resolvePlayableAudio(
        track.path,
        force: true,
      );
      if (requestId != _playRequestId || currentTrack?.path != track.path) {
        return false;
      }
      if (resolved == track.path) return false;
      _compatResolvedCache[track.path] = resolved;
      _activeDeckHasFullQueue = false;
      await _player.setVolume(1.0);
      await _player.setFilePath(resolved, initialPosition: Duration.zero);
      await _player.setSpeed(_playbackSpeed);
      if (_isAndroid) await _player.setPitch(_playbackPitch);
      await _player.setLoopMode(_loopMode);
      unawaited(_applyAllDspSettings());
      await _startPlaybackAndSync(requestId);
      if (requestId == _playRequestId && _needsHqPitch) {
        _scheduleHqPitchRender(immediate: true);
      }
      return true;
    } catch (e) {
      debugPrint('Compat fallback playback error: $e');
      return false;
    }
  }

  Future<void> playTracks(List<Track> tracks, {int startIndex = 0}) async {
    if (tracks.isEmpty) return;
    final int requestId = ++_playRequestId;
    await _cancelCrossfade();
    if (requestId != _playRequestId) return;

    final int targetIndex = startIndex.clamp(0, tracks.length - 1);
    final Track targetTrack = tracks[targetIndex];
    final bool sameQueue = _isSameQueue(tracks);
    final bool canFastSeek = _activeDeckHasFullQueue &&
        sameQueue &&
        _player.processingState != ProcessingState.idle &&
        _player.audioSources.length == tracks.length;

    _pausedByCall = false;
    _abPointA = null;
    _abPointB = null;
    _activeStemMode = null;
    _activeInstrumentalSourcePath = null;
    _activeStemOutputPath = null;
    _activeHqPitchSourcePath = null;
    _activeHqPitchSemitones = null;
    _cancelHqPitchRender();
    if (!sameQueue) {
      _queue = List<Track>.from(tracks);
      _rebuildShuffleOrder();
    }
    _currentIndex = targetIndex;
    positionNotifier.value = Duration.zero;
    unawaited(_incrementPlayCount(_queue[_currentIndex].path));
    notifyListeners();
    unawaited(_loadLyricsForCurrentTrack());

    try {
      // Proactive ALAC / quirky M4A compatibility check (<1ms for normal AAC!)
      if (_isAndroid && _isPotentiallyCompatFormat(targetTrack.path)) {
        String? cached = _compatResolvedCache[targetTrack.path];
        if (cached != null && !File(cached).existsSync()) {
          _compatResolvedCache.remove(targetTrack.path);
          cached = null;
        }
        final resolved = cached ??
            await _audioFxBridge.resolvePlayableAudio(targetTrack.path);
        if (requestId != _playRequestId) return;
        if (resolved == targetTrack.path) {
          _knownNativePlayablePaths.add(targetTrack.path);
        } else {
          _compatResolvedCache[targetTrack.path] = resolved;
          _activeDeckHasFullQueue = false;
          await _standbyPlayer.stop();
          await _player.setVolume(1.0);
          await _player.setFilePath(resolved, initialPosition: Duration.zero);
          if (requestId != _playRequestId) return;
          await _player.setSpeed(_playbackSpeed);
          await _player.setPitch(_playbackPitch);
          await _player.setLoopMode(_loopMode);
          unawaited(_applyAllDspSettings());
          await _startPlaybackAndSync(requestId);
          if (requestId == _playRequestId && _needsHqPitch) {
            _scheduleHqPitchRender(immediate: true);
          }
          return;
        }
      }
      if (canFastSeek) {
        var fastSeekSucceeded = false;
        _queueUpdateDepth++;
        try {
          await _standbyPlayer.stop();
          if (requestId != _playRequestId) return;
          await _player.setVolume(1.0);
          await _player.seek(Duration.zero, index: _currentIndex);
          fastSeekSucceeded = true;
        } catch (e) {
          debugPrint('Fast-seek failed, falling back to full queue load: $e');
          _activeDeckHasFullQueue = false;
        } finally {
          _queueUpdateDepth--;
        }
        if (requestId != _playRequestId) return;
        if (fastSeekSucceeded) {
          await _startPlaybackAndSync(requestId);
          if (requestId == _playRequestId && _needsHqPitch) {
            _scheduleHqPitchRender(immediate: true);
          }
          return;
        }
      }

      _queueUpdateDepth++;
      _activeDeckHasFullQueue = false;
      try {
        await _standbyPlayer.stop();
        if (requestId != _playRequestId) return;
        final sources =
            _queue.map((track) => AudioSource.file(track.path)).toList();

        await _player.setVolume(1.0);
        await _player.setAudioSources(
          sources,
          initialIndex: _currentIndex,
          initialPosition: Duration.zero,
        );
        if (requestId != _playRequestId) return;
        _activeDeckHasFullQueue = true;
      } finally {
        _queueUpdateDepth--;
      }

      try {
        await _player.setShuffleModeEnabled(_shuffleEnabled);
        if (_shuffleEnabled) {
          await _player.shuffle();
        }
      } catch (_) {}
      try {
        await _player.setLoopMode(_loopMode);
      } catch (_) {}
      try {
        await _player.setSpeed(_playbackSpeed);
        if (_isAndroid) {
          await _player.setPitch(_playbackPitch);
        }
      } catch (_) {}
      if (requestId != _playRequestId) return;

      unawaited(_applyAllDspSettings());
      await _startPlaybackAndSync(requestId);
      if (requestId == _playRequestId && _needsHqPitch) {
        _scheduleHqPitchRender(immediate: true);
      }
    } catch (e) {
      debugPrint('Playback error: $e');
      if (requestId == _playRequestId) {
        await _tryPlayCompatFallback(targetTrack, requestId);
      }
    }
  }

  Future<void> togglePlayPause() async {
    if (_player.playing) {
      _playRequestId++;
      await _cancelCrossfade();
      await _player.pause();
    } else {
      if (_queue.isEmpty && _allTracks.isNotEmpty) {
        await playTracks(_allTracks, startIndex: 0);
      } else if (_queue.isNotEmpty &&
          _currentIndex >= 0 &&
          _currentIndex < _queue.length &&
          _player.processingState == ProcessingState.idle) {
        await playTracks(_queue, startIndex: _currentIndex);
      } else {
        final int requestId = ++_playRequestId;
        await _startPlaybackAndSync(requestId);
      }
    }
  }

  Future<void> seek(Duration position) async {
    if (_isCrossfading) {
      await _cancelCrossfade();
    }
    await _player.seek(position);
    positionNotifier.value = position;
    await _syncNativeMediaNotification();
  }

  /// Returns the effective queue index for the next track (track BELOW in list,
  /// or a truly random track from the queue when Shuffle is ON).
  /// ALWAYS allows manual track switching even when LoopMode.one is active.
  int? get nextQueueIndex {
    if (_queue.length <= 1 || _currentIndex < 0 || _currentIndex >= _queue.length) {
      return null;
    }
    if (_shuffleEnabled) {
      if (_shuffleOrder.length != _queue.length) {
        _rebuildShuffleOrder();
      }
      final pos = _shuffleOrder.indexOf(_currentIndex);
      if (pos >= 0) {
        return _shuffleOrder[(pos + 1) % _shuffleOrder.length];
      }
    }
    return (_currentIndex + 1) % _queue.length;
  }

  /// Returns the effective queue index for the previous track (track ABOVE in list,
  /// or a truly random track from the queue when Shuffle is ON).
  /// ALWAYS allows manual track switching even when LoopMode.one is active.
  int? get previousQueueIndex {
    if (_queue.length <= 1 || _currentIndex < 0 || _currentIndex >= _queue.length) {
      return null;
    }
    if (_shuffleEnabled) {
      if (_shuffleOrder.length != _queue.length) {
        _rebuildShuffleOrder();
      }
      final pos = _shuffleOrder.indexOf(_currentIndex);
      if (pos >= 0) {
        return _shuffleOrder[(pos - 1 + _shuffleOrder.length) % _shuffleOrder.length];
      }
    }
    return (_currentIndex - 1 + _queue.length) % _queue.length;
  }

  Track? get nextTrack {
    final idx = nextQueueIndex;
    return (idx != null && idx >= 0 && idx < _queue.length) ? _queue[idx] : null;
  }

  Track? get previousTrack {
    final idx = previousQueueIndex;
    return (idx != null && idx >= 0 && idx < _queue.length) ? _queue[idx] : null;
  }

  Future<void> _jumpToQueueIndex(int targetIdx, {bool? autoPlay}) async {
    if (targetIdx < 0 || targetIdx >= _queue.length) return;
    final int requestId = ++_playRequestId;
    final bool shouldPlay = autoPlay ?? _isPlaying;
    final track = _queue[targetIdx];
    if (_activeDeckHasFullQueue &&
        !_isPotentiallyCompatFormat(track.path) &&
        _player.processingState != ProcessingState.idle) {
      await _player.setVolume(1.0);
      await _player.seek(Duration.zero, index: targetIdx);
      if (requestId != _playRequestId) return;
      positionNotifier.value = Duration.zero;
      if (shouldPlay && !_player.playing) {
        await _startPlaybackAndSync(requestId);
      } else {
        unawaited(_syncNativeMediaNotification());
      }
      return;
    }
    // Single-track / compat-checked load
    _currentIndex = targetIdx;
    _abPointA = null;
    _abPointB = null;
    _activeStemMode = null;
    _activeInstrumentalSourcePath = null;
    _activeStemOutputPath = null;
    _activeHqPitchSourcePath = null;
    _activeHqPitchSemitones = null;
    _cancelHqPitchRender();
    _preloadedTrackPath = null;
    _preloadedQueueIndex = null;
    positionNotifier.value = Duration.zero;
    unawaited(_incrementPlayCount(track.path));
    notifyListeners();
    unawaited(_loadLyricsForCurrentTrack());
    try {
      String playPath = track.path;
      if (_isAndroid && _isPotentiallyCompatFormat(track.path)) {
        String? cached = _compatResolvedCache[track.path];
        if (cached != null && !File(cached).existsSync()) {
          _compatResolvedCache.remove(track.path);
          cached = null;
        }
        playPath = cached ??
            await _audioFxBridge.resolvePlayableAudio(track.path);
        if (requestId != _playRequestId) return;
        if (playPath == track.path) {
          _knownNativePlayablePaths.add(track.path);
        } else {
          _compatResolvedCache[track.path] = playPath;
          _activeDeckHasFullQueue = false;
        }
      }
      await _player.setVolume(1.0);
      await _player.setFilePath(playPath);
      if (requestId != _playRequestId) return;
      await _player.setSpeed(_playbackSpeed);
      if (_isAndroid) {
        await _player.setPitch(_playbackPitch);
      }
      await _player.setLoopMode(LoopMode.off);
      if (requestId != _playRequestId) return;
      if (shouldPlay) {
        await _startPlaybackAndSync(requestId);
      } else {
        unawaited(_syncNativeMediaNotification());
      }
      if (requestId == _playRequestId && _needsHqPitch) {
        _scheduleHqPitchRender(immediate: true);
      }
    } catch (e) {
      debugPrint('Jump track error: $e');
      if (requestId == _playRequestId) {
        await _tryPlayCompatFallback(track, requestId);
      }
    }
  }

  Future<void> next() async {
    await _cancelCrossfade();
    final targetIdx = nextQueueIndex;
    if (targetIdx != null) {
      await _jumpToQueueIndex(targetIdx);
    } else if (_player.hasNext) {
      await _player.seekToNext();
    }
  }

  Future<void> previous({bool forceSkip = false}) async {
    await _cancelCrossfade();
    if (!forceSkip && positionNotifier.value.inSeconds > 3) {
      await _player.seek(Duration.zero);
      positionNotifier.value = Duration.zero;
      await _syncNativeMediaNotification();
      return;
    }
    final targetIdx = previousQueueIndex;
    if (targetIdx != null) {
      await _jumpToQueueIndex(targetIdx);
    } else if (_player.hasPrevious) {
      await _player.seekToPrevious();
    } else {
      await _player.seek(Duration.zero);
      positionNotifier.value = Duration.zero;
      await _syncNativeMediaNotification();
    }
  }

  Future<void> toggleShuffle() async {
    _shuffleEnabled = !_shuffleEnabled;
    if (_shuffleEnabled) {
      _rebuildShuffleOrder();
      await _player.shuffle();
    }
    await _player.setShuffleModeEnabled(_shuffleEnabled);
    await _savePlaybackPrefs();
    notifyListeners();
    await _syncNativeMediaNotification();
  }

  Future<void> cycleLoopMode() async {
    switch (_loopMode) {
      case LoopMode.off:
        _loopMode = LoopMode.all;
        break;
      case LoopMode.all:
        _loopMode = LoopMode.one;
        break;
      case LoopMode.one:
        _loopMode = LoopMode.off;
        break;
    }
    await _player.setLoopMode(_loopMode);
    await _savePlaybackPrefs();
    notifyListeners();
  }

  // ==================== Cover Art Editor ====================

  Future<bool> changeTrackCover(Track track) async {
    String? pickedPath;

    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      final XFile? image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 92,
      );
      pickedPath = image?.path;
    } else {
      final picked = await FilePicker.pickFile(
        type: FileType.image,
        dialogTitle: 'เลือกรูปปกเพลงใหม่',
      );
      pickedPath = picked?.path;
    }

    if (pickedPath == null || pickedPath.isEmpty) return false;

    await ensureFileWritePermission();
    final coverResult = await _libraryService.saveCustomCoverForTrack(
      trackPath: track.path,
      sourceImagePath: pickedPath,
      embedIntoAudioFile: true,
    );

    _customCovers[track.path] = coverResult.path;
    await _libraryService.saveCustomCovers(_customCovers);

    _updateTrackInLists(
      track.path,
      (t) => t.copyWith(customCoverPath: coverResult.path),
    );
    await _libraryService.saveCachedLibrary(_allTracks);
    notifyListeners();
    if (currentTrack?.path == track.path) {
      await _syncNativeMediaNotification();
    }
    return true;
  }

  /// Downloads an HD cover selected from online search and embeds it into [track].
  Future<bool> applyOnlineCoverForTrack(Track track, String hdUrl) async {
    final bytes = await _onlineCoverService.downloadImageBytes(hdUrl);
    if (bytes == null || bytes.isEmpty) return false;

    await ensureFileWritePermission();
    final coverResult = await _libraryService.saveCustomCoverBytesForTrack(
      trackPath: track.path,
      bytes: bytes,
      extension: '.jpg',
      embedIntoAudioFile: true,
    );

    _customCovers[track.path] = coverResult.path;
    await _libraryService.saveCustomCovers(_customCovers);

    _updateTrackInLists(
      track.path,
      (t) => t.copyWith(customCoverPath: coverResult.path),
    );
    await _libraryService.saveCachedLibrary(_allTracks);
    notifyListeners();
    if (currentTrack?.path == track.path) {
      await _syncNativeMediaNotification();
    }
    return true;
  }

  Future<void> resetTrackCover(Track track) async {
    final oldPath = _customCovers.remove(track.path);
    if (oldPath != null) {
      try {
        final f = File(oldPath);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    await _libraryService.saveCustomCovers(_customCovers);

    _updateTrackInLists(
      track.path,
      (t) => t.copyWith(clearCustomCover: true),
    );
    notifyListeners();
  }

  void _updateTrackInLists(String trackPath, Track Function(Track) updater) {
    _allTracks = _allTracks
        .map((t) => t.path == trackPath ? updater(t) : t)
        .toList();
    _queue = _queue
        .map((t) => t.path == trackPath ? updater(t) : t)
        .toList();
    _invalidateLibraryCaches();
  }

  // ==================== Equalizer, Bass & Treble ====================

  Future<void> setEqEnabled(bool enabled) async {
    _eqEnabled = enabled;
    await _applyAllDspSettings();
    await _saveEqSettings();
    notifyListeners();
  }

  Future<void> setBandGain(int index, double gainDb) async {
    if (index < 0 || index >= _bandGains.length) return;
    _bandGains = List<double>.from(_bandGains);
    _bandGains[index] = gainDb.clamp(_minBandDb, _maxBandDb);
    _selectedPreset = 'Custom';
    await _applyAllDspSettings();
    await _saveEqSettings();
    notifyListeners();
  }

  Future<void> setBassLevel(double value) async {
    _bassLevel = value.clamp(-10.0, 10.0);
    _selectedPreset = 'Custom';
    await _applyAllDspSettings();
    await _saveEqSettings();
    notifyListeners();
  }

  Future<void> setTrebleLevel(double value) async {
    _trebleLevel = value.clamp(-10.0, 10.0);
    _selectedPreset = 'Custom';
    await _applyAllDspSettings();
    await _saveEqSettings();
    notifyListeners();
  }

  Future<void> setVirtualizerLevel(double value) async {
    _virtualizerLevel = value.clamp(0.0, 100.0);
    await _applyAllDspSettings();
    await _saveEqSettings();
    notifyListeners();
  }

  Future<void> setLoudnessGainDb(double value) async {
    _loudnessGainDb = value.clamp(0.0, 10.0);
    await _applyAllDspSettings();
    await _saveEqSettings();
    notifyListeners();
  }

  Future<void> applyPreset(EqPreset preset) async {
    _selectedPreset = preset.name;
    _bandGains = List<double>.generate(
      _bandGains.length,
      (i) => i < preset.gains.length
          ? preset.gains[i].clamp(_minBandDb, _maxBandDb)
          : 0.0,
    );
    _bassLevel = preset.bass;
    _trebleLevel = preset.treble;
    await _applyAllDspSettings();
    await _saveEqSettings();
    notifyListeners();
  }

  Future<void> resetEq() async {
    _virtualizerLevel = 0.0;
    _loudnessGainDb = 0.0;
    await applyPreset(EqPreset.defaults.first);
  }

  // ==================== Playlists & Favorites ====================

  bool isFavorite(String trackPath) => _favorites.contains(trackPath);

  Future<void> toggleFavorite(String trackPath) async {
    if (_favorites.contains(trackPath)) {
      _favorites.remove(trackPath);
    } else {
      _favorites.add(trackPath);
    }
    await _libraryService.saveFavorites(_favorites);
    _cachedFavorites = null;
    notifyListeners();
  }

  Future<void> _persistPlaylistsAndFiles() async {
    await _libraryService.savePlaylists(_playlists);
    await _libraryService.syncPlaylistsToM3u8Files(_playlists, _allTracks);
  }

  /// Exports a playlist as a .m3u8 file to any folder chosen by the user.
  Future<bool> exportPlaylistToFile(PlaylistModel playlist) async {
    final content = _libraryService.buildM3u8Content(playlist, _allTracks);
    final bytes = Uint8List.fromList(utf8.encode(content));
    final safeName =
        playlist.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    final fileName = '${safeName.isEmpty ? 'playlist' : safeName}.m3u8';
    final uri = await FilePicker.saveFile(
      dialogTitle: 'บันทึกเพลย์ลิสต์เป็นไฟล์ .m3u8',
      fileName: fileName,
      bytes: bytes,
      mimeType: 'audio/x-mpegurl',
    );
    return uri != null;
  }

  Future<PlaylistModel> createPlaylist(String name) async {
    final playlist = PlaylistModel(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: name.trim(),
      trackPaths: [],
      createdAt: DateTime.now(),
    );
    _playlists = [..._playlists, playlist];
    await _persistPlaylistsAndFiles();
    notifyListeners();
    return playlist;
  }

  Future<void> renamePlaylist(String playlistId, String newName) async {
    _playlists = _playlists
        .map((p) => p.id == playlistId ? p.copyWith(name: newName.trim()) : p)
        .toList();
    await _persistPlaylistsAndFiles();
    notifyListeners();
  }

  Future<void> deletePlaylist(String playlistId) async {
    _playlists = _playlists.where((p) => p.id != playlistId).toList();
    await _persistPlaylistsAndFiles();
    notifyListeners();
  }

  Future<void> addTrackToPlaylist(String playlistId, String trackPath) async {
    await addTracksToPlaylist(playlistId, [trackPath]);
  }

  Future<int> addTracksToPlaylist(
      String playlistId, Iterable<String> trackPaths) async {
    int addedCount = 0;
    _playlists = _playlists.map((p) {
      if (p.id != playlistId) return p;
      final existing = p.trackPaths.toSet();
      final toAdd = <String>[];
      for (final tp in trackPaths) {
        if (existing.add(tp)) {
          toAdd.add(tp);
        }
      }
      addedCount = toAdd.length;
      if (toAdd.isEmpty) return p;
      return p.copyWith(trackPaths: [...p.trackPaths, ...toAdd]);
    }).toList();
    if (addedCount > 0) {
      await _persistPlaylistsAndFiles();
      notifyListeners();
    }
    return addedCount;
  }

  Future<void> removeTrackFromPlaylist(
      String playlistId, String trackPath) async {
    await removeTracksFromPlaylist(playlistId, {trackPath});
  }

  Future<void> removeTracksFromPlaylist(
      String playlistId, Set<String> trackPaths) async {
    if (trackPaths.isEmpty) return;
    _playlists = _playlists.map((p) {
      if (p.id != playlistId) return p;
      return p.copyWith(
        trackPaths:
            p.trackPaths.where((tp) => !trackPaths.contains(tp)).toList(),
      );
    }).toList();
    await _persistPlaylistsAndFiles();
    notifyListeners();
  }

  Future<void> reorderPlaylist(
      String playlistId, int oldIndex, int newIndex) async {
    _playlists = _playlists.map((p) {
      if (p.id != playlistId) return p;
      final list = List<String>.from(p.trackPaths);
      final item = list.removeAt(oldIndex);
      list.insert(newIndex.clamp(0, list.length), item);
      return p.copyWith(trackPaths: list);
    }).toList();
    await _persistPlaylistsAndFiles();
    notifyListeners();
  }

  List<Track> tracksForPlaylist(PlaylistModel playlist) {
    final trackMap = {for (final t in _allTracks) t.path: t};
    return playlist.trackPaths
        .map((path) => trackMap[path])
        .whereType<Track>()
        .toList();
  }

  @override
  void dispose() {
    _xfadeTimer?.cancel();
    _sleepTimer?.cancel();
    _skinNotifDebounce?.cancel();
    _skinProvider?.removeListener(_onSkinChanged);
    _posSub?.cancel();
    _durSub?.cancel();
    _stateSub?.cancel();
    _indexSub?.cancel();
    _sessionSub?.cancel();
    positionNotifier.dispose();
    durationNotifier.dispose();
    scanProgressNotifier.dispose();
    sleepTimerRemainingNotifier.dispose();
    _audioFxBridge.release();
    _deckA.dispose();
    _deckB.dispose();
    super.dispose();
  }
}
