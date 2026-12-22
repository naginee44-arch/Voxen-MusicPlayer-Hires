import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../providers/music_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/skin_scaffold.dart';

class EqualizerScreen extends StatelessWidget {
  final bool embeddedInTab;

  const EqualizerScreen({super.key, this.embeddedInTab = false});

  static const List<({int id, String label})> _reverbPresets = [
    (id: 1, label: 'ห้องเล็ก'),
    (id: 2, label: 'ห้องกลาง'),
    (id: 3, label: 'ห้องใหญ่'),
    (id: 4, label: 'ฮอลล์กลาง'),
    (id: 5, label: 'ฮอลล์ใหญ่'),
    (id: 6, label: 'Plate'),
  ];

  @override
  Widget build(BuildContext context) {
    final music = context.watch<MusicProvider>();
    final accent = Theme.of(context).colorScheme.primary;
    final pitchSt = music.pitchSemitones;
    final tempoPct = music.tempoPercent;

    final content = ListView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
      children: [
        // ==================== 1. PITCH & TEMPO STUDIO CARD (Image 1 Style) ====================
        SkinSurface(
          useBlur: false,
          borderRadius: 20,
          padding: const EdgeInsets.fromLTRB(10, 14, 14, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
              // Left vertical Link Bracket connecting Pitch & Tempo
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: music.toggleLinkPitchTempo,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 14,
                        height: 28,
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
                        height: 28,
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
                    // PITCH ROW
                    Row(
                      children: [
                        const SizedBox(
                          width: 52,
                          child: Text(
                            'Pitch',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.remove_rounded, size: 20),
                          onPressed: () =>
                              music.setPitchSemitones((pitchSt - 0.5).clamp(-12, 12)),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 5),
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
                              fontSize: 15,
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
                          onPressed: () =>
                              music.setPitchSemitones((pitchSt + 0.5).clamp(-12, 12)),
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
                        thumbShape:
                            const RoundSliderThumbShape(enabledThumbRadius: 7),
                        activeTrackColor: accent,
                        thumbColor: Colors.white,
                        inactiveTrackColor: Colors.white.withValues(alpha: 0.14),
                      ),
                      child: Slider(
                        value: pitchSt,
                        min: -12.0,
                        max: 12.0,
                        divisions: 48,
                        onChanged: music.setPitchSemitones,
                      ),
                    ),
                    const SizedBox(height: 2),
                    // TEMPO ROW
                    Row(
                      children: [
                        const SizedBox(
                          width: 52,
                          child: Text(
                            'Tempo',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.remove_rounded, size: 20),
                          onPressed: () =>
                              music.setTempoPercent((tempoPct - 5).clamp(50, 200)),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 5),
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
                              fontSize: 15,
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
                          onPressed: () =>
                              music.setTempoPercent((tempoPct + 5).clamp(50, 200)),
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
                        thumbShape:
                            const RoundSliderThumbShape(enabledThumbRadius: 7),
                        activeTrackColor: accent,
                        thumbColor: Colors.white,
                        inactiveTrackColor: Colors.white.withValues(alpha: 0.14),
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

        // Quick Studio Action Tiles (Stem Separation: Cut Vocals / Cut Music + Slowed + Nightcore)
        Row(
          children: [
            Expanded(
              child: _quickFxTile(
                context: context,
                icon: Icons.mic_off_rounded,
                label: 'ตัดเสียงร้อง\n(AI-DSP เร็ว)',
                active: music.activeStemMode == 'fast_no_vocals',
                accent: accent,
                onTap: () {
                  if (!music.isProcessingVocalRemoval) {
                    music.setStemSeparationMode('fast_no_vocals');
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _quickFxTile(
                context: context,
                icon: Icons.auto_awesome_rounded,
                label: 'ตัดเสียงร้อง\n(เนียนสุดๆ Ultra)',
                active: music.activeStemMode == 'ultra_no_vocals',
                accent: accent,
                onTap: () {
                  if (!music.isProcessingVocalRemoval) {
                    music.setStemSeparationMode('ultra_no_vocals');
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _quickFxTile(
                context: context,
                icon: Icons.record_voice_over_rounded,
                label: 'ตัดเสียงดนตรี\n(AI-DSP เร็ว)',
                active: music.activeStemMode == 'fast_no_music',
                accent: accent,
                onTap: () {
                  if (!music.isProcessingVocalRemoval) {
                    music.setStemSeparationMode('fast_no_music');
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _quickFxTile(
                context: context,
                icon: Icons.auto_awesome_rounded,
                label: 'ตัดเสียงดนตรี\n(เนียนสุดๆ Ultra)',
                active: music.activeStemMode == 'ultra_no_music',
                accent: accent,
                onTap: () {
                  if (!music.isProcessingVocalRemoval) {
                    music.setStemSeparationMode('ultra_no_music');
                  }
                },
              ),
            ),
          ],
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
                active: music.playbackSpeed > 1.18 && music.playbackPitch > 1.18,
                accent: accent,
                onTap: () => music.applyStudioPreset('nightcore'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // ==================== 2. EFFECTS RACK CARD (Image 2 Style) ====================
        SkinSurface(
          useBlur: false,
          borderRadius: 20,
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    'EFFECTS',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'บันทึกพรีเซ็ตเอฟเฟค',
                    icon: const Icon(Icons.save_rounded, size: 21),
                    onPressed: () => _showSavePresetDialog(context, music),
                  ),
                  IconButton(
                    tooltip: 'โหลดพรีเซ็ตที่บันทึกไว้',
                    icon: const Icon(Icons.folder_open_rounded, size: 21),
                    onPressed: () => _showLoadPresetsSheet(context, music),
                  ),
                  IconButton(
                    tooltip: 'รีเซ็ตเอฟเฟคทั้งหมด',
                    icon: const Icon(Icons.restart_alt_rounded, size: 21),
                    onPressed: () => music.applyStudioPreset('reset'),
                  ),
                ],
              ),
              const Divider(height: 12),

              // 1) Compressor
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(
                  Icons.compress_rounded,
                  color: music.compressorEnabled ? accent : AppTheme.textSecondary,
                ),
                title: const Text('Compressor',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(
                  music.compressorEnabled
                      ? 'บีบอัดไดนามิกเสียงแน่น (${(music.compressorStrength * 100).round()}%)'
                      : 'ปิดอยู่',
                  style: const TextStyle(
                      fontSize: 11.5, color: AppTheme.textSecondary),
                ),
                value: music.compressorEnabled,
                onChanged: music.setCompressorEnabled,
              ),
              if (music.compressorEnabled)
                Padding(
                  padding: const EdgeInsets.only(left: 12, right: 8, bottom: 8),
                  child: Slider(
                    value: music.compressorStrength,
                    min: 0.0,
                    max: 1.0,
                    onChanged: music.setCompressorStrength,
                  ),
                ),

              // 2) Equaliser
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

              // 3) Mute Bass / Center / Sides
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(
                  Icons.tune_rounded,
                  color: music.muteMode != 0 ? accent : AppTheme.textSecondary,
                ),
                title: const Text('Mute Bass / Center / Sides',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(
                  music.muteMode == 1
                      ? 'ตัดเบส (Mute Bass)'
                      : music.muteMode == 2
                          ? 'ลดเสียงร้อง (Remove Vocals / Center Cut)'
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
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('ตัดเบส (Mute Bass)',
                            style: TextStyle(fontSize: 11.5)),
                        selected: music.muteMode == 1,
                        onSelected: (_) => music.setMuteMode(1),
                      ),
                      ChoiceChip(
                        label: const Text('ลดเสียงร้อง (Center)',
                            style: TextStyle(fontSize: 11.5)),
                        selected: music.muteMode == 2,
                        onSelected: (_) => music.setMuteMode(2),
                      ),
                      ChoiceChip(
                        label: const Text('เน้นเสียงร้อง (Sides)',
                            style: TextStyle(fontSize: 11.5)),
                        selected: music.muteMode == 3,
                        onSelected: (_) => music.setMuteMode(3),
                      ),
                    ],
                  ),
                ),

              // 4) Reverb
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(
                  Icons.waves_rounded,
                  color: music.reverbEnabled ? accent : AppTheme.textSecondary,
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
                    spacing: 8,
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
        const SizedBox(height: 14),

        // Per-Device Auto EQ Profile Card
        Card(
          child: SwitchListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            secondary: Icon(
              music.activeAudioDevice.startsWith('Bluetooth')
                  ? Icons.bluetooth_audio_rounded
                  : music.activeAudioDevice.startsWith('USB')
                      ? Icons.usb_rounded
                      : music.activeAudioDevice.contains('หูฟัง')
                          ? Icons.headphones_rounded
                          : Icons.speaker_rounded,
              color: accent,
            ),
            title: Text(
              'อุปกรณ์เสียง: ${music.activeAudioDevice}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              music.perDeviceEqEnabled
                  ? 'จำค่า EQ แยกตามอุปกรณ์อัตโนมัติ (บันทึกไว้แล้ว ${music.deviceEqProfiles.length} อุปกรณ์)'
                  : 'ปิดการสลับ EQ แยกตามอุปกรณ์',
              style:
                  const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
            ),
            value: music.perDeviceEqEnabled,
            onChanged: music.setPerDeviceEqEnabled,
          ),
        ),
        const SizedBox(height: 14),

        // EQ Presets
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'พรีเซ็ต EQ (Presets)',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
              ),
            ),
            TextButton.icon(
              onPressed: music.resetEq,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('รีเซ็ต EQ'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: EqPreset.defaults.map((preset) {
            final selected = music.selectedPreset == preset.name;
            return ChoiceChip(
              label: Text(preset.labelTh),
              selected: selected,
              selectedColor: accent.withValues(alpha: 0.22),
              backgroundColor: AppTheme.surfaceElevated,
              labelStyle: TextStyle(
                color: selected ? accent : AppTheme.textPrimary,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                fontSize: 12,
              ),
              side: BorderSide(
                color: selected
                    ? accent
                    : Colors.white.withValues(alpha: 0.08),
              ),
              onSelected:
                  music.eqEnabled ? (_) => music.applyPreset(preset) : null,
            );
          }).toList(),
        ),
        const SizedBox(height: 18),

        // Dedicated Bass & Treble Tone Controls
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ปรับโทนเสียง เบส & แหลม (Tone Control)',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 14),
                _toneSlider(
                  icon: Icons.speaker_rounded,
                  label: 'เบส (Bass)',
                  value: music.bassLevel,
                  min: -10,
                  max: 10,
                  unit: 'dB',
                  enabled: music.eqEnabled,
                  activeColor: accent,
                  onChanged: music.setBassLevel,
                ),
                const SizedBox(height: 8),
                _toneSlider(
                  icon: Icons.auto_awesome_rounded,
                  label: 'เสียงแหลม (Treble)',
                  value: music.trebleLevel,
                  min: -10,
                  max: 10,
                  unit: 'dB',
                  enabled: music.eqEnabled,
                  activeColor: AppTheme.hiResGold,
                  onChanged: music.setTrebleLevel,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Multi-band Graphic Equalizer
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Graphic Equalizer',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      Text(
                        '${music.minBandDb.toInt()} dB ถึง +${music.maxBandDb.toInt()} dB',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 220,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: List.generate(music.bandGains.length, (i) {
                      final gain = music.bandGains[i];
                      final label = i < music.bandLabels.length
                          ? music.bandLabels[i]
                          : 'B${i + 1}';
                      return Expanded(
                        child: Column(
                          children: [
                            Text(
                              '${gain >= 0 ? '+' : ''}${gain.toStringAsFixed(1)}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: music.eqEnabled
                                    ? accent
                                    : AppTheme.textSecondary,
                              ),
                            ),
                            Expanded(
                              child: RotatedBox(
                                quarterTurns: 3,
                                child: Slider(
                                  value: gain.clamp(
                                      music.minBandDb, music.maxBandDb),
                                  min: music.minBandDb,
                                  max: music.maxBandDb,
                                  onChanged: music.eqEnabled
                                      ? (val) => music.setBandGain(i, val)
                                      : null,
                                ),
                              ),
                            ),
                            Text(
                              label,
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Extra DSP: 3D Surround & Loudness Preamp
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'มิติเสียงและกำลังขับ (Surround & Preamp)',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 14),
                _toneSlider(
                  icon: Icons.surround_sound_rounded,
                  label: 'มิติเสียง 3D (Virtualizer)',
                  value: music.virtualizerLevel,
                  min: 0,
                  max: 100,
                  unit: '%',
                  enabled: music.eqEnabled,
                  activeColor: AppTheme.accentPurple,
                  onChanged: music.setVirtualizerLevel,
                ),
                const SizedBox(height: 8),
                _toneSlider(
                  icon: Icons.volume_up_rounded,
                  label: 'เพิ่มความดัง (Loudness)',
                  value: music.loudnessGainDb,
                  min: 0,
                  max: 10,
                  unit: 'dB',
                  enabled: music.eqEnabled,
                  activeColor: Colors.tealAccent,
                  onChanged: music.setLoudnessGainDb,
                ),
              ],
            ),
          ),
        ),
      ],
    );

    if (embeddedInTab) {
      return content;
    }

    return SkinBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: const Text('เอฟเฟค & ปรับแต่งเสียง'),
        ),
        body: content,
      ),
    );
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
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: active ? accent : Colors.white.withValues(alpha: 0.10),
            ),
          ),
          child: Row(
            children: [
              Icon(icon,
                  size: 20, color: active ? accent : AppTheme.textSecondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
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
                          final spd = ((p['speed'] as num?)?.toDouble() ?? 1.0) * 100;
                          return ListTile(
                            leading: const Icon(Icons.tune_rounded),
                            title: Text(name,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600)),
                            subtitle: Text(
                              'Tempo ${spd.round()}%${p['reverbEn'] == true ? ' • Reverb' : ''}${p['compEn'] == true ? ' • Compressor' : ''}',
                              style: const TextStyle(
                                  fontSize: 11.5, color: AppTheme.textSecondary),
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

  Widget _toneSlider({
    required IconData icon,
    required String label,
    required double value,
    required double min,
    required double max,
    required String unit,
    required bool enabled,
    required Color activeColor,
    required ValueChanged<double> onChanged,
  }) {
    final prefix = min < 0 && value > 0 ? '+' : '';
    final formatted = unit == '%'
        ? '${value.round()}%'
        : '$prefix${value.toStringAsFixed(1)} $unit';

    return Column(
      children: [
        Row(
          children: [
            Icon(icon,
                size: 18,
                color: enabled ? activeColor : AppTheme.textSecondary),
            const SizedBox(width: 8),
            Text(
              label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            Text(
              formatted,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: enabled ? activeColor : AppTheme.textSecondary,
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderThemeData(
            activeTrackColor: activeColor,
            thumbColor: activeColor,
            inactiveTrackColor: Colors.white.withValues(alpha: 0.12),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: enabled ? onChanged : null,
          ),
        ),
      ],
    );
  }
}
