import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_icons/solar_icons.dart';

enum AppThemeColor {
  springGreen('春叶绿', Color(0xff6fba2c)),
  blue('洒蓝', Color(0xff182876)),
  rouge('胭脂红', Color(0xff9d1f2f)),
  starGreen('星灰绿', Color(0xff003d37)),
  marsOrange('火星橙', Color(0xffeb6127)),
  crystalPurple('晶石紫', Color(0xff690dad)),
  mapleOrange('枫叶橙', Color(0xfff6ab00)),
  neonPink('霓虹粉', Color(0xffea6097));

  const AppThemeColor(this.label, this.seed);
  final String label;
  final Color seed;
}

/// "Acoustic Silk & Warm Hi-Fi" semantic color & material tokens for all 8
/// official themes across Light (warm gallery alabaster) and Dark (velvet
/// obsidian studio), matching the verified WCAG AA palette.
@immutable
class AppSilkColors extends ThemeExtension<AppSilkColors> {
  const AppSilkColors({
    required this.themeColor,
    required this.brightness,
    required this.bg,
    required this.bgSecondary,
    required this.bgGrouped,
    required this.bgCell,
    required this.bgElevated,
    required this.bgSidebar,
    required this.label,
    required this.label2,
    required this.label3,
    required this.separator,
    required this.separatorStrong,
    required this.fill,
    required this.fill2,
    required this.fill3,
    required this.fillHover,
    required this.fillActive,
    required this.accent,
    required this.accentFill,
    required this.accentText,
    required this.accentSoft,
    required this.accentSoftHover,
    required this.accentGlow,
    required this.accentMist,
    required this.accentGradientColors,
    required this.frostBg,
    required this.frostBgStrong,
    required this.frostBorder,
    required this.frostHighlight,
    required this.switchOff,
    required this.segmentSelected,
    required this.segmentTrack,
    required this.red,
    required this.redFill,
    required this.heart,
    required this.green,
    required this.orange,
  });

  final AppThemeColor themeColor;
  final Brightness brightness;
  final Color bg;
  final Color bgSecondary;
  final Color bgGrouped;
  final Color bgCell;
  final Color bgElevated;
  final Color bgSidebar;
  final Color label;
  final Color label2;
  final Color label3;
  final Color separator;
  final Color separatorStrong;
  final Color fill;
  final Color fill2;
  final Color fill3;
  final Color fillHover;
  final Color fillActive;
  final Color accent;
  final Color accentFill;
  final Color accentText;
  final Color accentSoft;
  final Color accentSoftHover;
  final Color accentGlow;
  final Color accentMist;
  final List<Color> accentGradientColors;
  final Color frostBg;
  final Color frostBgStrong;
  final Color frostBorder;
  final Color frostHighlight;
  final Color switchOff;
  final Color segmentSelected;
  final Color segmentTrack;
  final Color red;
  final Color redFill;
  final Color heart;
  final Color green;
  final Color orange;

  bool get isDark => brightness == Brightness.dark;

  /// Opaque blended mist color for ambient page gradients, preventing
  /// unpremultiplied alpha surges when interpolating toward opaque [bg].
  Color get ambientWashColor => Color.alphaBlend(accentMist, bg);

