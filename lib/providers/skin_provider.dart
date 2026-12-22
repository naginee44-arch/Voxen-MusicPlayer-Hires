import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppSkinType {
  clearGlass, // แบบใส
  frosted, // แบบขุ่น
  dark, // แบบมืด
  cool, // แบบเท่ (Cyber Neon)
  customPhoto, // แบบใส่รูปส่วนตัว
  duoTone, // แบบ 2 สีปรับเอง (EVA-01 / Dual-Tone)
}

class DuoTonePreset {
  final String name;
  final Color primary;
  final Color secondary;

  const DuoTonePreset(this.name, this.primary, this.secondary);
}

extension AppSkinMeta on AppSkinType {
  String get nameTh {
    switch (this) {
      case AppSkinType.clearGlass:
        return 'แบบใส (Crystal Glass)';
      case AppSkinType.frosted:
        return 'แบบขุ่น (Frosted Blur)';
      case AppSkinType.dark:
        return 'แบบมืด (AMOLED Dark)';
      case AppSkinType.cool:
        return 'แบบเท่ (Cyber Neon)';
      case AppSkinType.customPhoto:
        return 'รูปส่วนตัว (Custom Photo)';
      case AppSkinType.duoTone:
        return '2 สีปรับเอง (EVA-01 / Dual-Tone)';
    }
  }

  String get subtitleTh {
    switch (this) {
      case AppSkinType.clearGlass:
        return 'โปร่งใสคมชัด กรอบกระจกใสเห็นพื้นหลัง';
      case AppSkinType.frosted:
        return 'กระจกฝ้าเบลอนุ่มนวล สบายตา';
      case AppSkinType.dark:
        return 'ดำสนิทมินิมอล ประหยัดแบตจอ AMOLED';
      case AppSkinType.cool:
        return 'นีออนไซเบอร์เรืองแสง ไล่สีดุดัน';
      case AppSkinType.customPhoto:
        return 'ใส่รูปจากเครื่องเป็นพื้นหลัง พร้อมปรับเบลอ/ใสได้';
      case AppSkinType.duoTone:
        return 'ม่วง-เขียวอีวาแกเลียน หรือลากแถบปรับ 2 สีเองได้อิสระ';
    }
  }

  IconData get icon {
    switch (this) {
      case AppSkinType.clearGlass:
        return Icons.water_drop_outlined;
      case AppSkinType.frosted:
        return Icons.blur_on_rounded;
      case AppSkinType.dark:
        return Icons.dark_mode_rounded;
      case AppSkinType.cool:
        return Icons.bolt_rounded;
      case AppSkinType.customPhoto:
        return Icons.wallpaper_rounded;
      case AppSkinType.duoTone:
        return Icons.gradient_rounded;
    }
  }
}

class SkinProvider extends ChangeNotifier {
  static const _skinTypeKey = 'sf_skin_type_v1';
  static const _customBgPathKey = 'sf_skin_bg_path_v1';
  static const _bgBlurKey = 'sf_skin_bg_blur_v1';
  static const _bgDimKey = 'sf_skin_bg_dim_v1';
  static const _cardOpacityKey = 'sf_skin_card_opacity_v1';
  static const _accentColorKey = 'sf_skin_accent_v1';
  static const _duoPrimaryKey = 'sf_skin_duo_primary_v1';
  static const _duoSecondaryKey = 'sf_skin_duo_secondary_v1';
  static const _duoIntensityKey = 'sf_skin_duo_intensity_v1';
  static const _customNotiCardKey = 'sf_skin_custom_noti_v1';
  static const _visualizerEnabledKey = 'sf_skin_visualizer_v1';

  static const List<DuoTonePreset> duoPresets = [
    DuoTonePreset('EVA-01 (อีวา 01)', Color(0xFF7B2CBF), Color(0xFF39FF14)),
    DuoTonePreset('EVA-02 (อีวา 02)', Color(0xFFDC2626), Color(0xFFFACC15)),
    DuoTonePreset('Cyber Pink', Color(0xFFEC4899), Color(0xFF00E5FF)),
    DuoTonePreset('Ocean Mint', Color(0xFF2563EB), Color(0xFF10B981)),
    DuoTonePreset('Sunset Violet', Color(0xFFF97316), Color(0xFFA855F7)),
  ];

