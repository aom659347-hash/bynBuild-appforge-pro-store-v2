import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppThemePreset {
  final String id;
  final String nameAr;
  final Color bgDark;
  final Color bgMid;
  final Color bgDeep;
  final Color accent;
  final Color accentBright;
  final Color onAccent;
  final Color cardBorder;
  final Color cardFill;

  const AppThemePreset({
    required this.id,
    required this.nameAr,
    required this.bgDark,
    required this.bgMid,
    required this.bgDeep,
    required this.accent,
    required this.accentBright,
    required this.onAccent,
    required this.cardBorder,
    required this.cardFill,
  });
}

class AppThemeController {
  static const _kThemeKey = 'appforge_theme_preset_v14';

  static const List<AppThemePreset> presets = [
    AppThemePreset(
      id: 'emerald',
      nameAr: 'الأخضر الزمردي',
      bgDark: Color(0xFF060B09),
      bgMid: Color(0xFF0E1714),
      bgDeep: Color(0xFF09241B),
      accent: Color(0xFF10B981),
      accentBright: Color(0xFF6EE7B7),
      onAccent: Color(0xFF051811),
      cardBorder: Color(0x4010B981),
      cardFill: Color(0xCC0E1815),
    ),
    AppThemePreset(
      id: 'gold',
      nameAr: 'الذهبي الفاخر',
      bgDark: Color(0xFF070709),
      bgMid: Color(0xFF111116),
      bgDeep: Color(0xFF1A1508),
      accent: Color(0xFFD4AF37),
      accentBright: Color(0xFFF3D27A),
      onAccent: Color(0xFF0B0A08),
      cardBorder: Color(0x3CD4AF37),
      cardFill: Color(0xCC131318),
    ),
    AppThemePreset(
      id: 'sapphire',
      nameAr: 'الأزرق الملكي',
      bgDark: Color(0xFF060911),
      bgMid: Color(0xFF0F1624),
      bgDeep: Color(0xFF0B1F3A),
      accent: Color(0xFF3B82F6),
      accentBright: Color(0xFF7DD3FC),
      onAccent: Color(0xFF06101F),
      cardBorder: Color(0x403B82F6),
      cardFill: Color(0xCC101726),
    ),
    AppThemePreset(
      id: 'amethyst',
      nameAr: 'البنفسجي الفخم',
      bgDark: Color(0xFF09070F),
      bgMid: Color(0xFF141020),
      bgDeep: Color(0xFF211238),
      accent: Color(0xFFA855F7),
      accentBright: Color(0xFFD8B4FE),
      onAccent: Color(0xFF12071E),
      cardBorder: Color(0x40A855F7),
      cardFill: Color(0xCC151122),
    ),
    AppThemePreset(
      id: 'ruby',
      nameAr: 'الأحمر الياقوتي',
      bgDark: Color(0xFF0C0708),
      bgMid: Color(0xFF191012),
      bgDeep: Color(0xFF2B0E14),
      accent: Color(0xFFEF4444),
      accentBright: Color(0xFFFCA5A5),
      onAccent: Color(0xFF1C0505),
      cardBorder: Color(0x40EF4444),
      cardFill: Color(0xCC191114),
    ),
    AppThemePreset(
      id: 'sunset',
      nameAr: 'البرتقالي الناري',
      bgDark: Color(0xFF0B0806),
      bgMid: Color(0xFF18120E),
      bgDeep: Color(0xFF2A180B),
      accent: Color(0xFFF97316),
      accentBright: Color(0xFFFDBA74),
      onAccent: Color(0xFF1A0B03),
      cardBorder: Color(0x40F97316),
      cardFill: Color(0xCC18130F),
    ),
    AppThemePreset(
      id: 'cyber_cyan',
      nameAr: 'السماوي السيبراني',
      bgDark: Color(0xFF040B0E),
      bgMid: Color(0xFF0A1820),
      bgDeep: Color(0xFF072836),
      accent: Color(0xFF06B6D4),
      accentBright: Color(0xFF67E8F9),
      onAccent: Color(0xFF041418),
      cardBorder: Color(0x4506B6D4),
      cardFill: Color(0xCC0A1921),
    ),
    AppThemePreset(
      id: 'obsidian_mint',
      nameAr: 'أوبسيديان نيون',
      bgDark: Color(0xFF050608),
      bgMid: Color(0xFF0D1117),
      bgDeep: Color(0xFF0B2220),
      accent: Color(0xFF2DD4BF),
      accentBright: Color(0xFF99F6E4),
      onAccent: Color(0xFF041514),
      cardBorder: Color(0x452DD4BF),
      cardFill: Color(0xCC0E141B),
    ),
  ];

  static final ValueNotifier<AppThemePreset> notifier =
      ValueNotifier<AppThemePreset>(presets.first);

  static AppThemePreset get current => notifier.value;

  static Future<void> loadSavedTheme() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(_kThemeKey) ?? 'emerald';
    final found = presets.firstWhere(
      (p) => p.id == id,
      orElse: () => presets.first,
    );
    notifier.value = found;
  }

  static Future<void> setTheme(String id) async {
    final found = presets.firstWhere(
      (p) => p.id == id,
      orElse: () => presets.first,
    );
    notifier.value = found;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kThemeKey, found.id);
  }
}
