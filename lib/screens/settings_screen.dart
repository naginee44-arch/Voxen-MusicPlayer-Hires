import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../providers/music_provider.dart';
import '../providers/skin_provider.dart';
import '../services/profile_service.dart';
import '../theme/app_theme.dart';
import '../widgets/dnd_status_badge.dart';
import '../widgets/playback_tools_sheet.dart';
import '../widgets/skin_scaffold.dart';
import '../widgets/update_dialog.dart';
import 'equalizer_screen.dart';
import 'skin_settings_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  String _skinName(AppSkinType type) {
    switch (type) {
      case AppSkinType.dark:
        return 'มืดสนิท (Dark Audiophile)';
      case AppSkinType.cool:
        return 'นีออนคูล (Cyberpunk Glow)';
      case AppSkinType.clearGlass:
        return 'กระจกใส (Clear Glass)';
      case AppSkinType.frosted:
        return 'กระจกฝ้า (Frosted Blur)';
      case AppSkinType.customPhoto:
        return 'รูปพื้นหลังเอง (Custom Photo)';
      case AppSkinType.duoTone:
        return '2 สีหุ่นยนต์ (Mecha Duo-Tone)';
    }
  }

  String _zoomLabel(SongListZoomLevel level) {
    switch (level) {
      case SongListZoomLevel.textGrid2:
        return 'เล็กสุด (2 คอลัมน์ ข้อความ)';
      case SongListZoomLevel.textList1:
        return 'ข้อความ (1 คอลัมน์)';
      case SongListZoomLevel.compactList:
        return 'รายการรูปเล็ก';
      case SongListZoomLevel.normalList:
        return 'รายการรูปกลาง';
      case SongListZoomLevel.largeList:
        return 'รายการรูปใหญ่';
      case SongListZoomLevel.grid3:
        return 'ตารางปก 3 แถว';
      case SongListZoomLevel.grid2:
        return 'ตารางปกใหญ่ 2 แถว';
    }
  }

  String _sortLabel(TrackSortMode mode) {
    switch (mode) {
      case TrackSortMode.recentlyAdded:
        return 'เพิ่มมาใหม่ล่าสุด';
      case TrackSortMode.title:
        return 'ชื่อเพลง (A-Z)';
      case TrackSortMode.artist:
        return 'ศิลปิน';
      case TrackSortMode.album:
        return 'อัลบั้ม';
    }
  }

  String _loopLabel(LoopMode mode) {
    switch (mode) {
      case LoopMode.off:
        return 'ปิดการเล่นซ้ำ';
      case LoopMode.all:
        return 'เล่นซ้ำทั้งหมดในคิว';
      case LoopMode.one:
        return 'เล่นซ้ำเพลงเดียว';
    }
  }

  @override
  Widget build(BuildContext context) {
    final music = context.watch<MusicProvider>();
    final skin = context.watch<SkinProvider>();
    final accent = skin.accentColor;

    return SkinBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: const Text('ตั้งค่าทั้งหมด'),
          actions: const [DndStatusBadge(showLabel: true), SizedBox(width: 8)],
        ),
        body: ListView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
          children: [
            // ==================== 1. APPEARANCE & SKIN ====================
            _sectionHeader('รูปลักษณ์และหน้าจอ', accent),
            SkinSurface(
              useBlur: false,
              borderRadius: 18,
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(Icons.palette_outlined, color: accent),
                    title: const Text('สกิน พื้นหลัง & สีธีม'),
                    subtitle: Text(
                      _skinName(skin.skinType),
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
                          builder: (_) => const SkinSettingsScreen(),
                        ),
                      );
                    },
                  ),
                  _divider(),
                  SwitchListTile(
                    secondary: Icon(Icons.notifications_active_outlined,
                        color: accent),
                    title: const Text('การ์ดแจ้งเตือน & หน้าจอล็อกแบบสกิน'),
                    subtitle: Text(
                      skin.useCustomNotiCard
                          ? 'แสดงพื้นหลังสกินบนแถบแจ้งเตือนและหน้าจอล็อก'
                          : 'ใช้การ์ดสื่อของระบบ (มีแถบเลื่อนเวลา)',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    value: skin.useCustomNotiCard,
                    onChanged: skin.setUseCustomNotiCard,
                  ),
                  _divider(),
                  SwitchListTile(
                    secondary: Icon(Icons.graphic_eq_rounded, color: accent),
                    title: const Text('แถบคลื่นเสียง (Audio Visualizer)'),
                    subtitle: const Text(
                      'แสดงคลื่นเสียง 120Hz ใต้ปกเพลงในหน้าเล่นเพลง',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    value: skin.visualizerEnabled,
                    onChanged: skin.setVisualizerEnabled,
                  ),
                  _divider(),
                  ListTile(
                    leading: Icon(Icons.zoom_in_rounded, color: accent),
                    title: const Text('ขนาดมุมมองรายการเพลง'),
                    subtitle: Text(
                      _zoomLabel(music.zoomLevel),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded,
                        color: AppTheme.textSecondary),
                    onTap: () => _showZoomPicker(context, music),
                  ),
                  _divider(),
                  ListTile(
                    leading: Icon(Icons.sort_rounded, color: accent),
                    title: const Text('การเรียงลำดับรายการเพลง'),
                    subtitle: Text(
                      _sortLabel(music.sortMode),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded,
                        color: AppTheme.textSecondary),
                    onTap: () => _showSortPicker(context, music),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // ==================== 2. PLAYBACK & AUDIO ====================
            _sectionHeader('การเล่นเพลงและเสียง', accent),
            SkinSurface(
              useBlur: false,
              borderRadius: 18,
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(Icons.equalizer_rounded, color: accent),
                    title: const Text('Equalizer & เอฟเฟกต์เสียง (DSP)'),
                    subtitle: Text(
                      music.eqEnabled
                          ? 'เปิดอยู่ • พรีเซ็ต: ${music.selectedPreset}'
                          : 'ปิดอยู่',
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
                          builder: (_) => const EqualizerScreen(),
                        ),
                      );
                    },
                  ),
                  _divider(),
                  SwitchListTile(
                    secondary: Icon(Icons.do_not_disturb_on_rounded,
                        color: accent),
                    title: const Text('โหมดห้ามรบกวนการฟังเพลง'),
                    subtitle: Text(
                      music.musicDndEnabled
                          ? 'เปิดอยู่ — ปิดเสียงแจ้งเตือน/ข้อความ/สายเข้า ไม่เบาเสียงเพลง'
                          : 'ปิดอยู่ — แตะเพื่อเปิดใช้งานและจำค่าไว้ตลอด',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    value: music.musicDndEnabled,
                    onChanged: (v) async {
                      final res = await music.setMusicDndEnabled(v);
                      if (!context.mounted) return;
                      if (res == 'NEED_PERMISSION') {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'กรุณาเปิดสิทธิ์ "ห้ามรบกวน" ให้ Voxen แล้วกลับมากดเปิดอีกครั้งครับ',
                            ),
                          ),
                        );
                      }
                    },
                  ),
                  _divider(),
                  SwitchListTile(
                    secondary: Icon(Icons.headphones_rounded, color: accent),
                    title: const Text('จำค่า EQ แยกตามอุปกรณ์เสียง'),
                    subtitle: Text(
                      'อุปกรณ์ปัจจุบัน: ${music.activeAudioDevice}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    value: music.perDeviceEqEnabled,
                    onChanged: music.setPerDeviceEqEnabled,
                  ),
                  _divider(),
                  ListTile(
                    leading: Icon(Icons.speed_rounded, color: accent),
                    title: const Text('ความเร็ว, คีย์เสียง & Crossfade'),
                    subtitle: Text(
                      'ความเร็ว ${music.playbackSpeed.toStringAsFixed(2)}x • คีย์ ${music.playbackPitch.toStringAsFixed(2)}x • Crossfade ${music.crossfadeSeconds} วิ',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded,
                        color: AppTheme.textSecondary),
                    onTap: () => SpeedCrossfadeSheet.show(context),
                  ),
                  _divider(),
                  ListTile(
                    leading: Icon(Icons.bedtime_outlined, color: accent),
                    title: const Text('ตั้งเวลาปิดเพลง (Sleep Timer)'),
                    subtitle: ValueListenableBuilder<Duration?>(
                      valueListenable: music.sleepTimerRemainingNotifier,
                      builder: (_, rem, _) {
                        final text = music.sleepAfterCurrentTrack
                            ? 'หยุดเล่นหลังจบเพลงนี้'
                            : rem != null
                                ? 'เหลือเวลา ${rem.inMinutes}:${(rem.inSeconds % 60).toString().padLeft(2, '0')} นาที'
                                : 'ไม่ได้ตั้งเวลา';
                        return Text(
                          text,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                          ),
                        );
                      },
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded,
                        color: AppTheme.textSecondary),
                    onTap: () => SleepTimerSheet.show(context),
                  ),
                  _divider(),
                  ListTile(
                    leading: Icon(
                      music.loopMode == LoopMode.one
                          ? Icons.repeat_one_rounded
                          : Icons.repeat_rounded,
                      color: accent,
                    ),
                    title: const Text('โหมดเล่นซ้ำ (Repeat)'),
                    subtitle: Text(
                      _loopLabel(music.loopMode),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    trailing: Text(
                      'แตะเพื่อเปลี่ยน',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onTap: music.cycleLoopMode,
                  ),
                  _divider(),
                  SwitchListTile(
                    secondary: Icon(Icons.shuffle_rounded, color: accent),
                    title: const Text('โหมดสุ่มเพลง (Shuffle)'),
                    subtitle: const Text(
                      'สุ่มลำดับเพลงในคิวและตอนปัดปกเปลี่ยนเพลง',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    value: music.shuffleEnabled,
                    onChanged: (_) => music.toggleShuffle(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // ==================== 3. LIBRARY & PERMISSIONS ====================
            _sectionHeader('คลังเพลง โฟลเดอร์ & สิทธิ์ระบบ', accent),
            SkinSurface(
              useBlur: false,
              borderRadius: 18,
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(Icons.refresh_rounded, color: accent),
                    title: const Text('สแกนคลังเพลงใหม่'),
                    subtitle: Text(
                      music.isScanning
                          ? 'กำลังสแกน...'
                          : 'พบทั้งหมด ${music.allTracks.length} เพลง จาก ${music.folders.length} โฟลเดอร์',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    onTap: music.isScanning
                        ? null
                        : () {
                            music.rescanLibrary();
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('เริ่มสแกนคลังเพลงใหม่แล้ว'),
                              ),
                            );
                          },
                  ),
                  _divider(),
                  ListTile(
                    leading:
                        Icon(Icons.create_new_folder_outlined, color: accent),
                    title: const Text('เพิ่มโฟลเดอร์เพลง'),
                    subtitle: const Text(
                      'เลือกโฟลเดอร์ที่มีไฟล์ FLAC / WAV / MP3 / ALAC',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    onTap: () async {
                      final added = await music.addFolderViaPicker();
                      if (added && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('เพิ่มโฟลเดอร์และสแกนเพลงแล้ว'),
                          ),
                        );
                      }
                    },
                  ),
                  _divider(),
                  ListTile(
                    leading: Icon(Icons.folder_off_outlined, color: accent),
                    title: const Text('โฟลเดอร์ย่อยที่ปิดซ่อนไว้'),
                    subtitle: Text(
                      music.hiddenSubfolders.isEmpty
                          ? 'ไม่มีโฟลเดอร์ย่อยที่ซ่อนอยู่'
                          : 'ซ่อนอยู่ ${music.hiddenSubfolders.length} โฟลเดอร์ — แตะเพื่อเปิดแสดงคืน',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded,
                        color: AppTheme.textSecondary),
                    onTap: () => _showHiddenSubfoldersSheet(context, music),
                  ),
                  _divider(),
                  ListTile(
                    leading: Icon(Icons.file_open_outlined, color: accent),
                    title: const Text('นำเข้าเพลย์ลิสต์ Poweramp'),
                    subtitle: const Text(
                      'รองรับไฟล์ .m3u / .m3u8 / .pls',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    onTap: () async {
                      final res = await music.importPowerampPlaylist();
                      if (res != null && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'นำเข้า "${res.playlistName}" (${res.matchedTrackPaths.length} เพลง) แล้ว',
                            ),
                          ),
                        );
                      }
                    },
                  ),
                  _divider(),
                  ListTile(
                    leading: Icon(Icons.folder_special_outlined, color: accent),
                    title: const Text('สิทธิ์จัดการไฟล์ทั้งหมด'),
                    subtitle: const Text(
                      'จำเป็นสำหรับฝัง Tag, รูปปก และเนื้อเพลงลงไฟล์เพลงจริง',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    onTap: () async {
                      final ok = await music.ensureFileWritePermission();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              ok
                                  ? 'เปิดสิทธิ์จัดการไฟล์ทั้งหมดเรียบร้อยแล้ว'
                                  : 'ยังไม่ได้เปิดสิทธิ์จัดการไฟล์ทั้งหมด',
                            ),
                          ),
                        );
                      }
                    },
                  ),
                  _divider(),
                  ListTile(
                    leading:
                        Icon(Icons.notifications_outlined, color: accent),
                    title: const Text('สิทธิ์การแจ้งเตือน'),
                    subtitle: Text(
                      music.notificationPermissionDenied
                          ? 'ปิดอยู่ — แตะเพื่อเปิดให้ตัวควบคุมขึ้นแถบสถานะ'
                          : 'เปิดใช้งานอยู่',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    onTap: () => music.checkAndRequestNotificationPermission(
                      openSettingsIfDenied: true,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // ==================== 4. PROFILE BACKUP & RESTORE ====================
            _sectionHeader('สำรองและกู้คืนโปรไฟล์', accent),
            SkinSurface(
              useBlur: false,
              borderRadius: 18,
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(Icons.save_alt_rounded, color: accent),
                    title: const Text('บันทึกโปรไฟล์เป็นไฟล์ (.json)'),
                    subtitle: const Text(
                      'สำรองสกิน, สี, EQ, โฟลเดอร์, เพลย์ลิสต์ และการตั้งค่าทั้งหมด',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    onTap: () async {
                      final ok = await ProfileService.exportProfileToFile(
                        skin: skin,
                        music: music,
                      );
                      if (ok && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content:
                                Text('บันทึกไฟล์โปรไฟล์การตั้งค่าเรียบร้อยแล้ว!'),
                          ),
                        );
                      }
                    },
                  ),
                  _divider(),
                  ListTile(
                    leading: Icon(Icons.restore_rounded, color: accent),
                    title: const Text('ดึงโปรไฟล์จากไฟล์กลับมาใช้ (.json)'),
                    subtitle: const Text(
                      'คืนค่าการตั้งค่าทั้งหมดจากไฟล์ที่เคยบันทึกไว้',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    onTap: () async {
                      final res = await ProfileService.importProfileFromFile(
                        skin: skin,
                        music: music,
                      );
                      if (res.message.isNotEmpty && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(res.message)),
                        );
                      }
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // ==================== 5. APP & UPDATES ====================
            _sectionHeader('แอปพลิเคชันและการอัปเดต', accent),
            SkinSurface(
              useBlur: false,
              borderRadius: 18,
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(Icons.system_update_rounded, color: accent),
                    title: const Text('เช็คอัปเดตแอป (GitHub Releases)'),
                    subtitle: const Text(
                      'ตรวจสอบและดาวน์โหลด Voxen เวอร์ชันล่าสุดอัตโนมัติ',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded,
                        color: AppTheme.textSecondary),
                    onTap: () => UpdateCheckDialog.show(context),
                  ),
                  _divider(),
                  ListTile(
                    leading: Icon(Icons.info_outline_rounded, color: accent),
                    title: const Text('Voxen MusicPlayer-Hires'),
                    subtitle: Text(
                      'Hi-Res Local Audiophile Player • ${music.allTracks.length} เพลง • ${music.playlists.length} เพลย์ลิสต์',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(String title, Color accent) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: accent,
          letterSpacing: 0.2,
        ),
      ),
    );
  }

  Widget _divider() => Divider(
        height: 1,
        indent: 56,
        endIndent: 16,
        color: Colors.white.withValues(alpha: 0.08),
      );

  void _showHiddenSubfoldersSheet(BuildContext context, MusicProvider music) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surfaceDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => Consumer<MusicProvider>(
        builder: (ctx, m, _) {
          final hidden = m.hiddenSubfolders.toList()..sort();
          final accent = Theme.of(ctx).colorScheme.primary;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'โฟลเดอร์ย่อยที่ปิดซ่อนไว้',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (hidden.isNotEmpty)
                        TextButton(
                          onPressed: () async {
                            await m.unhideAllSubfolders();
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                          child: const Text('เปิดแสดงทั้งหมด'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (hidden.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Text(
                        'ไม่มีโฟลเดอร์ย่อยที่ซ่อนอยู่\nคุณสามารถปิดสวิตช์โฟลเดอร์ย่อยได้ในแท็บ โฟลเดอร์',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.textSecondary),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: hidden.length,
                        itemBuilder: (_, i) {
                          final folderPath = hidden[i];
                          final name = p.basename(folderPath).isEmpty
                              ? folderPath
                              : p.basename(folderPath);
                          return ListTile(
                            leading: const Icon(Icons.folder_off_outlined,
                                color: AppTheme.textSecondary),
                            title: Text(name,
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(
                              folderPath,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 11, color: AppTheme.textSecondary),
                            ),
                            trailing: TextButton(
                              onPressed: () =>
                                  m.toggleSubfolderVisibility(folderPath, true),
                              child: Text('แสดง',
                                  style: TextStyle(
                                      color: accent,
                                      fontWeight: FontWeight.w700)),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showZoomPicker(BuildContext context, MusicProvider music) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surfaceDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: Text(
                'เลือกขนาดมุมมองรายการเพลง',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            ...SongListZoomLevel.values.map(
              (lvl) => ListTile(
                leading: Icon(
                  music.zoomLevel == lvl
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: music.zoomLevel == lvl
                      ? Theme.of(ctx).colorScheme.primary
                      : AppTheme.textSecondary,
                ),
                title: Text(_zoomLabel(lvl)),
                onTap: () {
                  music.setZoomLevel(lvl);
                  Navigator.pop(ctx);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showSortPicker(BuildContext context, MusicProvider music) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surfaceDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: Text(
                'เรียงลำดับรายการเพลงตาม',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            ...TrackSortMode.values.map(
              (mode) => ListTile(
                leading: Icon(
                  music.sortMode == mode
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: music.sortMode == mode
                      ? Theme.of(ctx).colorScheme.primary
                      : AppTheme.textSecondary,
                ),
                title: Text(_sortLabel(mode)),
                onTap: () {
                  music.setSortMode(mode);
                  Navigator.pop(ctx);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

