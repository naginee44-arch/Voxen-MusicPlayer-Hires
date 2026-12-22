import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/music_provider.dart';
import '../providers/skin_provider.dart';
import '../services/profile_service.dart';
import '../theme/app_theme.dart';
import '../widgets/skin_scaffold.dart';

class SkinSettingsScreen extends StatelessWidget {
  const SkinSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final skin = context.watch<SkinProvider>();

    return SkinBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: const Text('สกิน & โปรไฟล์การตั้งค่า'),
        ),
        body: ListView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
          children: [
            // Backup & Restore Full Settings Profile Card
            SkinSurface(
              useBlur: false,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.backup_rounded, color: skin.accentColor),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'โปรไฟล์การตั้งค่า (บันทึก / ดึงกลับจากไฟล์)',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'รวมทุกการตั้งค่า: สกิน, สี 2 สี, EQ/เบส/แหลม, ขนาดซูม, การเรียง, Shuffle/Repeat, โฟลเดอร์, เพลย์ลิสต์ และเพลงโปรด',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () async {
                            final music = context.read<MusicProvider>();
                            final ok = await ProfileService.exportProfileToFile(
                              skin: skin,
                              music: music,
                            );
                            if (ok && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                      'บันทึกไฟล์โปรไฟล์การตั้งค่าเรียบร้อยแล้ว!'),
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.save_alt_rounded, size: 18),
                          label: const Text('บันทึกโปรไฟล์'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final music = context.read<MusicProvider>();
                            final res =
                                await ProfileService.importProfileFromFile(
                              skin: skin,
                              music: music,
                            );
                            if (res.message.isNotEmpty && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(res.message)),
                              );
                            }
                          },
                          icon: const Icon(Icons.restore_page_outlined, size: 18),
                          label: const Text('ดึงโปรไฟล์กลับ'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'เลือกสไตล์สกินของแอป',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            ...AppSkinType.values.map((type) {
              final selected = skin.skinType == type;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () async {
                    if (type == AppSkinType.customPhoto && !skin.hasCustomBg) {
                      final picked = await skin.pickCustomBackground();
                      if (!picked && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('ยังไม่ได้เลือกรูปพื้นหลัง')),
                        );
                      }
                    } else {
                      await skin.setSkinType(type);
                    }
                  },
                  child: SkinSurface(
                    useBlur: false,
                    padding: const EdgeInsets.all(14),
                    elevated: selected,
                    child: Row(
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: (selected
                                    ? skin.accentColor
                                    : Colors.white)
                                .withValues(alpha: selected ? 0.22 : 0.08),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: selected
                                  ? skin.accentColor
                                  : Colors.white.withValues(alpha: 0.12),
                            ),
                          ),
                          child: Icon(
                            type.icon,
                            color: selected
                                ? skin.accentColor
                                : AppTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                type.nameTh,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: selected
                                      ? skin.accentColor
                                      : AppTheme.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                type.subtitleTh,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (selected)
                          Icon(Icons.check_circle_rounded,
                              color: skin.accentColor)
                        else
                          const Icon(Icons.radio_button_unchecked,
                              color: AppTheme.textSecondary),
                      ],
                    ),
                  ),
                ),
              );
            }),

            const SizedBox(height: 16),

            // 2-Color Customizer Card (EVA-01 / Dual-Tone with live Rainbow Hue Sliders)
            if (skin.skinType == AppSkinType.duoTone) ...[
              _buildDuoToneCustomizer(skin),
              const SizedBox(height: 16),
            ],

            // Notification Card Style & Audio Visualizer Options
            SkinSurface(
              useBlur: false,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Column(
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: Icon(Icons.notifications_active_outlined,
                        color: skin.accentColor),
                    title: const Text(
                      'การ์ดแจ้งเตือนแบบสกินเต็มใบ (Custom)',
                      style: TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      skin.useCustomNotiCard
                          ? 'เปิด: พื้นหลังการ์ด Noti เป็นสีสกินเต็มแผ่น'
                          : 'ปิด: ใช้การ์ด Media ระบบ (อยู่โซนบนสุด + ลากแถบเวลาได้)',
                      style: const TextStyle(
                          fontSize: 11.5, color: AppTheme.textSecondary),
                    ),
                    value: skin.useCustomNotiCard,
                    onChanged: skin.setUseCustomNotiCard,
                  ),
                  const Divider(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: Icon(Icons.graphic_eq_rounded,
                        color: skin.accentColor),
                    title: const Text(
                      'แถบคลื่นเสียงเต้นตามเพลง (Visualizer)',
                      style: TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'แสดงแท่งสเปกตรัมสีตามสกินในหน้าเล่นเพลง',
                      style: TextStyle(
                          fontSize: 11.5, color: AppTheme.textSecondary),
                    ),
                    value: skin.visualizerEnabled,
                    onChanged: skin.setVisualizerEnabled,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Custom Photo Background Picker Card
            SkinSurface(
              useBlur: false,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.photo_library_outlined,
                          color: skin.accentColor),
                      const SizedBox(width: 8),
                      const Text(
                        'รูปพื้นหลังส่วนตัว (Custom Background)',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'ใส่รูปส่วนตัวได้ และใช้คู่กับโหมด "แบบใส" หรือ "แบบขุ่น" ได้ด้วย',
                    style:
                        TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  if (skin.hasCustomBg) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.file(
                        File(skin.customBgPath!),
                        height: 130,
                        width: double.infinity,
                        cacheWidth: 720,
                        gaplessPlayback: true,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () async {
                            final ok = await skin.pickCustomBackground();
                            if (ok && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('ตั้งค่ารูปพื้นหลังเรียบร้อยแล้ว'),
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.add_photo_alternate_outlined),
                          label: Text(skin.hasCustomBg
                              ? 'เปลี่ยนรูปพื้นหลัง'
                              : 'เลือกรูปจากเครื่อง'),
                        ),
                      ),
                      if (skin.hasCustomBg) ...[
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          onPressed: () async {
                            await skin.clearCustomBackground();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('ลบรูปพื้นหลังแล้ว'),
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.delete_outline,
                              color: Colors.redAccent),
                          label: const Text('ลบรูป'),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),

            // Fine-tuning sliders for Custom Photo / Glass
            if (skin.hasCustomBg ||
                skin.skinType == AppSkinType.customPhoto) ...[
              const SizedBox(height: 16),
              SkinSurface(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ปรับแต่งพื้นหลังรูปส่วนตัว',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: skin.accentColor,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _sliderRow(
                      label: 'ความเบลอ (Blur)',
                      valueLabel: skin.bgBlur.toStringAsFixed(0),
                      value: skin.bgBlur,
                      min: 0,
                      max: 30,
                      onChanged: skin.setBgBlur,
                    ),
                    _sliderRow(
                      label: 'ความมืดพื้นหลัง (Dim)',
                      valueLabel: '${(skin.bgDim * 100).round()}%',
                      value: skin.bgDim,
                      min: 0.10,
                      max: 0.85,
                      onChanged: skin.setBgDim,
                    ),
                    _sliderRow(
                      label: 'ความทึบของการ์ด (Card)',
                      valueLabel: '${(skin.cardOpacity * 100).round()}%',
                      value: skin.cardOpacity,
                      min: 0.06,
                      max: 0.85,
                      onChanged: skin.setCardOpacity,
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 16),

            // Accent Color Picker
            SkinSurface(
              useBlur: false,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'สีไฮไลต์หลัก (Accent Color)',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: SkinProvider.accentPresets.map((color) {
                      final selected =
                          skin.accentColor.toARGB32() == color.toARGB32();
                      return GestureDetector(
                        onTap: () => skin.setAccentColor(color),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: selected
                                  ? Colors.white
                                  : Colors.transparent,
                              width: 3,
                            ),
                            boxShadow: selected
                                ? [
                                    BoxShadow(
                                      color: color.withValues(alpha: 0.6),
                                      blurRadius: 12,
                                    ),
                                  ]
                                : null,
                          ),
                          child: selected
                              ? const Icon(Icons.check_rounded,
                                  color: Colors.black, size: 20)
                              : null,
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDuoToneCustomizer(SkinProvider skin) {
    final primaryHue = HSLColor.fromColor(skin.duoPrimary).hue;
    final secondaryHue = HSLColor.fromColor(skin.duoSecondary).hue;

    return SkinSurface(
      useBlur: false,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.gradient_rounded, color: skin.duoSecondary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'ปรับแต่งสกิน 2 สี (Dual-Tone)',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: skin.duoSecondary,
                ),
                onPressed: skin.swapDuoColors,
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: const Text('สลับสี'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Live 2-color sharp split preview bar
          Container(
            height: 36,
            width: double.infinity,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                stops: const [0.0, 0.495, 0.505, 1.0],
                colors: [
                  skin.duoPrimary,
                  skin.duoPrimary,
                  skin.duoSecondary,
                  skin.duoSecondary,
                ],
              ),
              border: Border.all(
                color: skin.duoSecondary.withValues(alpha: 0.75),
                width: 1.4,
              ),
            ),
            child: const Center(
              child: Text(
                'ตัวอย่างคู่สี (ลากแถบด้านล่างเพื่อปรับสีอิสระ)',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  shadows: [Shadow(color: Colors.black87, blurRadius: 6)],
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          // Quick 2-color presets (EVA-01 default + 4 more)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: SkinProvider.duoPresets.map((preset) {
              final isSelected =
                  skin.duoPrimary.toARGB32() == preset.primary.toARGB32() &&
                      skin.duoSecondary.toARGB32() ==
                          preset.secondary.toARGB32();
              return GestureDetector(
                onTap: () => skin.setDuoColors(preset.primary, preset.secondary),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? preset.secondary.withValues(alpha: 0.18)
                        : Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isSelected
                          ? preset.secondary
                          : Colors.white.withValues(alpha: 0.14),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: preset.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 3),
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: preset.secondary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        preset.name,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected
                              ? preset.secondary
                              : AppTheme.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          _hueSliderRow(
            label: 'สีที่ 1 (พื้นหลัง / โทนหลัก)',
            color: skin.duoPrimary,
            hue: primaryHue,
            onChanged: skin.setDuoPrimaryHue,
          ),
          const SizedBox(height: 10),
          _hueSliderRow(
            label: 'สีที่ 2 (แสงนีออน / สีไฮไลต์)',
            color: skin.duoSecondary,
            hue: secondaryHue,
            onChanged: skin.setDuoSecondaryHue,
          ),
          const SizedBox(height: 8),
          _sliderRow(
            label: 'ความเข้มแสง 2 สี',
            valueLabel: '${(skin.duoIntensity * 100).round()}%',
            value: skin.duoIntensity,
            min: 0.30,
            max: 1.0,
            onChanged: skin.setDuoIntensity,
          ),
        ],
      ),
    );
  }

  Widget _hueSliderRow({
    required String label,
    required Color color,
    required double hue,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.5),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              '${hue.round()}°',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Stack(
          alignment: Alignment.center,
          children: [
            Container(
              height: 12,
              margin: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFFFF0000),
                    Color(0xFFFFFF00),
                    Color(0xFF00FF00),
                    Color(0xFF00FFFF),
                    Color(0xFF0000FF),
                    Color(0xFFFF00FF),
                    Color(0xFFFF0000),
                  ],
                ),
              ),
            ),
            SliderTheme(
              data: SliderThemeData(
                trackHeight: 12,
                activeTrackColor: Colors.transparent,
                inactiveTrackColor: Colors.transparent,
                thumbColor: color,
                overlayColor: color.withValues(alpha: 0.25),
                thumbShape:
                    const RoundSliderThumbShape(enabledThumbRadius: 10),
              ),
              child: Slider(
                value: hue.clamp(0.0, 360.0),
                min: 0.0,
                max: 360.0,
                onChanged: onChanged,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _sliderRow({
    required String label,
    required String valueLabel,
    required double value,
    required double min,
    required double max,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 13)),
            Text(
              valueLabel,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

