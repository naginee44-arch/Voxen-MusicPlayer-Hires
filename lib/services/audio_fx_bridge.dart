import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Native Android bridge for:
/// 1) Hardware BassBoost & Virtualizer audio effects
/// 2) Native MediaSessionCompat + MediaStyle Lock Screen & Status Bar controls
/// 3) Move-to-background without destroying Activity
class AudioFxBridge {
  static const MethodChannel _channel = MethodChannel('com.sonicflow.audio_fx');

  bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  void setMediaActionHandler(
    void Function(String action, int? seekMs) handler, {
    void Function(String deviceName)? onAudioDeviceChanged,
    void Function(int percent)? onStemProgress,
    void Function(int percent)? onPitchProgress,
  }) {
    if (!_isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onMediaAction') {
        final args = call.arguments as Map<dynamic, dynamic>?;
        final action = args?['action'] as String?;
        final seekMs = (args?['seekMs'] as num?)?.toInt();
        if (action != null) {
          handler(action, seekMs);
        }
      } else if (call.method == 'onAudioDeviceChanged') {
        final name = call.arguments as String?;
        if (name != null && name.isNotEmpty) {
          onAudioDeviceChanged?.call(name);
        }
      } else if (call.method == 'onStemProgress') {
        final pct = (call.arguments as num?)?.toInt();
        if (pct != null) {
          onStemProgress?.call(pct);
        }
      } else if (call.method == 'onPitchProgress') {
        final pct = (call.arguments as num?)?.toInt();
        if (pct != null) {
          onPitchProgress?.call(pct);
        }
      }
    });
  }

  Future<void> initEffects(int sessionId) async {
    if (!_isAndroid || sessionId <= 0) return;
    try {
      await _channel.invokeMethod('initEffects', {'sessionId': sessionId});
    } catch (_) {}
  }

  /// [strength] ranges from 0 to 1000.
  Future<void> setBassBoost({required int strength, required bool enabled}) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('setBassBoost', {
        'strength': strength.clamp(0, 1000),
        'enabled': enabled,
      });
    } catch (_) {}
  }

  /// [strength] ranges from 0 to 1000.
  Future<void> setVirtualizer({required int strength, required bool enabled}) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('setVirtualizer', {
        'strength': strength.clamp(0, 1000),
        'enabled': enabled,
      });
    } catch (_) {}
  }

  /// [preset]: 1=SmallRoom, 2=MediumRoom, 3=LargeRoom, 4=MediumHall, 5=LargeHall, 6=Plate
  Future<void> setReverb({required bool enabled, required int preset}) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('setReverb', {
        'enabled': enabled,
        'preset': preset.clamp(1, 6),
      });
    } catch (_) {}
  }

  /// [strength] ranges from 0.0 to 1.0 (Android 9+ DynamicsProcessing MBC + Limiter).
  Future<void> setCompressor({required bool enabled, required double strength}) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('setCompressor', {
        'enabled': enabled,
        'strength': strength.clamp(0.0, 1.0),
      });
    } catch (_) {}
  }

  /// [mode]: 0=Off, 1=Mute Bass, 2=Reduce Vocals, 3=Vocal Focus
  Future<void> setMuteMode(int mode) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('setMuteMode', {'mode': mode.clamp(0, 3)});
    } catch (_) {}
  }

  /// Enables/disables Music Do-Not-Disturb mode (silences notifications & ringtone
  /// audio with zero ducking, preserving vibrate if ringer was on).
  /// Returns 'OK', 'NEED_PERMISSION', or 'ERROR:...'.
  Future<String> setMusicDndMode(
    bool enabled, {
    bool openSettings = true,
  }) async {
    if (!_isAndroid) return 'OK';
    try {
      final res = await _channel.invokeMethod<String>('setMusicDndMode', {
        'enabled': enabled,
        'openSettings': openSettings,
      });
      return res ?? 'OK';
    } catch (e) {
      return 'ERROR:$e';
    }
  }

  /// Processes the audio file natively into an isolated stem WAV file:
  /// [mode]: 'fast_no_vocals', 'ultra_no_vocals', 'fast_no_music', 'ultra_no_music'
  Future<String?> processStemSeparation(
    String filePath, {
    String mode = 'fast_no_vocals',
  }) async {
    if (!_isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('processVocalRemoval', {
        'filePath': filePath,
        'mode': mode,
      });
    } catch (_) {
      return null;
    }
  }

  /// Processes the audio file with Studio-Grade Phase-Locked Vocoder Pitch Shifting
  /// so extreme pitch shifts (+4..+12 or -4..-12 semitones) stay clean and musical.
  Future<String?> processHqPitch(
    String filePath, {
    required double semitones,
  }) async {
    if (!_isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('processHqPitch', {
        'filePath': filePath,
        'semitones': semitones,
      });
    } catch (_) {
      return null;
    }
  }

  Future<void> cancelHqPitch() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('cancelHqPitch');
    } catch (_) {}
  }

  /// Resolves ALAC / non-standard M4A files to a cached playable lossless WAV
  /// when Android's ExoPlayer lacks a working decoder or outputs silence.
  /// Returns [filePath] unchanged in <3ms for standard playable files.
  Future<String> resolvePlayableAudio(
    String filePath, {
    bool force = false,
  }) async {
    if (!_isAndroid) return filePath;
    try {
      final res = await _channel.invokeMethod<String>('resolvePlayableAudio', {
        'filePath': filePath,
        'force': force,
      });
      if (res != null && res.isNotEmpty) return res;
    } catch (_) {}
    return filePath;
  }

  /// Silently pre-decodes an upcoming ALAC .m4a in the background at lowest priority.
  Future<String> prewarmPlayableAudio(String filePath) async {
    if (!_isAndroid) return filePath;
    try {
      final res = await _channel.invokeMethod<String>('prewarmPlayableAudio', {
        'filePath': filePath,
      });
      if (res != null && res.isNotEmpty) return res;
    } catch (_) {}
    return filePath;
  }

  /// Updates the native Android Status Bar, Lock Screen & Home Widget player.
  Future<void> updateMediaNotification({
    required String title,
    required String artist,
    required String album,
    String? artPath,
    required int durationMs,
    required int positionMs,
    required bool isPlaying,
    required bool shuffle,
    String skinType = 'dark',
    int skinPrimaryColor = 0xFF0C0D12,
    int skinSecondaryColor = 0xFF00E5FF,
    String? skinBgPath,
    bool useCustomNotiCard = true,
  }) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('updateMediaNotification', {
        'title': title,
        'artist': artist,
        'album': album,
        'artPath': artPath,
        'durationMs': durationMs,
        'positionMs': positionMs,
        'isPlaying': isPlaying,
        'shuffle': shuffle,
        'skinType': skinType,
        'skinPrimaryColor': skinPrimaryColor,
        'skinSecondaryColor': skinSecondaryColor,
        'skinBgPath': skinBgPath,
        'useCustomNotiCard': useCustomNotiCard,
      });
    } catch (_) {}
  }

  Future<String> getActiveAudioDeviceName() async {
    if (!_isAndroid) return 'ลำโพงเครื่อง';
    try {
      final res =
          await _channel.invokeMethod<String>('getActiveAudioDeviceName');
      if (res != null && res.isNotEmpty) return res;
    } catch (_) {}
    return 'ลำโพงเครื่อง';
  }

  Future<bool> shareAudioFile(String filePath, String title) async {
    if (!_isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>('shareAudioFile', {
        'filePath': filePath,
        'title': title,
      });
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Returns 'OK', 'NEED_PERMISSION', or error string.
  Future<String> setAsRingtone(String filePath, String title) async {
    if (!_isAndroid) return 'UNSUPPORTED';
    try {
      final res = await _channel.invokeMethod<String>('setAsRingtone', {
        'filePath': filePath,
        'title': title,
      });
      return res ?? 'ERROR';
    } catch (e) {
      return 'ERROR:$e';
    }
  }

  Future<void> stopMediaNotification() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('stopMediaNotification');
    } catch (_) {}
  }

  Future<void> release() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('releaseEffects');
    } catch (_) {}
  }

  Future<void> moveToBackground() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod('moveToBackground');
    } catch (_) {}
  }
}
