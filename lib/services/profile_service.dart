import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../providers/music_provider.dart';
import '../providers/skin_provider.dart';

/// Exports and restores a complete Voxen settings profile (.json)
/// containing Skin, Dual-Tone colors, EQ/DSP, Folders, Playlists, Favorites,
/// Zoom level, Sort mode, Shuffle, and Repeat settings.
class ProfileService {
  static const int profileSchemaVersion = 1;

  static Future<bool> exportProfileToFile({
    required SkinProvider skin,
    required MusicProvider music,
  }) async {
    final now = DateTime.now();
    final dateTag =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';

    final payload = {
      'app': 'Voxen MusicPlayer-Hires',
      'schemaVersion': profileSchemaVersion,
      'exportedAt': now.toIso8601String(),
      'skin': skin.exportProfileMap(),
      'music': music.exportProfileMap(),
    };

    const encoder = JsonEncoder.withIndent('  ');
    final bytes = Uint8List.fromList(utf8.encode(encoder.convert(payload)));

    final savedUri = await FilePicker.saveFile(
      dialogTitle: 'บันทึกโปรไฟล์การตั้งค่า Voxen (.json)',
      fileName: 'voxen_profile_$dateTag.json',
      bytes: bytes,
      mimeType: 'application/json',
    );
    return savedUri != null;
  }

  static Future<({bool ok, String message})> importProfileFromFile({
    required SkinProvider skin,
    required MusicProvider music,
  }) async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['json'],
      dialogTitle: 'เลือกไฟล์โปรไฟล์การตั้งค่า Voxen (.json)',
    );
    final filePath = picked?.path;
    if (filePath == null || filePath.isEmpty) {
      return (ok: false, message: '');
    }

    try {
      final raw = await File(filePath).readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return (ok: false, message: 'ไฟล์โปรไฟล์ไม่ถูกต้อง');
      }

      final skinMap = decoded['skin'];
      final musicMap = decoded['music'];
      if (skinMap is! Map && musicMap is! Map) {
        return (ok: false, message: 'ไม่พบข้อมูลการตั้งค่า Voxen ในไฟล์นี้');
      }

      if (skinMap is Map) {
        await skin.importProfileMap(Map<String, dynamic>.from(skinMap));
      }
      if (musicMap is Map) {
        await music.importProfileMap(Map<String, dynamic>.from(musicMap));
      }

      return (
        ok: true,
        message: 'คืนค่าโปรไฟล์การตั้งค่าทั้งหมดเรียบร้อยแล้ว!'
      );
    } catch (_) {
      return (ok: false, message: 'อ่านไฟล์โปรไฟล์ไม่สำเร็จ');
    }
  }
}