  static const List<Color> accentPresets = [
    Color(0xFF00E5FF), // Electric Cyan
    Color(0xFF39FF14), // EVA Acid Green
    Color(0xFFFF2E93), // Cyber Pink
    Color(0xFFFFB74D), // Hi-Res Gold
    Color(0xFF7C4DFF), // Neon Purple
    Color(0xFFFF5252), // Crimson Red
  ];

  final ImagePicker _imagePicker = ImagePicker();

  AppSkinType _skinType = AppSkinType.dark;
  String? _customBgPath;
  bool _hasCustomBgCached = false;
  Timer? _saveDebounce;
  double _bgBlur = 12.0; // 0..30
  double _bgDim = 0.45; // 0.1..0.85
  double _cardOpacity = 0.22; // 0.06..0.85
  Color _accentColor = const Color(0xFF00E5FF);
  Color _duoPrimary = const Color(0xFF7B2CBF); // EVA-01 Purple
  Color _duoSecondary = const Color(0xFF39FF14); // EVA-01 Acid Green
  double _duoIntensity = 0.72; // 0.30..1.00
  bool _useCustomNotiCard = true;
  bool _visualizerEnabled = true;

  AppSkinType get skinType => _skinType;
  String? get customBgPath => _customBgPath;
  double get bgBlur => _bgBlur;
  double get bgDim => _bgDim;
  double get cardOpacity => _cardOpacity;
  Color get accentColor => _accentColor;
  Color get duoPrimary => _duoPrimary;
  Color get duoSecondary => _duoSecondary;
  double get duoIntensity => _duoIntensity;
  bool get useCustomNotiCard => _useCustomNotiCard;
  bool get visualizerEnabled => _visualizerEnabled;

  bool get hasCustomBg => _hasCustomBgCached && _customBgPath != null;

  /// Effective blur sigma for frosted / glass panels
  double get surfaceBlurSigma {
    switch (_skinType) {
      case AppSkinType.clearGlass:
        return 6.0;
      case AppSkinType.frosted:
        return 22.0;
      case AppSkinType.dark:
        return 0.0;
      case AppSkinType.cool:
        return 14.0;
      case AppSkinType.customPhoto:
        return _bgBlur * 0.65;
      case AppSkinType.duoTone:
        return 12.0;
    }
  }

  /// Effective card/panel background color
  Color get surfaceColor {
    switch (_skinType) {
      case AppSkinType.clearGlass:
        return Colors.white.withValues(alpha: 0.10);
      case AppSkinType.frosted:
        return const Color(0xFF252A3C).withValues(alpha: 0.55);
      case AppSkinType.dark:
        return const Color(0xFF121319);
      case AppSkinType.cool:
        return const Color(0xFF17102E).withValues(alpha: 0.72);
      case AppSkinType.customPhoto:
        return Colors.black.withValues(alpha: _cardOpacity.clamp(0.08, 0.85));
      case AppSkinType.duoTone:
        return Color.lerp(const Color(0xFF0D0B14), _duoPrimary, 0.22)!
            .withValues(alpha: 0.78);
    }
  }

  Color get elevatedSurfaceColor {
    switch (_skinType) {
      case AppSkinType.clearGlass:
        return Colors.white.withValues(alpha: 0.16);
      case AppSkinType.frosted:
        return const Color(0xFF2D3348).withValues(alpha: 0.70);
      case AppSkinType.dark:
        return const Color(0xFF1A1C24);
      case AppSkinType.cool:
        return const Color(0xFF221442).withValues(alpha: 0.85);
      case AppSkinType.customPhoto:
        return Colors.black
            .withValues(alpha: (_cardOpacity + 0.14).clamp(0.15, 0.90));
      case AppSkinType.duoTone:
        return Color.lerp(const Color(0xFF141022), _duoPrimary, 0.34)!
            .withValues(alpha: 0.88);
    }
  }