  /// Full vibrant theme gradient (icons, progress fills, rings, highlights).
  LinearGradient get accentGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: accentGradientColors,
    stops: const [0.0, 0.58, 1.0],
  );

  /// Satin WCAG AA-safe gradient for white-foreground primary CTA pills.
  LinearGradient get primaryButtonGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color.lerp(accentFill, accent, 0.28)!,
      accentFill,
      Color.lerp(accentFill, Colors.black, 0.10)!,
    ],
    stops: const [0.0, 0.56, 1.0],
  );

  /// Luminous theme-tinted silk active chip / tab capsule gradient.
  LinearGradient get chipActiveGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: isDark
        ? [
            Color.lerp(bgCell, accent, 0.24)!,
            Color.lerp(bgCell, accent, 0.12)!,
          ]
        : [
            Color.lerp(Colors.white, accent, 0.14)!,
            Color.lerp(Colors.white, accent, 0.06)!,
          ],
  );

  Color get chipActiveBorder =>
      accent.withValues(alpha: isDark ? 0.38 : 0.26);

  List<BoxShadow> get chipActiveShadows => [
    BoxShadow(
      color: accentGlow.withValues(alpha: isDark ? 0.28 : 0.20),
      blurRadius: 14,
      spreadRadius: -4,
      offset: const Offset(0, 5),
    ),
    if (!isDark)
      BoxShadow(
        color: const Color(0xff18120c).withValues(alpha: 0.04),
        blurRadius: 2,
        offset: const Offset(0, 1),
      ),
  ];

  /// Luminous theme-tinted navigation capsule for sidebar & mobile tab bar.
  LinearGradient get navPillGradient => LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: isDark
        ? [Color.lerp(bgCell, accent, 0.19)!, bgCell]
        : [Color.lerp(Colors.white, accent, 0.12)!, Colors.white],
    stops: const [0.0, 0.74],
  );

  Color get navPillBorder => isDark
      ? Color.lerp(
          const Color(0xfffffcf5).withValues(alpha: 0.08),
          accent,
          0.32,
        )!
      : Color.lerp(
          const Color(0xff1c1814).withValues(alpha: 0.06),
          accent,
          0.22,
        )!;

  List<BoxShadow> get navPillShadows => [
    BoxShadow(
      color: accentGlow.withValues(alpha: isDark ? 0.26 : 0.18),
      blurRadius: 12,
      spreadRadius: -4,
      offset: const Offset(0, 4),
    ),
    if (!isDark)
      BoxShadow(
        color: const Color(0xff18120c).withValues(alpha: 0.04),
        blurRadius: 2,
        offset: const Offset(0, 1),
      ),
  ];

  /// Symmetric top-lit theme silk capsule for the centered mobile bottom bar.
  LinearGradient get mobileNavPillGradient => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: isDark
        ? [
            Color.lerp(bgElevated, accent, 0.24)!.withValues(alpha: 0.92),
            Color.lerp(bgCell, accent, 0.14)!.withValues(alpha: 0.86),
          ]
        : [
            Color.lerp(Colors.white, accent, 0.08)!.withValues(alpha: 0.96),
            Color.lerp(Colors.white, accent, 0.16)!.withValues(alpha: 0.90),
          ],
  );

  Color get mobileNavPillBorder =>
      accent.withValues(alpha: isDark ? 0.28 : 0.18);

  List<BoxShadow> get mobileNavPillShadows => [
    BoxShadow(
      color: accentGlow.withValues(alpha: isDark ? 0.22 : 0.14),
      blurRadius: 10,
      spreadRadius: -3,
      offset: const Offset(0, 3),
    ),
    if (!isDark)
      BoxShadow(
        color: const Color(0xff18120c).withValues(alpha: 0.03),
        blurRadius: 3,
        offset: const Offset(0, 1),
      ),
  ];

  List<BoxShadow> get dockShadows => isDark
      ? [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.54),
            blurRadius: 36,
            offset: const Offset(0, 14),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.30),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ]
      : [
          BoxShadow(
            color: const Color(0xff18120c).withValues(alpha: 0.11),
            blurRadius: 32,
            spreadRadius: -6,
            offset: const Offset(0, 12),
          ),
          BoxShadow(
            color: const Color(0xff18120c).withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ];

  List<BoxShadow> get popoverShadows => isDark
      ? [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.60),
            blurRadius: 42,
            offset: const Offset(0, 16),
          ),
        ]
      : [
          BoxShadow(
            color: const Color(0xff18120c).withValues(alpha: 0.14),
            blurRadius: 36,
            spreadRadius: -6,
            offset: const Offset(0, 14),
          ),
          BoxShadow(
            color: const Color(0xff18120c).withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ];

  static AppSilkColors resolve(AppThemeColor color, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    if (!dark) {
      final (
        bg,
        bgGrouped,
        bgSidebar,
        accent,
        accentFill,
        accentText,
        accentSoft,
        accentSoftHover,
        accentGlow,
        accentMist,
        grad,
      ) = switch (color) {
        AppThemeColor.rouge => (
          const Color(0xfffaf9f6),
          const Color(0xfff4f2ed),
          const Color(0xdbf7f5f0),
          const Color(0xffd92b43),
          const Color(0xffc21e36),
          const Color(0xffb21930),
          const Color(0x1ad92b43),
          const Color(0x29d92b43),
          const Color(0x4dd92b43),
          const Color(0x11d92b43),
          const [Color(0xfff04352), Color(0xffc81e3a), Color(0xfff0654a)],
        ),
        AppThemeColor.springGreen => (
          const Color(0xfff7faf6),
          const Color(0xfff1f5ef),
          const Color(0xdbf2f7f0),
          const Color(0xff4c9a18),
          const Color(0xff35760c),
          const Color(0xff2c6509),
          const Color(0x1c4c9a18),
          const Color(0x2e4c9a18),
          const Color(0x4d4c9a18),
          const Color(0x146fba2c),
          const [Color(0xff6fba2c), Color(0xff3d8e1a), Color(0xff249b63)],
        ),
        AppThemeColor.blue => (
          const Color(0xfff6f8fc),
          const Color(0xffeff2f8),
          const Color(0xdbf0f4fb),
          const Color(0xff2a4cc8),
          const Color(0xff1f3da8),
          const Color(0xff1c3696),
          const Color(0x1a2a4cc8),
          const Color(0x2b2a4cc8),
          const Color(0x472a4cc8),
          const Color(0x122a4cc8),
          const [Color(0xff3b66e8), Color(0xff1e3aa8), Color(0xff1982c4)],
        ),
        AppThemeColor.starGreen => (
          const Color(0xfff5f9f8),
          const Color(0xffedf4f2),
          const Color(0xdbebf6f4),
          const Color(0xff0d7a6c),
          const Color(0xff086357),
          const Color(0xff06594e),
          const Color(0x1a0d7a6c),
          const Color(0x2b0d7a6c),
          const Color(0x470d7a6c),
          const Color(0x120d7a6c),
          const [Color(0xff159484), Color(0xff065c52), Color(0xff1d8a8a)],
        ),
        AppThemeColor.marsOrange => (
          const Color(0xfffbf8f5),
          const Color(0xfff5f0ea),
          const Color(0xdbf8f3ed),
          const Color(0xffd94f18),
          const Color(0xffba400f),
          const Color(0xffa5370b),
          const Color(0x1ad94f18),
          const Color(0x2bd94f18),
          const Color(0x4dd94f18),
          const Color(0x12eb6127),
          const [Color(0xfff26829), Color(0xffcc4312), Color(0xfff59528)],
        ),
        AppThemeColor.crystalPurple => (
          const Color(0xfff9f7fc),
          const Color(0xfff2eef8),
          const Color(0xdbf5f1fa),
          const Color(0xff8228cc),
          const Color(0xff6c1cb0),
          const Color(0xff6217a1),
          const Color(0x1a8228cc),
          const Color(0x2b8228cc),
          const Color(0x4a8228cc),
          const Color(0x128228cc),
          const [Color(0xff983ee8), Color(0xff6d1ab5), Color(0xffc034b8)],
        ),
        AppThemeColor.mapleOrange => (
          const Color(0xfffbf9f4),
          const Color(0xfff5f1e7),
          const Color(0xdbf9f5ec),
          const Color(0xffba7a00),
          const Color(0xff946000),
          const Color(0xff855500),
          const Color(0x1cba7a00),
          const Color(0x2eba7a00),
          const Color(0x4dd69000),
          const Color(0x14f6ab00),
          const [Color(0xffe09600), Color(0xffb56e00), Color(0xffd96b14)],
        ),
        AppThemeColor.neonPink => (
          const Color(0xfffcf7f9),
          const Color(0xfff6edf1),
          const Color(0xdbfaf1f5),
          const Color(0xffcf3475),
          const Color(0xffb42260),
          const Color(0xffa11c55),
          const Color(0x1acf3475),
          const Color(0x2bcf3475),
          const Color(0x4acf3475),
          const Color(0x12ea6097),
          const [Color(0xffea5a94), Color(0xffbf2264), Color(0xffe85872)],
        ),
      };
      return AppSilkColors(
        themeColor: color,
        brightness: brightness,
        bg: bg,
        bgSecondary: const Color(0xfff2f0eb),
        bgGrouped: bgGrouped,
        bgCell: Colors.white,
        bgElevated: const Color(0xfffaf9f6),
        bgSidebar: bgSidebar,
        label: const Color(0xff151311),
        label2: const Color(0xc236312c),
        label3: const Color(0x5c36312c),
        separator: const Color(0x141c1814),
        separatorStrong: const Color(0x241c1814),
        fill: const Color(0x1c1c1814),
        fill2: const Color(0x0f1c1814),
        fill3: const Color(0x0a1c1814),
        fillHover: const Color(0x0d1c1814),
        fillActive: const Color(0x161c1814),
        accent: accent,
        accentFill: accentFill,
        accentText: accentText,
        accentSoft: accentSoft,
        accentSoftHover: accentSoftHover,
        accentGlow: accentGlow,
        accentMist: accentMist,
        accentGradientColors: grad,
        frostBg: const Color(0xc7fcfbf8),
        frostBgStrong: const Color(0xe8fdfcfa),
        frostBorder: const Color(0x141c1814),
        frostHighlight: const Color(0xebffffff),
        switchOff: const Color(0xffe2dfd9),
        segmentSelected: Colors.white,
        segmentTrack: const Color(0x111c1814),
        red: const Color(0xffe03140),
        redFill: const Color(0xffc9202e),
        heart: const Color(0xffe02448),
        green: const Color(0xff24a148),
        orange: const Color(0xffe06d1a),
      );
    }

    // Dark Mode — Velvet Obsidian Studio with 1% theme undertone
    final (
      bg,
      bgCell,
      bgSidebar,
      accent,
      accentFill,
      accentText,
      accentSoft,
      accentSoftHover,
      accentGlow,
      accentMist,
      grad,
    ) = switch (color) {
      AppThemeColor.rouge => (
        const Color(0xff0c0b0e),
        const Color(0xff17161b),
        const Color(0xdb0f0e12),
        const Color(0xffff5468),
        const Color(0xffc62038),
        const Color(0xffff7a8a),
        const Color(0x26ff5468),
        const Color(0x3bff5468),
        const Color(0x5cff5468),
        const Color(0x1eff5468),
        const [Color(0xffff5864), Color(0xffdc2442), Color(0xffff7a59)],
      ),
      AppThemeColor.springGreen => (
        const Color(0xff0b0e0b),
        const Color(0xff151a15),
        const Color(0xe00d110d),
        const Color(0xff7fd442),
        const Color(0xff35760c),
        const Color(0xff94e259),
        const Color(0x267fd442),
        const Color(0x3b7fd442),
        const Color(0x577fd442),
        const Color(0x206fba2c),
        const [Color(0xff7fd442), Color(0xff44b53a), Color(0xff25b87a)],
      ),
      AppThemeColor.blue => (
        const Color(0xff0a0c12),
        const Color(0xff141721),
        const Color(0xe00d0f16),
        const Color(0xff7498ff),
        const Color(0xff2748bf),
        const Color(0xff95b2ff),
        const Color(0x297498ff),
        const Color(0x3d7498ff),
        const Color(0x5c7498ff),
        const Color(0x22547cff),
        const [Color(0xff6b91ff), Color(0xff3b63e6), Color(0xff38bdf8)],
      ),
      AppThemeColor.starGreen => (
        const Color(0xff090e0d),
        const Color(0xff131c1a),
        const Color(0xe00b1110),
        const Color(0xff42cbb8),
        const Color(0xff0c6e61),
        const Color(0xff66decd),
        const Color(0x2642cbb8),
        const Color(0x3b42cbb8),
        const Color(0x5742cbb8),
        const Color(0x202db9a6),
        const [Color(0xff3fd4bf), Color(0xff109e8c), Color(0xff2dd4bf)],
      ),
      AppThemeColor.marsOrange => (
        const Color(0xff0f0c0a),
        const Color(0xff1b1613),
        const Color(0xe0120e0c),
        const Color(0xffff864c),
        const Color(0xffba400f),
        const Color(0xffffa273),
        const Color(0x29ff864c),
        const Color(0x3dff864c),
        const Color(0x5cff864c),
        const Color(0x22eb6127),
        const [Color(0xffff7e42), Color(0xffe04d18), Color(0xfff5a638)],
      ),
      AppThemeColor.crystalPurple => (
        const Color(0xff0d0a11),
        const Color(0xff18141f),
        const Color(0xe0100d15),
        const Color(0xffc584ff),
        const Color(0xff7822bf),
        const Color(0xffd7a8ff),
        const Color(0x29c584ff),
        const Color(0x3dc584ff),
        const Color(0x5cc584ff),
        const Color(0x229a48e8),
        const [Color(0xffb870ff), Color(0xff872ed6), Color(0xffdf5cd4)],
      ),
      AppThemeColor.mapleOrange => (
        const Color(0xff0f0d09),
        const Color(0xff1a1712),
        const Color(0xe012100b),
        const Color(0xfff7be38),
        const Color(0xff966200),
        const Color(0xfffbd068),
        const Color(0x29f7be38),
        const Color(0x3df7be38),
        const Color(0x57f7be38),
        const Color(0x1ef6ab00),
        const [Color(0xfff6b828), Color(0xffcf8208), Color(0xffed8024)],
      ),
      AppThemeColor.neonPink => (
        const Color(0xff0f0a0d),
        const Color(0xff1b1418),
        const Color(0xe0120c10),
        const Color(0xffff7ab0),
        const Color(0xffb82362),
        const Color(0xffff99c2),
        const Color(0x29ff7ab0),
        const Color(0x3dff7ab0),
        const Color(0x5cff7ab0),
        const Color(0x22ea6097),
        const [Color(0xffff70a8), Color(0xffd42b72), Color(0xffff7388)],
      ),
    };
    return AppSilkColors(
      themeColor: color,
      brightness: brightness,
      bg: bg,
      bgSecondary: const Color(0xff141318),
      bgGrouped: bg,
      bgCell: bgCell,
      bgElevated: const Color(0xff1f1e24),
      bgSidebar: bgSidebar,
      label: const Color(0xfff6f4f0),
      label2: const Color(0xadeeeae4),
      label3: const Color(0x52eeeae4),
      separator: const Color(0x14fffcf5),
      separatorStrong: const Color(0x24fffcf5),
      fill: const Color(0x24fffcf5),
      fill2: const Color(0x16fffcf5),
      fill3: const Color(0x0cfffcf5),
      fillHover: const Color(0x11fffcf5),
      fillActive: const Color(0x1cfffcf5),
      accent: accent,
      accentFill: accentFill,
      accentText: accentText,
      accentSoft: accentSoft,
      accentSoftHover: accentSoftHover,
      accentGlow: accentGlow,
      accentMist: accentMist,
      accentGradientColors: grad,
      frostBg: const Color(0xc7151419),
      frostBgStrong: const Color(0xe819181e),
      frostBorder: const Color(0x17fffcf5),
      frostHighlight: const Color(0x14fffcf5),
      switchOff: const Color(0xff35333a),
      segmentSelected: const Color(0xff2a2830),
      segmentTrack: const Color(0x17fffcf5),
      red: const Color(0xffff5460),
      redFill: const Color(0xffc92032),
      heart: const Color(0xffff5c72),
      green: const Color(0xff30d158),
      orange: const Color(0xffff9f0a),
    );
  }

  @override
  AppSilkColors copyWith({
    AppThemeColor? themeColor,
    Brightness? brightness,
    Color? bg,
    Color? bgSecondary,
    Color? bgGrouped,
    Color? bgCell,
    Color? bgElevated,
    Color? bgSidebar,
    Color? label,
    Color? label2,
    Color? label3,
    Color? separator,
    Color? separatorStrong,
    Color? fill,
    Color? fill2,
    Color? fill3,
    Color? fillHover,
    Color? fillActive,
    Color? accent,
    Color? accentFill,
    Color? accentText,
    Color? accentSoft,
    Color? accentSoftHover,
    Color? accentGlow,
    Color? accentMist,
    List<Color>? accentGradientColors,
    Color? frostBg,
    Color? frostBgStrong,
    Color? frostBorder,
    Color? frostHighlight,
    Color? switchOff,
    Color? segmentSelected,
    Color? segmentTrack,
    Color? red,
    Color? redFill,
    Color? heart,
    Color? green,
    Color? orange,
  }) => AppSilkColors(
    themeColor: themeColor ?? this.themeColor,
    brightness: brightness ?? this.brightness,
    bg: bg ?? this.bg,
    bgSecondary: bgSecondary ?? this.bgSecondary,
    bgGrouped: bgGrouped ?? this.bgGrouped,
    bgCell: bgCell ?? this.bgCell,
    bgElevated: bgElevated ?? this.bgElevated,
    bgSidebar: bgSidebar ?? this.bgSidebar,
    label: label ?? this.label,
    label2: label2 ?? this.label2,
    label3: label3 ?? this.label3,
    separator: separator ?? this.separator,
    separatorStrong: separatorStrong ?? this.separatorStrong,
    fill: fill ?? this.fill,
    fill2: fill2 ?? this.fill2,
    fill3: fill3 ?? this.fill3,
    fillHover: fillHover ?? this.fillHover,
    fillActive: fillActive ?? this.fillActive,
    accent: accent ?? this.accent,
    accentFill: accentFill ?? this.accentFill,
    accentText: accentText ?? this.accentText,
    accentSoft: accentSoft ?? this.accentSoft,
    accentSoftHover: accentSoftHover ?? this.accentSoftHover,
    accentGlow: accentGlow ?? this.accentGlow,
    accentMist: accentMist ?? this.accentMist,
    accentGradientColors: accentGradientColors ?? this.accentGradientColors,
    frostBg: frostBg ?? this.frostBg,
    frostBgStrong: frostBgStrong ?? this.frostBgStrong,
    frostBorder: frostBorder ?? this.frostBorder,
    frostHighlight: frostHighlight ?? this.frostHighlight,
    switchOff: switchOff ?? this.switchOff,
    segmentSelected: segmentSelected ?? this.segmentSelected,
    segmentTrack: segmentTrack ?? this.segmentTrack,
    red: red ?? this.red,
    redFill: redFill ?? this.redFill,
    heart: heart ?? this.heart,
    green: green ?? this.green,
    orange: orange ?? this.orange,
  );

  @override
  AppSilkColors lerp(ThemeExtension<AppSilkColors>? other, double t) {
    if (other is! AppSilkColors) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppSilkColors(
      themeColor: t < 0.5 ? themeColor : other.themeColor,
      brightness: t < 0.5 ? brightness : other.brightness,
      bg: mix(bg, other.bg),
      bgSecondary: mix(bgSecondary, other.bgSecondary),
      bgGrouped: mix(bgGrouped, other.bgGrouped),
      bgCell: mix(bgCell, other.bgCell),
      bgElevated: mix(bgElevated, other.bgElevated),
      bgSidebar: mix(bgSidebar, other.bgSidebar),
      label: mix(label, other.label),
      label2: mix(label2, other.label2),
      label3: mix(label3, other.label3),
      separator: mix(separator, other.separator),
      separatorStrong: mix(separatorStrong, other.separatorStrong),
      fill: mix(fill, other.fill),
      fill2: mix(fill2, other.fill2),
      fill3: mix(fill3, other.fill3),
      fillHover: mix(fillHover, other.fillHover),
      fillActive: mix(fillActive, other.fillActive),
      accent: mix(accent, other.accent),
      accentFill: mix(accentFill, other.accentFill),
      accentText: mix(accentText, other.accentText),
      accentSoft: mix(accentSoft, other.accentSoft),
      accentSoftHover: mix(accentSoftHover, other.accentSoftHover),
      accentGlow: mix(accentGlow, other.accentGlow),
      accentMist: mix(accentMist, other.accentMist),
      accentGradientColors: [
        for (var i = 0; i < 3; i++)
          mix(accentGradientColors[i], other.accentGradientColors[i]),
      ],
      frostBg: mix(frostBg, other.frostBg),
      frostBgStrong: mix(frostBgStrong, other.frostBgStrong),
      frostBorder: mix(frostBorder, other.frostBorder),
      frostHighlight: mix(frostHighlight, other.frostHighlight),
      switchOff: mix(switchOff, other.switchOff),
      segmentSelected: mix(segmentSelected, other.segmentSelected),
      segmentTrack: mix(segmentTrack, other.segmentTrack),
      red: mix(red, other.red),
      redFill: mix(redFill, other.redFill),
      heart: mix(heart, other.heart),
      green: mix(green, other.green),
      orange: mix(orange, other.orange),
    );
  }
}

