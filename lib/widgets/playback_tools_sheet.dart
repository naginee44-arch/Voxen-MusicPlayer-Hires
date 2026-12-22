import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/music_provider.dart';
import '../theme/app_theme.dart';
import 'skin_scaffold.dart';

class SleepTimerSheet extends StatelessWidget {
  const SleepTimerSheet({super.key});

  static void show(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => const SleepTimerSheet(),
    );
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final music = context.watch<MusicProvider>();
    final accent = Theme.of(context).colorScheme.primary;
    final presets = [10, 15, 30, 45, 60, 90];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bedtime_rounded, color: accent),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'ตั้งเวลาปิดเพลง (Sleep Timer)',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
                if (music.hasSleepTimer)
                  TextButton(
                    onPressed: () {
                      music.cancelSleepTimer();
                      Navigator.pop(context);
                    },
                    child: const Text('ยกเลิก',
                        style: TextStyle(color: Colors.redAccent)),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            ValueListenableBuilder<Duration?>(
              valueListenable: music.sleepTimerRemainingNotifier,
              builder: (_, rem, _) {
                if (music.sleepAfterCurrentTrack) {
                  return Text(
                    'กำลังตั้งเวลา: หยุดเมื่อจบเพลงปัจจุบัน',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: accent),
                  );
                }
                if (rem != null) {
                  return Text(
                    'จะค่อยๆ ลดเสียงและหยุดในอีก ${_fmt(rem)}',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: accent),
                  );
                }
                return const Text(
                  'เลือกเวลาที่ต้องการให้แอปค่อยๆ เฟดเสียงและหยุดเล่นอัตโนมัติ',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                );
              },
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ...presets.map((min) => ActionChip(
                      label: Text('$min นาที'),
                      onPressed: () {
                        music.setSleepTimer(Duration(minutes: min));
                        Navigator.pop(context);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('ตั้งเวลาปิดเพลงใน $min นาทีแล้ว'),
                          ),
                        );
                      },
                    )),
                ActionChip(
                  avatar: Icon(Icons.music_off_rounded, size: 16, color: accent),
                  label: const Text('หยุดเมื่อจบเพลงนี้'),
                  onPressed: () {
                    music.setSleepAfterCurrentTrack();
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('จะหยุดเล่นเมื่อจบเพลงปัจจุบันครับ'),
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class SpeedCrossfadeSheet extends StatelessWidget {
  const SpeedCrossfadeSheet({super.key});

  static const List<({int id, String label})> _reverbPresets = [
    (id: 1, label: 'ห้องเล็ก'),
    (id: 2, label: 'ห้องกลาง'),
    (id: 3, label: 'ห้องใหญ่'),
    (id: 4, label: 'ฮอลล์กลาง'),
    (id: 5, label: 'ฮอลล์ใหญ่'),
    (id: 6, label: 'Plate'),
  ];

  static void show(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surfaceDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const SpeedCrossfadeSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final music = context.watch<MusicProvider>();
    final accent = Theme.of(context).colorScheme.primary;
    final pitchSt = music.pitchSemitones;
    final tempoPct = music.tempoPercent;

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      expand: false,
      builder: (_, scrollCtrl) => SafeArea(
        child: ListView(
          controller: scrollCtrl,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                Icon(Icons.tune_rounded, color: accent),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Pitch, Tempo & เอฟเฟคเสียง',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    music.applyStudioPreset('reset');
                    music.setCrossfadeSeconds(0);
                  },
                  icon: const Icon(Icons.restart_alt_rounded, size: 17),
                  label: const Text('รีเซ็ตทั้งหมด'),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // 0. MUSIC DO-NOT-DISTURB MODE CARD
            SkinSurface(
              useBlur: false,
              borderRadius: 18,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: SwitchListTile(
                secondary: Icon(
                  Icons.do_not_disturb_on_rounded,
                  color:
                      music.musicDndEnabled ? accent : AppTheme.textSecondary,
                ),
                title: const Text(
                  'โหมดห้ามรบกวนการฟังเพลง',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  music.musicDndEnabled
                      ? 'ปิดเสียงแจ้งเตือน/ข้อความ/สายเข้า (สั่นได้ถ้าตั้งไว้) ไม่เบาเสียงเพลง'
                      : 'เปิดเพื่อฟังเพลงต่อเนื่องไม่มีเสียงแจ้งเตือนหรือสายเข้ามารบกวน',
                  style: const TextStyle(
                      fontSize: 11.5, color: AppTheme.textSecondary),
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
                  } else if (res == 'OK') {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          v
                              ? 'เปิดโหมดห้ามรบกวนการฟังเพลงแล้ว (จำค่าไว้ให้อัตโนมัติ)'
                              : 'ปิดโหมดห้ามรบกวนการฟังเพลงแล้ว',
                        ),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  }
                },
              ),
            ),
            const SizedBox(height: 10),

            // 1. PITCH & TEMPO CARD WITH LINK BRACKET + STUDIO HQ PITCH
            SkinSurface(
              useBlur: false,
              borderRadius: 20,
              padding: const EdgeInsets.fromLTRB(10, 12, 12, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: music.toggleLinkPitchTempo,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 14,
                            height: 26,
                            decoration: BoxDecoration(
                              border: Border(
                                top: BorderSide(
                                  color: music.linkPitchTempo
                                      ? accent
                                      : Colors.white.withValues(alpha: 0.32),
                                  width: 1.6,
                                ),
                                left: BorderSide(
                                  color: music.linkPitchTempo
                                      ? accent
                                      : Colors.white.withValues(alpha: 0.32),
                                  width: 1.6,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Icon(
                            music.linkPitchTempo
                                ? Icons.link_rounded
                                : Icons.link_off_rounded,
                            size: 20,
                            color: music.linkPitchTempo
                                ? accent
                                : AppTheme.textSecondary,
                          ),
                          const SizedBox(height: 4),
                          Container(
                            width: 14,
                            height: 26,
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: music.linkPitchTempo
                                      ? accent
                                      : Colors.white.withValues(alpha: 0.32),
                                  width: 1.6,
                                ),
                                left: BorderSide(
                                  color: music.linkPitchTempo
                                      ? accent
                                      : Colors.white.withValues(alpha: 0.32),
                                  width: 1.6,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      children: [
                        Row(
                          children: [
                            const SizedBox(
                              width: 50,
                              child: Text('Pitch',
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600)),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.remove_rounded, size: 20),
                              onPressed: () => music.setPitchSemitones(
                                  (pitchSt - 0.5).clamp(-12, 12)),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 4),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: pitchSt.abs() > 0.05
                                      ? accent
                                      : Colors.white.withValues(alpha: 0.25),
                                ),
                                color: pitchSt.abs() > 0.05
                                    ? accent.withValues(alpha: 0.14)
                                    : Colors.transparent,
                              ),
                              child: Text(
                                '${pitchSt >= 0 ? '+' : ''}${pitchSt.toStringAsFixed(1)}',
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: pitchSt.abs() > 0.05
                                      ? accent
                                      : AppTheme.textPrimary,
                                ),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.add_rounded, size: 20),
                              onPressed: () => music.setPitchSemitones(
                                  (pitchSt + 0.5).clamp(-12, 12)),
                            ),
                            const Spacer(),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'รีเซ็ต Pitch',
                              icon: const Icon(Icons.history_rounded, size: 20),
                              onPressed: () => music.setPitchSemitones(0.0),
                            ),
                          ],
                        ),
                        SliderTheme(
                          data: SliderThemeData(
                            trackHeight: 4,
                            thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 7),
                            activeTrackColor: accent,
                            thumbColor: Colors.white,
                            inactiveTrackColor:
                                Colors.white.withValues(alpha: 0.14),
                          ),
                          child: Slider(
                            value: pitchSt,
                            min: -12.0,
                            max: 12.0,
                            divisions: 48,
                            onChanged: music.setPitchSemitones,
                          ),
                        ),
                        Row(
                          children: [
                            const SizedBox(
                              width: 50,
                              child: Text('Tempo',
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600)),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.remove_rounded, size: 20),
                              onPressed: () => music.setTempoPercent(
                                  (tempoPct - 5).clamp(50, 200)),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 4),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: (tempoPct - 100).abs() > 0.5
                                      ? accent
                                      : Colors.white.withValues(alpha: 0.25),
                                ),
                                color: (tempoPct - 100).abs() > 0.5
                                    ? accent.withValues(alpha: 0.14)
                                    : Colors.transparent,
                              ),
                              child: Text(
                                '${tempoPct.round()}%',
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: (tempoPct - 100).abs() > 0.5
                                      ? accent
                                      : AppTheme.textPrimary,
                                ),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.add_rounded, size: 20),
                              onPressed: () => music.setTempoPercent(
                                  (tempoPct + 5).clamp(50, 200)),
                            ),
                            const Spacer(),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'รีเซ็ต Tempo',
                              icon: const Icon(Icons.history_rounded, size: 20),
                              onPressed: () => music.setTempoPercent(100.0),
                            ),
                          ],
                        ),
                        SliderTheme(
                          data: SliderThemeData(
                            trackHeight: 4,
                            thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 7),
                            activeTrackColor: accent,
                            thumbColor: Colors.white,
                            inactiveTrackColor:
                                Colors.white.withValues(alpha: 0.14),
                          ),
                          child: Slider(
                            value: tempoPct,
                            min: 50.0,
                            max: 200.0,
                            divisions: 60,
                            onChanged: music.setTempoPercent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
                  const Divider(height: 12, thickness: 0.6),
                  Row(
                    children: [
                      Icon(
                        Icons.auto_fix_high_rounded,
                        size: 18,
                        color: music.hqPitchEnabled
                            ? accent
                            : AppTheme.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              music.isHqPitchActiveForCurrentTrack
                                  ? 'Pitch เสียงเนียน (Studio HQ) • ทำงานอยู่'
                                  : 'Pitch เสียงเนียน (Studio HQ)',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: music.isHqPitchActiveForCurrentTrack
                                    ? accent
                                    : AppTheme.textPrimary,
                              ),
                            ),
                            Text(
                              music.hqPitchError != null
                                  ? 'เกิดข้อผิดพลาด: ${music.hqPitchError}'
                                  : music.linkPitchTempo
                                      ? 'เชื่อม Pitch+Tempo อยู่ (เสียงเนียนอัตโนมัติ)'
                                      : 'Phase-Locked Vocoder กันดนตรีเละเวลาปรับ + หรือ - เยอะ',
                              style: TextStyle(
                                fontSize: 11,
                                color: music.hqPitchError != null
                                    ? Colors.orangeAccent
                                    : AppTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Transform.scale(
                        scale: 0.85,
                        child: Switch(
                          value: music.hqPitchEnabled,
                          onChanged: music.setHqPitchEnabled,
                        ),
                      ),
                    ],
                  ),
                  if (music.isProcessingHqPitch) ...[
                    const SizedBox(height: 6),
                    ValueListenableBuilder<int>(
                      valueListenable: music.hqPitchProgressNotifier,
                      builder: (_, pct, _) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'กำลังปรับ Pitch เสียงเนียน (Studio HQ)...',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: accent,
                                ),
                              ),
                              Text(
                                '$pct%',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: accent,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: pct > 0 ? pct / 100.0 : null,
                              minHeight: 4,
                              color: accent,
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),

            // 2. STEM SEPARATION CARD (Cut Vocals / Cut Music — 3 Quality Tiers!)
            SkinSurface(
              useBlur: false,
              borderRadius: 18,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.auto_awesome_rounded,
                        size: 17,
                        color: music.isAnyVocalRemoverActive
                            ? accent
                            : AppTheme.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          'แยกเสียงร้อง / แยกดนตรี (Stem Studio)',
                          style: TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (music.activeStemMode != null ||
                          music.muteMode == 2 ||
                          music.muteMode == 3)
                        TextButton(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: () async {
                            await music.setStemSeparationMode(null);
                            if (music.muteMode == 2 || music.muteMode == 3) {
                              await music.setMuteMode(0);
                            }
                          },
                          child: const Text('เสียงปกติ',
                              style: TextStyle(fontSize: 11.5)),
                        ),
                    ],
                  ),
                  if (music.isProcessingVocalRemoval) ...[
                    const SizedBox(height: 6),
                    ValueListenableBuilder<int>(
                      valueListenable: music.stemProgressNotifier,
                      builder: (_, pct, _) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'กำลังประมวลผลแยกเสียง...',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: accent,
                                ),
                              ),
                              Text(
                                '$pct%',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: accent,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: pct > 0 ? pct / 100.0 : null,
                              minHeight: 5,
                              color: accent,
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  const Text(
                    '🎤 ตัดเสียงนักร้อง (เหลือแต่ดนตรี / คาราโอเกะ)',
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: _quickFxTile(
                          context: context,
                          icon: Icons.flash_on_rounded,
                          label: 'เรียลไทม์\n(0 วิ)',
                          active: music.muteMode == 2 &&
                              music.activeStemMode == null,
                          accent: accent,
                          onTap: () => music
                              .setMuteMode(music.muteMode == 2 ? 0 : 2),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _quickFxTile(
                          context: context,
                          icon: Icons.mic_off_rounded,
                          label: 'AI-DSP เร็ว\n(2-3 วิ)',
                          active: music.activeStemMode == 'fast_no_vocals',
                          accent: accent,
                          onTap: () => _runStem(
                              context, music, 'fast_no_vocals'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _quickFxTile(
                          context: context,
                          icon: Icons.auto_awesome_rounded,
                          label: 'เนียนสุดๆ\n(Ultra STFT)',
                          active: music.activeStemMode == 'ultra_no_vocals',
                          accent: accent,
                          onTap: () => _runStem(
                              context, music, 'ultra_no_vocals'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    '🎸 ตัดเสียงดนตรี (เหลือแต่เสียงนักร้อง / Acapella)',
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: _quickFxTile(
                          context: context,
                          icon: Icons.flash_on_rounded,
                          label: 'เรียลไทม์\n(0 วิ)',
                          active: music.muteMode == 3 &&
                              music.activeStemMode == null,
                          accent: accent,
                          onTap: () => music
                              .setMuteMode(music.muteMode == 3 ? 0 : 3),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _quickFxTile(
                          context: context,
                          icon: Icons.record_voice_over_rounded,
                          label: 'AI-DSP เร็ว\n(2-3 วิ)',
                          active: music.activeStemMode == 'fast_no_music',
                          accent: accent,
                          onTap: () =>
                              _runStem(context, music, 'fast_no_music'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _quickFxTile(
                          context: context,
                          icon: Icons.auto_awesome_rounded,
                          label: 'เนียนสุดๆ\n(Ultra STFT)',
                          active: music.activeStemMode == 'ultra_no_music',
                          accent: accent,
                          onTap: () =>
                              _runStem(context, music, 'ultra_no_music'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _quickFxTile(
                    context: context,
                    icon: Icons.nights_stay_rounded,
                    label: 'Slowed + Reverb\n(ช้า + ก้อง)',
                    active: music.reverbEnabled && music.playbackSpeed < 0.92,
                    accent: accent,
                    onTap: () => music.applyStudioPreset('slowed_reverb'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _quickFxTile(
                    context: context,
                    icon: Icons.bolt_rounded,
                    label: 'Nightcore\n(+25%)',
                    active:
                        music.playbackSpeed > 1.18 && music.playbackPitch > 1.18,
                    accent: accent,
                    onTap: () => music.applyStudioPreset('nightcore'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // 3. EFFECTS RACK CARD
            SkinSurface(
              useBlur: false,
              borderRadius: 20,
              padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text(
                        'EFFECTS',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'บันทึกพรีเซ็ตเอฟเฟค',
                        icon: const Icon(Icons.save_rounded, size: 20),
                        onPressed: () => _showSavePresetDialog(context, music),
                      ),
                      IconButton(
                        tooltip: 'โหลดพรีเซ็ตที่บันทึกไว้',
                        icon: const Icon(Icons.folder_open_rounded, size: 20),
                        onPressed: () => _showLoadPresetsSheet(context, music),
                      ),
                    ],
                  ),
                  const Divider(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: Icon(
                      Icons.compress_rounded,
                      color: music.compressorEnabled
                          ? accent
                          : AppTheme.textSecondary,
                    ),
                    title: const Text('Compressor',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      music.compressorEnabled
                          ? 'บีบอัดไดนามิก (${(music.compressorStrength * 100).round()}%)'
                          : 'ปิดอยู่',
                      style: const TextStyle(
                          fontSize: 11.5, color: AppTheme.textSecondary),
                    ),
                    value: music.compressorEnabled,
                    onChanged: music.setCompressorEnabled,
                  ),
                  if (music.compressorEnabled)
                    Slider(
                      value: music.compressorStrength,
                      min: 0.0,
                      max: 1.0,
                      onChanged: music.setCompressorStrength,
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: Icon(
                      Icons.equalizer_rounded,
                      color: music.eqEnabled ? accent : AppTheme.textSecondary,
                    ),
                    title: const Text('Equaliser',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      music.eqEnabled
                          ? 'เปิดอยู่ • พรีเซ็ต: ${music.selectedPreset}'
                          : 'ปิดอยู่',
                      style: const TextStyle(
                          fontSize: 11.5, color: AppTheme.textSecondary),
                    ),
                    value: music.eqEnabled,
                    onChanged: music.setEqEnabled,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: Icon(
                      Icons.tune_rounded,
                      color:
                          music.muteMode != 0 ? accent : AppTheme.textSecondary,
                    ),
                    title: const Text('Mute Bass / Center / Sides',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      music.muteMode == 1
                          ? 'ตัดเบส (Mute Bass)'
                          : music.muteMode == 2
                              ? 'ลดเสียงร้อง (Remove Vocals)'
                              : music.muteMode == 3
                                  ? 'เน้นเสียงร้อง (Vocal Focus)'
                                  : 'ปิดอยู่',
                      style: const TextStyle(
                          fontSize: 11.5, color: AppTheme.textSecondary),
                    ),
                    value: music.muteMode != 0,
                    onChanged: (on) => music.setMuteMode(on ? 1 : 0),
                  ),
                  if (music.muteMode != 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            label: const Text('ตัดเบส',
                                style: TextStyle(fontSize: 11.5)),
                            selected: music.muteMode == 1,
                            onSelected: (_) => music.setMuteMode(1),
                          ),
                          ChoiceChip(
                            label: const Text('ลดเสียงร้อง',
                                style: TextStyle(fontSize: 11.5)),
                            selected: music.muteMode == 2,
                            onSelected: (_) => music.setMuteMode(2),
                          ),
                          ChoiceChip(
                            label: const Text('เน้นเสียงร้อง',
                                style: TextStyle(fontSize: 11.5)),
                            selected: music.muteMode == 3,
                            onSelected: (_) => music.setMuteMode(3),
                          ),
                        ],
                      ),
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: Icon(
                      Icons.waves_rounded,
                      color:
                          music.reverbEnabled ? accent : AppTheme.textSecondary,
                    ),
                    title: const Text('Reverb',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      music.reverbEnabled
                          ? 'เสียงก้อง: ${_reverbPresets.firstWhere((e) => e.id == music.reverbPreset, orElse: () => _reverbPresets[4]).label}'
                          : 'ปิดอยู่',
                      style: const TextStyle(
                          fontSize: 11.5, color: AppTheme.textSecondary),
                    ),
                    value: music.reverbEnabled,
                    onChanged: music.setReverbEnabled,
                  ),
                  if (music.reverbEnabled)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: _reverbPresets.map((rp) {
                          return ChoiceChip(
                            label: Text(rp.label,
                                style: const TextStyle(fontSize: 11.5)),
                            selected: music.reverbPreset == rp.id,
                            onSelected: (_) => music.setReverbPreset(rp.id),
                          );
                        }).toList(),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // 4. A-B REPEAT CARD
            SkinSurface(
              useBlur: false,
              borderRadius: 18,
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.repeat_rounded, size: 18, color: accent),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          'ทำซ้ำเฉพาะช่วง (A-B Repeat)',
                          style: TextStyle(
                              fontSize: 13.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (music.abPointA != null)
                        TextButton(
                          style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact),
                          onPressed: music.clearAbRepeat,
                          child: const Text('ยกเลิก',
                              style: TextStyle(color: Colors.redAccent)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () =>
                              music.setAbPointA(music.positionNotifier.value),
                          child: Text(
                            music.abPointA != null
                                ? 'จุด A (${_fmtAb(music.abPointA!)})'
                                : 'ตั้งจุด A',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.tonal(
                          onPressed: () =>
                              music.setAbPointB(music.positionNotifier.value),
                          child: Text(
                            music.abPointB != null
                                ? 'จุด B (${_fmtAb(music.abPointB!)})'
                                : 'ตั้งจุด B',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // 5. CROSSFADE CARD
            SkinSurface(
              useBlur: false,
              borderRadius: 18,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Crossfade เชื่อมเพลงเนียนๆ',
                          style: TextStyle(
                              fontSize: 13.5, fontWeight: FontWeight.w600)),
                      Text(
                        music.crossfadeSeconds == 0
                            ? 'ปิด (Gapless)'
                            : '${music.crossfadeSeconds} วินาที',
                        style: TextStyle(
                            fontWeight: FontWeight.w700, color: accent),
                      ),
                    ],
                  ),
                  Slider(
                    value: music.crossfadeSeconds
                        .toDouble()
                        .clamp(0.0, MusicProvider.maxCrossfadeSeconds.toDouble()),
                    min: 0,
                    max: MusicProvider.maxCrossfadeSeconds.toDouble(),
                    divisions: MusicProvider.maxCrossfadeSeconds,
                    onChanged: (v) => music.setCrossfadeSeconds(v.round()),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('0 วิ (ปิด)',
                            style: TextStyle(
                                fontSize: 11, color: AppTheme.textSecondary)),
                        const Text('10 วิ',
                            style: TextStyle(
                                fontSize: 11, color: AppTheme.textSecondary)),
                        Text('${MusicProvider.maxCrossfadeSeconds} วิ',
                            style: const TextStyle(
                                fontSize: 11, color: AppTheme.textSecondary)),
                      ],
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

  Future<void> _runStem(
    BuildContext context,
    MusicProvider music,
    String mode,
  ) async {
    if (music.isProcessingVocalRemoval) return;
    final ok = await music.setStemSeparationMode(mode);
    if (context.mounted && !ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'แยกเสียงไฟล์นี้ไม่สำเร็จ ลองใช้โหมดเรียลไทม์แทนครับ',
          ),
        ),
      );
    }
  }

  String _fmtAb(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Widget _quickFxTile({
    required BuildContext context,
    required IconData icon,
    required String label,
    required bool active,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return Material(
      color: active
          ? accent.withValues(alpha: 0.2)
          : Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: active ? accent : Colors.white.withValues(alpha: 0.10),
            ),
          ),
          child: Row(
            children: [
              Icon(icon,
                  size: 18, color: active ? accent : AppTheme.textSecondary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: active ? accent : AppTheme.textPrimary,
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSavePresetDialog(BuildContext context, MusicProvider music) {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('บันทึกพรีเซ็ตเอฟเฟค'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'เช่น Slowed Chill, Bass Boosted...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () async {
              if (ctrl.text.trim().isNotEmpty) {
                await music.saveEffectPreset(ctrl.text.trim());
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('บันทึกพรีเซ็ต "${ctrl.text.trim()}" แล้ว'),
                    ),
                  );
                }
              }
            },
            child: const Text('บันทึก'),
          ),
        ],
      ),
    );
  }

  void _showLoadPresetsSheet(BuildContext context, MusicProvider music) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surfaceDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => Consumer<MusicProvider>(
        builder: (ctx, m, _) {
          final presets = m.savedEffectPresets;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'พรีเซ็ตเอฟเฟคที่บันทึกไว้',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  if (presets.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          'ยังไม่มีพรีเซ็ตที่บันทึกไว้ กดไอคอน 💾 เพื่อบันทึกค่าปัจจุบัน',
                          style: TextStyle(color: AppTheme.textSecondary),
                        ),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: presets.length,
                        itemBuilder: (_, i) {
                          final p = presets[i];
                          final name = p['name']?.toString() ?? 'Preset';
                          final spd =
                              ((p['speed'] as num?)?.toDouble() ?? 1.0) * 100;
                          return ListTile(
                            leading: const Icon(Icons.tune_rounded),
                            title: Text(name,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600)),
                            subtitle: Text(
                              'Tempo ${spd.round()}%${p['reverbEn'] == true ? ' • Reverb' : ''}${p['compEn'] == true ? ' • Compressor' : ''}',
                              style: const TextStyle(
                                  fontSize: 11.5,
                                  color: AppTheme.textSecondary),
                            ),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline,
                                  color: Colors.redAccent, size: 20),
                              onPressed: () => m.deleteEffectPreset(name),
                            ),
                            onTap: () async {
                              await m.loadEffectPreset(p);
                              if (ctx.mounted) Navigator.pop(ctx);
                            },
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
}