  Color get borderColor {
    switch (_skinType) {
      case AppSkinType.clearGlass:
        return Colors.white.withValues(alpha: 0.28);
      case AppSkinType.frosted:
        return Colors.white.withValues(alpha: 0.16);
      case AppSkinType.dark:
        return Colors.white.withValues(alpha: 0.06);
      case AppSkinType.cool:
        return _accentColor.withValues(alpha: 0.55);
      case AppSkinType.customPhoto:
        return Colors.white.withValues(alpha: 0.22);
      case AppSkinType.duoTone:
        return _duoSecondary.withValues(alpha: 0.58);
    }
  }

  bool get hasNeonGlow =>
      _skinType == AppSkinType.cool || _skinType == AppSkinType.duoTone;

  List<Color> get backgroundGradient {
    switch (_skinType) {
      case AppSkinType.clearGlass:
        return const [
          Color(0xFF0A2444),
          Color(0xFF11355C),
          Color(0xFF091B33),
        ];
      case AppSkinType.frosted:
        return const [
          Color(0xFF1E2438),
          Color(0xFF282D44),
          Color(0xFF191D2D),
        ];
      case AppSkinType.dark:
        return const [
          Color(0xFF000000),
          Color(0xFF07080C),
          Color(0xFF000000),
        ];
      case AppSkinType.cool:
        return const [
          Color(0xFF0F0524),
          Color(0xFF1E083E),
          Color(0xFF071B30),
        ];
      case AppSkinType.customPhoto:
        return const [
          Color(0xFF121622),
          Color(0xFF0C0D12),
          Color(0xFF0C0D12),
        ];
      case AppSkinType.duoTone:
        final t1 = (0.34 * _duoIntensity).clamp(0.10, 0.42);
        final tMid = (0.16 * _duoIntensity).clamp(0.05, 0.22);
        final t2 = (0.28 * _duoIntensity).clamp(0.08, 0.36);
        return [
          Color.lerp(const Color(0xFF08070D), _duoPrimary, t1)!,
          Color.lerp(const Color(0xFF0B0A12), _duoPrimary, tMid)!,
          Color.lerp(const Color(0xFF070B09), _duoSecondary, t2)!,
        ];
    }
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final idx = prefs.getInt(_skinTypeKey);
    if (idx != null && idx >= 0 && idx < AppSkinType.values.length) {
      _skinType = AppSkinType.values[idx];
    }
    final savedBg = prefs.getString(_customBgPathKey);
    if (savedBg != null && await File(savedBg).exists()) {
      _customBgPath = savedBg;
      _hasCustomBgCached = true;
    } else {
      _hasCustomBgCached = false;
    }
    _bgBlur = prefs.getDouble(_bgBlurKey) ?? 12.0;
    _bgDim = prefs.getDouble(_bgDimKey) ?? 0.45;
    _cardOpacity = prefs.getDouble(_cardOpacityKey) ?? 0.22;
    final accentInt = prefs.getInt(_accentColorKey);
    if (accentInt != null) {
      _accentColor = Color(accentInt);
    }
    final duoP = prefs.getInt(_duoPrimaryKey);
    if (duoP != null) {
      _duoPrimary = Color(duoP);
    }
    final duoS = prefs.getInt(_duoSecondaryKey);
    if (duoS != null) {
      _duoSecondary = Color(duoS);
    }
    _duoIntensity = prefs.getDouble(_duoIntensityKey) ?? 0.72;
    _useCustomNotiCard = prefs.getBool(_customNotiCardKey) ?? true;
    _visualizerEnabled = prefs.getBool(_visualizerEnabledKey) ?? true;
    notifyListeners();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_skinTypeKey, _skinType.index);
    if (_customBgPath != null) {
      await prefs.setString(_customBgPathKey, _customBgPath!);
    } else {
      await prefs.remove(_customBgPathKey);
    }
    await prefs.setDouble(_bgBlurKey, _bgBlur);
    await prefs.setDouble(_bgDimKey, _bgDim);
    await prefs.setDouble(_cardOpacityKey, _cardOpacity);
    await prefs.setInt(_accentColorKey, _accentColor.toARGB32());
    await prefs.setInt(_duoPrimaryKey, _duoPrimary.toARGB32());
    await prefs.setInt(_duoSecondaryKey, _duoSecondary.toARGB32());
    await prefs.setDouble(_duoIntensityKey, _duoIntensity);
    await prefs.setBool(_customNotiCardKey, _useCustomNotiCard);
    await prefs.setBool(_visualizerEnabledKey, _visualizerEnabled);
  }

  Future<void> setSkinType(AppSkinType type) async {
    _skinType = type;
    // Set nice default accent per skin when switching
    if (type == AppSkinType.duoTone) {
      _accentColor = _duoSecondary;
    } else if (type == AppSkinType.cool &&
        _accentColor == const Color(0xFF00E5FF)) {
      _accentColor = const Color(0xFFFF2E93);
    } else if (type == AppSkinType.dark &&
        (_accentColor == const Color(0xFFFF2E93) ||
            _accentColor == _duoSecondary)) {
      _accentColor = const Color(0xFF00E5FF);
    }
    notifyListeners();
    await _save();
  }

  Future<void> setDuoColors(Color primary, Color secondary) async {
    _duoPrimary = primary;
    _duoSecondary = secondary;
    _skinType = AppSkinType.duoTone;
    _accentColor = secondary;
    notifyListeners();
    await _save();
  }

  Future<void> setDuoPrimaryHue(double hue) async {
    final color = HSLColor.fromAHSL(1.0, hue.clamp(0.0, 360.0), 0.78, 0.46).toColor();
    _duoPrimary = color;
    if (_skinType != AppSkinType.duoTone) {
      _skinType = AppSkinType.duoTone;
    }
    notifyListeners();
    _scheduleSave();
  }

  Future<void> setDuoSecondaryHue(double hue) async {
    final color = HSLColor.fromAHSL(1.0, hue.clamp(0.0, 360.0), 0.95, 0.54).toColor();
    _duoSecondary = color;
    if (_skinType != AppSkinType.duoTone) {
      _skinType = AppSkinType.duoTone;
    }
    _accentColor = color;
    notifyListeners();
    _scheduleSave();
  }

  Future<void> swapDuoColors() async {
    final tmp = _duoPrimary;
    _duoPrimary = _duoSecondary;
    _duoSecondary = tmp;
    _accentColor = _duoSecondary;
    notifyListeners();
    await _save();
  }

  Future<void> setDuoIntensity(double value) async {
    _duoIntensity = value.clamp(0.30, 1.0);
    notifyListeners();
    _scheduleSave();
  }

  Future<void> setUseCustomNotiCard(bool value) async {
    _useCustomNotiCard = value;
    notifyListeners();
    await _save();
  }

  Future<void> setVisualizerEnabled(bool value) async {
    _visualizerEnabled = value;
    notifyListeners();
    await _save();
  }

  void _scheduleSave() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 250), () {
      _save();
    });
  }

  Future<void> setBgBlur(double value) async {
    _bgBlur = value.clamp(0.0, 30.0);
    notifyListeners();
    _scheduleSave();
  }

  Future<void> setBgDim(double value) async {
    _bgDim = value.clamp(0.10, 0.85);
    notifyListeners();
    _scheduleSave();
  }

  Future<void> setCardOpacity(double value) async {
    _cardOpacity = value.clamp(0.06, 0.85);
    notifyListeners();
    _scheduleSave();
  }

  Future<void> setAccentColor(Color color) async {
    _accentColor = color;
    notifyListeners();
    _scheduleSave();
  }

  Future<bool> pickCustomBackground() async {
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
        dialogTitle: 'เลือกรูปพื้นหลังสกิน',
      );
      pickedPath = picked?.path;
    }

    if (pickedPath == null || pickedPath.isEmpty) return false;

    final appDir = await getApplicationDocumentsDirectory();
    final skinDir = Directory(p.join(appDir.path, 'skin_bg'));
    if (!await skinDir.exists()) {
      await skinDir.create(recursive: true);
    }
    final ext = p.extension(pickedPath).toLowerCase();
    final safeExt = (ext == '.png' || ext == '.jpg' || ext == '.jpeg' || ext == '.webp')
        ? ext
        : '.jpg';
    final destPath = p.join(
      skinDir.path,
      'bg_${DateTime.now().millisecondsSinceEpoch}$safeExt',
    );
    await File(pickedPath).copy(destPath);

    // Clean up old custom background file
    if (_customBgPath != null && _customBgPath != destPath) {
      try {
        final old = File(_customBgPath!);
        if (await old.exists()) await old.delete();
      } catch (_) {}
    }

    _customBgPath = destPath;
    _hasCustomBgCached = true;
    _skinType = AppSkinType.customPhoto;
    await _save();
    notifyListeners();
    return true;
  }

  Future<void> clearCustomBackground() async {
    if (_customBgPath != null) {
      try {
        final old = File(_customBgPath!);
        if (await old.exists()) await old.delete();
      } catch (_) {}
    }
    _customBgPath = null;
    _hasCustomBgCached = false;
    if (_skinType == AppSkinType.customPhoto) {
      _skinType = AppSkinType.dark;
    }
    await _save();
    notifyListeners();
  }

  Map<String, dynamic> exportProfileMap() => {
        'skinType': _skinType.name,
        'accentColor': _accentColor.toARGB32(),
        'duoPrimary': _duoPrimary.toARGB32(),
        'duoSecondary': _duoSecondary.toARGB32(),
        'duoIntensity': _duoIntensity,
        'bgBlur': _bgBlur,
        'bgDim': _bgDim,
        'cardOpacity': _cardOpacity,
        'customBgPath': _customBgPath,
        'useCustomNotiCard': _useCustomNotiCard,
        'visualizerEnabled': _visualizerEnabled,
      };

  Future<void> importProfileMap(Map<String, dynamic> data) async {
    final typeName = data['skinType'] as String?;
    if (typeName != null) {
      final matched = AppSkinType.values.where((e) => e.name == typeName);
      if (matched.isNotEmpty) {
        _skinType = matched.first;
      }
    }
    final accentVal = (data['accentColor'] as num?)?.toInt();
    if (accentVal != null) _accentColor = Color(accentVal);
    final duoP = (data['duoPrimary'] as num?)?.toInt();
    if (duoP != null) _duoPrimary = Color(duoP);
    final duoS = (data['duoSecondary'] as num?)?.toInt();
    if (duoS != null) _duoSecondary = Color(duoS);
    final duoI = (data['duoIntensity'] as num?)?.toDouble();
    if (duoI != null) _duoIntensity = duoI.clamp(0.30, 1.0);
    final blur = (data['bgBlur'] as num?)?.toDouble();
    if (blur != null) _bgBlur = blur.clamp(0.0, 30.0);
    final dim = (data['bgDim'] as num?)?.toDouble();
    if (dim != null) _bgDim = dim.clamp(0.10, 0.85);
    final cardOp = (data['cardOpacity'] as num?)?.toDouble();
    if (cardOp != null) _cardOpacity = cardOp.clamp(0.06, 0.85);
    final bgPath = data['customBgPath'] as String?;
    if (bgPath != null && await File(bgPath).exists()) {
      _customBgPath = bgPath;
      _hasCustomBgCached = true;
    }
    if (data['useCustomNotiCard'] is bool) {
      _useCustomNotiCard = data['useCustomNotiCard'] as bool;
    }
    if (data['visualizerEnabled'] is bool) {
      _visualizerEnabled = data['visualizerEnabled'] as bool;
    }
    notifyListeners();
    await _save();
  }
}

