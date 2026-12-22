import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class UpdateCheckResult {
  final bool isNewer;
  final String? remoteVersionTag;
  final String? releaseNotes;
  final String? downloadUrl;
  final DateTime? remoteLastModified;
  final int remoteSizeBytes;
  final String installedVersion;
  final DateTime? installedUpdateTime;
  final int installedSizeBytes;
  final String? errorMessage;

  const UpdateCheckResult({
    required this.isNewer,
    this.remoteVersionTag,
    this.releaseNotes,
    this.downloadUrl,
    this.remoteLastModified,
    this.remoteSizeBytes = 0,
    this.installedVersion = '1.2.0',
    this.installedUpdateTime,
    this.installedSizeBytes = 0,
    this.errorMessage,
  });

  bool get hasError => errorMessage != null;
}

class AppUpdateService {
  static const MethodChannel _channel = MethodChannel('com.sonicflow.audio_fx');

  static const String githubOwner = 'naginee44-arch';
  static const String githubRepo = 'Voxen-MusicPlayer-Hires';
  static const String apkAssetName = 'Voxen-MusicPlayer-Hires.apk';

  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest';
  static const String directLatestApkUrl =
      'https://github.com/$githubOwner/$githubRepo/releases/latest/download/$apkAssetName';

  bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  Future<Map<String, dynamic>> getInstalledApkInfo() async {
    if (!_isAndroid) return const {};
    try {
      final raw = await _channel.invokeMethod<dynamic>('getInstalledApkInfo');
      if (raw is Map) {
        return Map<String, dynamic>.from(raw);
      }
    } catch (_) {}
    return const {};
  }