extension AppSilkThemeExtension on ThemeData {
  AppSilkColors get silk =>
      extension<AppSilkColors>() ??
      AppSilkColors.resolve(AppThemeColor.crystalPurple, brightness);
}

extension AppSilkBuildContext on BuildContext {
  AppSilkColors get silk => Theme.of(this).silk;
}

final _themeCache = <(AppThemeColor, Brightness), ThemeData>{};

/// Builds the "Acoustic Silk & Warm Hi-Fi" application theme with subtle theme
/// canvas undertones, lightweight frosted overlay surfaces, and crisp contrast.
ThemeData buildAppTheme(AppThemeColor color, Brightness brightness) =>
    _themeCache.putIfAbsent((
      color,
      brightness,
    ), () => _buildAppTheme(color, brightness));

ThemeData _buildAppTheme(AppThemeColor color, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final silk = AppSilkColors.resolve(color, brightness);
  final neutral = ColorScheme.fromSeed(
    seedColor: Colors.grey,
    brightness: brightness,
    dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
  );
  final hairline = silk.separator;

  final scheme = ColorScheme.fromSeed(
    seedColor: color.seed,
    brightness: brightness,
    primary: dark ? silk.accent : silk.accentFill,
    onPrimary: dark ? const Color(0xff121114) : Colors.white,
    primaryContainer: silk.accentSoft,
    onPrimaryContainer: silk.accentText,
    surface: silk.bg,
    surfaceDim: neutral.surfaceDim,
    surfaceBright: neutral.surfaceBright,
    surfaceContainerLowest: dark ? const Color(0xff121116) : Colors.white,
    surfaceContainerLow: silk.bgCell,
    surfaceContainer: silk.bgGrouped,
    surfaceContainerHigh: silk.bgElevated,
    surfaceContainerHighest: dark
        ? const Color(0xff2a2830)
        : const Color(0xffeae7e1),
    onSurface: silk.label,
    onSurfaceVariant: silk.label2,
    outline: silk.separatorStrong,
    outlineVariant: hairline,
    error: silk.red,
    onError: Colors.white,
    inverseSurface: dark ? const Color(0xff2a2830) : const Color(0xff181614),
    onInverseSurface: const Color(0xfffaf9f6),
    surfaceTint: Colors.transparent,
  );

  final subtleOverlay = WidgetStateProperty.resolveWith<Color?>((states) {
    if (states.contains(WidgetState.disabled)) return Colors.transparent;
    if (states.contains(WidgetState.pressed)) return silk.fillActive;
    if (states.contains(WidgetState.hovered) ||
        states.contains(WidgetState.focused)) {
      return silk.fillHover;
    }
    return Colors.transparent;
  });

  final buttonShape = WidgetStatePropertyAll<OutlinedBorder>(
    RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
  );
  final buttonTextStyle = WidgetStatePropertyAll<TextStyle>(
    const TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.1,
    ),
  );

  final baseButtonStyle = ButtonStyle(
    overlayColor: subtleOverlay,
    splashFactory: NoSplash.splashFactory,
    elevation: const WidgetStatePropertyAll(0),
    shadowColor: const WidgetStatePropertyAll(Colors.transparent),
    shape: buttonShape,
    textStyle: buttonTextStyle,
  );

  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: hairline, width: 0.9),
  );
  final focusedInputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: silk.accent, width: 1.5),
  );
  final errorInputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: silk.red, width: 1.2),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    extensions: [silk],
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    highlightColor: silk.fillActive,
    hoverColor: silk.fillHover,
    focusColor: silk.accentSoft,
    scaffoldBackgroundColor: silk.bg,
    fontFamily: '.AppleSystem',
    dividerTheme: DividerThemeData(color: hairline, thickness: 0.5, space: 0.5),
    cardTheme: CardThemeData(
      color: silk.bgCell,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: hairline, width: 0.75),
      ),
    ),
    listTileTheme: ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      iconColor: silk.label2,
      titleTextStyle: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w500,
        color: silk.label,
        fontFamily: '.AppleSystem',
      ),
      subtitleTextStyle: TextStyle(
        fontSize: 13,
        color: silk.label2,
        fontFamily: '.AppleSystem',
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        overlayColor: subtleOverlay,
        splashFactory: NoSplash.splashFactory,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: baseButtonStyle.copyWith(
        foregroundColor: dark
            ? WidgetStateProperty.resolveWith<Color?>(
                (states) => states.contains(WidgetState.disabled)
                    ? null
                    : scheme.onSurface,
              )
            : null,
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(0, 38)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: baseButtonStyle.copyWith(
        backgroundColor: WidgetStatePropertyAll(silk.accentFill),
        foregroundColor: const WidgetStatePropertyAll(Colors.white),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: baseButtonStyle.copyWith(
        side: WidgetStatePropertyAll(BorderSide(color: hairline, width: 1)),
        backgroundColor: WidgetStatePropertyAll(silk.fill2),
        foregroundColor: WidgetStatePropertyAll(silk.label),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
      ),
    ),
    menuButtonTheme: MenuButtonThemeData(
      style: ButtonStyle(
        overlayColor: subtleOverlay,
        splashFactory: NoSplash.splashFactory,
      ),
    ),
    switchTheme: SwitchThemeData(overlayColor: subtleOverlay),
    checkboxTheme: CheckboxThemeData(
      overlayColor: subtleOverlay,
      shape: const CircleBorder(),
      side: BorderSide(color: silk.separatorStrong, width: 1.4),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 4,
      thumbShape: const RoundSliderThumbShape(
        enabledThumbRadius: 7.5,
        elevation: 1.5,
        pressedElevation: 2.5,
      ),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 15),
      activeTrackColor: silk.accent,
      inactiveTrackColor: silk.fill,
      thumbColor: Colors.white,
      overlayColor: WidgetStateColor.resolveWith(
        (states) =>
            states.contains(WidgetState.dragged) ||
                states.contains(WidgetState.focused)
            ? silk.accentSoft
            : Colors.transparent,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: silk.accent,
      linearTrackColor: silk.fill2,
      borderRadius: BorderRadius.circular(999),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: silk.fill2,
      hoverColor: Colors.transparent,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: inputBorder,
      enabledBorder: inputBorder,
      disabledBorder: inputBorder,
      focusedBorder: focusedInputBorder,
      errorBorder: errorInputBorder,
      focusedErrorBorder: errorInputBorder,
      labelStyle: TextStyle(color: silk.label2, fontSize: 14),
      hintStyle: TextStyle(color: silk.label2.withValues(alpha: .72), fontSize: 14),
      helperStyle: TextStyle(color: silk.label2, fontSize: 12),
    ),
    chipTheme: ChipThemeData(
      showCheckmark: false,
      shape: const StadiumBorder(),
      side: BorderSide(color: hairline, width: 0.8),
      backgroundColor: silk.fill2,
      selectedColor: silk.accentSoft,
      labelStyle: TextStyle(
        color: silk.label,
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: dark ? const Color(0xff2a2830) : const Color(0xff181614),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: Colors.white.withValues(alpha: .10),
          width: 0.7,
        ),
      ),
      textStyle: const TextStyle(
        color: Color(0xfffaf9f6),
        fontSize: 12,
        fontWeight: FontWeight.w500,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.transparent,
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (_) =>
          AppGlass.insetIcon(const Icon(SolarIconsOutline.arrowLeft, size: 19)),
      closeButtonIconBuilder: (_) =>
          AppGlass.insetIcon(const Icon(Icons.close, size: 19)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: silk.bgElevated,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: silk.bgElevated,
      modalBackgroundColor: silk.bgElevated,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: silk.bgElevated,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}

class AppThemeController extends ChangeNotifier {
  static const preferenceKey = 'theme_color';
  static const modePreferenceKey = 'theme_mode';
  static const defaultColor = AppThemeColor.crystalPurple;
  AppThemeColor _color = defaultColor;
  ThemeMode _mode = ThemeMode.system;
  bool _colorChanged = false;
  bool _modeChanged = false;
  bool _disposed = false;

  AppThemeColor get color => _color;
  ThemeMode get mode => _mode;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    if (_disposed) return;
    final previousColor = _color;
    final previousMode = _mode;
    if (!_colorChanged) {
      final saved = prefs.getString(preferenceKey);
      _color = switch (saved) {
        'lavender' => AppThemeColor.crystalPurple,
        'ocean' => AppThemeColor.blue,
        'mint' => AppThemeColor.springGreen,
        'coral' => AppThemeColor.marsOrange,
        'rose' => AppThemeColor.neonPink,
        'amber' => AppThemeColor.mapleOrange,
        _ => AppThemeColor.values.firstWhere(
          (color) => color.name == saved,
          orElse: () => defaultColor,
        ),
      };
    }
    if (!_modeChanged) {
      final saved = prefs.getString(modePreferenceKey);
      _mode = ThemeMode.values.firstWhere(
        (mode) => mode.name == saved,
        orElse: () => ThemeMode.system,
      );
    }
    if (_color != previousColor || _mode != previousMode) {
      notifyListeners();
    }
  }

  Future<void> select(AppThemeColor color) async {
    _colorChanged = true;
    if (_color != color) {
      _color = color;
      notifyListeners();
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(preferenceKey, color.name);
  }

  Future<void> selectMode(ThemeMode mode) async {
    _modeChanged = true;
    if (_mode != mode) {
      _mode = mode;
      notifyListeners();
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(modePreferenceKey, mode.name);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