  /// Compares two semver strings like "v1.2.0" vs "1.1.0".
  /// Returns >0 if [remote] is newer than [installed], 0 if equal, <0 if older.
  int _compareSemver(String? remote, String installed) {
    if (remote == null || remote.trim().isEmpty) return 0;
    List<int> parse(String s) {
      final cleaned = s.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first;
      return cleaned
          .split('.')
          .map((part) => int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
          .toList();
    }

    final r = parse(remote);
    final l = parse(installed);
    final len = r.length > l.length ? r.length : l.length;
    for (int i = 0; i < len; i++) {
      final rv = i < r.length ? r[i] : 0;
      final lv = i < l.length ? l[i] : 0;
      if (rv != lv) return rv.compareTo(lv);
    }
    return 0;
  }

  /// Checks GitHub Releases for the latest APK.
  /// Automatically falls back to a direct HEAD request if GitHub API rate-limits.
  Future<UpdateCheckResult> checkForUpdate() async {
    final installed = await getInstalledApkInfo();
    final installedVersion = (installed['versionName'] as String?) ?? '1.2.0';
    final installedUpdateMs = (installed['lastUpdateTimeMs'] as num?)?.toInt() ?? 0;
    final installedSize = (installed['apkSizeBytes'] as num?)?.toInt() ?? 0;
    final installedTime = installedUpdateMs > 0
        ? DateTime.fromMillisecondsSinceEpoch(installedUpdateMs)
        : null;

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(latestReleaseApiUrl));
      req.followRedirects = true;
      req.headers.set(HttpHeaders.userAgentHeader, 'Voxen-MusicPlayer-Hires');
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      req.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      final res = await req.close().timeout(const Duration(seconds: 15));

      if (res.statusCode == HttpStatus.forbidden) {
        // GitHub unauthenticated API rate limit -> fallback to direct release HEAD check
        await res.drain<void>();
        return await _checkViaDirectHead(
          client: client,
          installedVersion: installedVersion,
          installedUpdateMs: installedUpdateMs,
          installedTime: installedTime,
          installedSize: installedSize,
        );
      }

      if (res.statusCode == HttpStatus.notFound) {
        await res.drain<void>();
        return UpdateCheckResult(
          isNewer: false,
          installedVersion: installedVersion,
          installedUpdateTime: installedTime,
          installedSizeBytes: installedSize,
          errorMessage: 'ยังไม่พบไฟล์ Release บน GitHub',
        );
      }

      if (res.statusCode != HttpStatus.ok) {
        await res.drain<void>();
        return UpdateCheckResult(
          isNewer: false,
          installedVersion: installedVersion,
          installedUpdateTime: installedTime,
          installedSizeBytes: installedSize,
          errorMessage: 'เชื่อมต่อ GitHub ไม่สำเร็จ (HTTP ${res.statusCode})',
        );
      }

      final bodyText = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(bodyText);
      if (decoded is! Map<String, dynamic>) {
        return UpdateCheckResult(
          isNewer: false,
          installedVersion: installedVersion,
          installedUpdateTime: installedTime,
          installedSizeBytes: installedSize,
          errorMessage: 'ข้อมูล Release จาก GitHub ไม่ถูกต้อง',
        );
      }

      final tagName = (decoded['tag_name'] as String?)?.trim();
      final releaseNotes = (decoded['body'] as String?)?.trim();
      final publishedStr = decoded['published_at'] as String?;
      DateTime? remoteLastModified =
          publishedStr != null ? DateTime.tryParse(publishedStr)?.toLocal() : null;

      String? downloadUrl;
      int remoteSize = 0;

      final assets = decoded['assets'];
      if (assets is List) {
        Map<String, dynamic>? chosen;
        for (final item in assets) {
          if (item is Map) {
            final map = Map<String, dynamic>.from(item);
            final name = (map['name'] as String?) ?? '';
            if (name.toLowerCase() == apkAssetName.toLowerCase()) {
              chosen = map;
              break;
            }
            if (chosen == null && name.toLowerCase().endsWith('.apk')) {
              chosen = map;
            }
          }
        }
        if (chosen != null) {
          downloadUrl = chosen['browser_download_url'] as String?;
          remoteSize = (chosen['size'] as num?)?.toInt() ?? 0;
          final assetUpdated = chosen['updated_at'] as String?;
          if (assetUpdated != null) {
            final parsed = DateTime.tryParse(assetUpdated)?.toLocal();
            if (parsed != null) remoteLastModified = parsed;
          }
        }
      }

      if (downloadUrl == null || downloadUrl.isEmpty) {
        return UpdateCheckResult(
          isNewer: false,
          remoteVersionTag: tagName,
          installedVersion: installedVersion,
          installedUpdateTime: installedTime,
          installedSizeBytes: installedSize,
          errorMessage: 'ไม่พบไฟล์ .apk ใน GitHub Release ล่าสุด',
        );
      }

      bool isNewer = false;
      final semverCmp = _compareSemver(tagName, installedVersion);
      if (semverCmp > 0) {
        isNewer = true;
      } else if (remoteSize > 0 && installedSize > 0 && remoteSize == installedSize) {
        isNewer = false;
      } else if (remoteSize > 0 && installedSize > 0) {
        if (remoteLastModified != null && installedUpdateMs > 0) {
          isNewer = remoteLastModified.millisecondsSinceEpoch >=
              installedUpdateMs - 300000;
        } else {
          isNewer = true;
        }
      } else if (remoteLastModified != null && installedUpdateMs > 0) {
        isNewer = remoteLastModified.millisecondsSinceEpoch > installedUpdateMs;
      }

      return UpdateCheckResult(
        isNewer: isNewer,
        remoteVersionTag: tagName,
        releaseNotes: releaseNotes,
        downloadUrl: downloadUrl,
        remoteLastModified: remoteLastModified,
        remoteSizeBytes: remoteSize,
        installedVersion: installedVersion,
        installedUpdateTime: installedTime,
        installedSizeBytes: installedSize,
      );
    } catch (_) {
      return UpdateCheckResult(
        isNewer: false,
        installedVersion: installedVersion,
        installedUpdateTime: installedTime,
        installedSizeBytes: installedSize,
        errorMessage: 'ไม่สามารถตรวจสอบอัปเดตได้ กรุณาเช็คอินเทอร์เน็ต',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<UpdateCheckResult> _checkViaDirectHead({
    required HttpClient client,
    required String installedVersion,
    required int installedUpdateMs,
    required DateTime? installedTime,
    required int installedSize,
  }) async {
    try {
      final request = await client.headUrl(Uri.parse(directLatestApkUrl));
      request.followRedirects = true;
      request.maxRedirects = 8;
      request.headers.set(HttpHeaders.userAgentHeader, 'Voxen-MusicPlayer-Hires');
      final response = await request.close().timeout(const Duration(seconds: 15));
      await response.drain<void>();

      if (response.statusCode != HttpStatus.ok) {
        return UpdateCheckResult(
          isNewer: false,
          installedVersion: installedVersion,
          installedUpdateTime: installedTime,
          installedSizeBytes: installedSize,
          errorMessage: 'เชื่อมต่อ GitHub Release ไม่สำเร็จ (HTTP ${response.statusCode})',
        );
      }

      final remoteSize = response.contentLength > 0 ? response.contentLength : 0;
      DateTime? remoteLastModified;
      final lmHeader = response.headers.value(HttpHeaders.lastModifiedHeader);
      if (lmHeader != null && lmHeader.isNotEmpty) {
        try {
          remoteLastModified = HttpDate.parse(lmHeader).toLocal();
        } catch (_) {}
      }

      bool isNewer = false;
      if (remoteSize > 0 && installedSize > 0) {
        if (remoteSize == installedSize) {
          isNewer = false;
        } else if (remoteLastModified != null && installedUpdateMs > 0) {
          isNewer = remoteLastModified.millisecondsSinceEpoch >=
              installedUpdateMs - 300000;
        } else {
          isNewer = true;
        }
      } else if (remoteLastModified != null && installedUpdateMs > 0) {
        isNewer = remoteLastModified.millisecondsSinceEpoch > installedUpdateMs;
      }

      return UpdateCheckResult(
        isNewer: isNewer,
        downloadUrl: directLatestApkUrl,
        remoteLastModified: remoteLastModified,
        remoteSizeBytes: remoteSize,
        installedVersion: installedVersion,
        installedUpdateTime: installedTime,
        installedSizeBytes: installedSize,
      );
    } catch (_) {
      return UpdateCheckResult(
        isNewer: false,
        installedVersion: installedVersion,
        installedUpdateTime: installedTime,
        installedSizeBytes: installedSize,
        errorMessage: 'ไม่สามารถตรวจสอบอัปเดตได้ กรุณาเช็คอินเทอร์เน็ต',
      );
    }
  }

  /// Downloads the APK from GitHub Releases to cache and returns the local file path.
  Future<String> downloadApk({
    required void Function(int receivedBytes, int totalBytes) onProgress,
    String? downloadUrl,
    int fallbackTotalBytes = 0,
  }) async {
    final cacheDir = await getTemporaryDirectory();
    final apkPath = p.join(cacheDir.path, 'voxen_update.apk');
    final apkFile = File(apkPath);
    if (await apkFile.exists()) {
      await apkFile.delete();
    }

    final url = (downloadUrl != null && downloadUrl.isNotEmpty)
        ? downloadUrl
        : directLatestApkUrl;

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    IOSink? sink;
    try {
      final request = await client.getUrl(Uri.parse(url));
      request.followRedirects = true;
      request.maxRedirects = 8;
      request.headers.set(HttpHeaders.userAgentHeader, 'Voxen-MusicPlayer-Hires');
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      final response = await request.close();

      if (response.statusCode != HttpStatus.ok) {
        throw Exception('ดาวน์โหลดไม่สำเร็จ (HTTP ${response.statusCode})');
      }

      final totalBytes = response.contentLength > 0
          ? response.contentLength
          : fallbackTotalBytes;
      sink = apkFile.openWrite();

      int received = 0;
      var lastEmit = DateTime.fromMillisecondsSinceEpoch(0);
      bool checkedHeader = false;

      await for (final chunk in response) {
        if (!checkedHeader && chunk.length >= 2) {
          checkedHeader = true;
          // Every valid APK (ZIP) must start with 'PK' (0x50, 0x4B)
          if (chunk[0] != 0x50 || chunk[1] != 0x4B) {
            throw Exception('ไฟล์จาก GitHub Release ไม่ใช่ไฟล์ APK ที่ถูกต้อง');
          }
        }
        sink.add(chunk);
        received += chunk.length;
        final now = DateTime.now();
        if (now.difference(lastEmit).inMilliseconds >= 80 ||
            (totalBytes > 0 && received >= totalBytes)) {
          lastEmit = now;
          onProgress(received, totalBytes);
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;
      onProgress(received, totalBytes > 0 ? totalBytes : received);
      return apkPath;
    } catch (e) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (await apkFile.exists()) await apkFile.delete();
      } catch (_) {}
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  /// Launches the native Android Package Installer for [apkPath].
  /// Returns: 'INSTALLING', 'NEED_PERMISSION', or an error string.
  Future<String> installApk(String apkPath) async {
    if (!_isAndroid) return 'UNSUPPORTED';
    try {
      final res = await _channel.invokeMethod<String>('installApk', {
        'filePath': apkPath,
      });
      return res ?? 'ERROR';
    } catch (e) {
      return 'ERROR:$e';
    }
  }
}
