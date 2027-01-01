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

final _themeCache = <(AppThemeColor, Brightness), ThemeData>{};

/// Builds the application theme with crisp Apple-inspired neutral surfaces,
/// a single unified modal/overlay tint, and minimal Material chrome.
ThemeData buildAppTheme(AppThemeColor color, Brightness brightness) =>
    _themeCache.putIfAbsent((
      color,
      brightness,
    ), () => _buildAppTheme(color, brightness));

ThemeData _buildAppTheme(AppThemeColor color, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final neutral = ColorScheme.fromSeed(
    seedColor: Colors.grey,
    brightness: brightness,
    dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
  );
  final surface = dark ? const Color(0xff0e0e10) : const Color(0xfff2f2f7);
  final cardSurface = dark ? const Color(0xff1c1c1e) : Colors.white;
  final overlayColor = dark ? const Color(0xff242426) : const Color(0xfff9f9fb);
  final hairline = dark
      ? Colors.white.withValues(alpha: .09)
      : Colors.black.withValues(alpha: .075);

  final scheme = ColorScheme.fromSeed(
    seedColor: color.seed,
    brightness: brightness,
    surface: surface,
    surfaceDim: neutral.surfaceDim,
    surfaceBright: neutral.surfaceBright,
    surfaceContainerLowest: dark ? const Color(0xff161618) : Colors.white,
    surfaceContainerLow: cardSurface,
    surfaceContainer: dark ? const Color(0xff202022) : const Color(0xfff7f7fa),
    surfaceContainerHigh: overlayColor,
    surfaceContainerHighest: dark
        ? const Color(0xff2c2c2e)
        : const Color(0xffe9e9ef),
    onSurface: dark ? const Color(0xfff5f5f7) : const Color(0xff1c1c1e),
    onSurfaceVariant: dark ? const Color(0xff98989f) : const Color(0xff6e6e73),
    outline: dark
        ? Colors.white.withValues(alpha: .16)
        : Colors.black.withValues(alpha: .14),
    outlineVariant: hairline,
    inverseSurface: dark ? const Color(0xff2c2c2e) : const Color(0xff1c1c1e),
    onInverseSurface: const Color(0xfff5f5f7),
    surfaceTint: Colors.transparent,
  );

  final subtleOverlay = WidgetStateProperty.resolveWith<Color?>((states) {
    if (states.contains(WidgetState.disabled)) return Colors.transparent;
    if (states.contains(WidgetState.pressed)) {
      return dark
          ? Colors.white.withValues(alpha: .08)
          : Colors.black.withValues(alpha: .06);
    }
    if (states.contains(WidgetState.hovered) ||
        states.contains(WidgetState.focused)) {
      return dark
          ? Colors.white.withValues(alpha: .045)
          : Colors.black.withValues(alpha: .035);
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
    borderSide: BorderSide(color: scheme.primary, width: 1.4),
  );
  final errorInputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: scheme.error, width: 1.2),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    highlightColor: dark
        ? Colors.white.withValues(alpha: .06)
        : Colors.black.withValues(alpha: .04),
    hoverColor: dark
        ? Colors.white.withValues(alpha: .035)
        : Colors.black.withValues(alpha: .025),
    focusColor: scheme.primary.withValues(alpha: .10),
    scaffoldBackgroundColor: scheme.surface,
    fontFamily: '.AppleSystem',
    dividerTheme: DividerThemeData(color: hairline, thickness: 0.5, space: 0.5),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainerLow,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: hairline, width: 0.75),
      ),
    ),
    listTileTheme: ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      iconColor: scheme.onSurfaceVariant,
      titleTextStyle: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w500,
        color: scheme.onSurface,
        fontFamily: '.AppleSystem',
      ),
      subtitleTextStyle: TextStyle(
        fontSize: 13,
        color: scheme.onSurfaceVariant,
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
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: baseButtonStyle.copyWith(
        side: WidgetStatePropertyAll(BorderSide(color: hairline, width: 1)),
        backgroundColor: WidgetStatePropertyAll(
          dark
              ? Colors.white.withValues(alpha: .06)
              : Colors.black.withValues(alpha: .035),
        ),
        foregroundColor: WidgetStatePropertyAll(scheme.onSurface),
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
      side: BorderSide(color: scheme.outline, width: 1.4),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 4,
      thumbShape: const RoundSliderThumbShape(
        enabledThumbRadius: 8,
        elevation: 1.5,
        pressedElevation: 2.5,
      ),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      activeTrackColor: scheme.primary,
      inactiveTrackColor: dark
          ? Colors.white.withValues(alpha: .16)
          : Colors.black.withValues(alpha: .10),
      thumbColor: Colors.white,
      overlayColor: WidgetStateColor.resolveWith(
        (states) =>
            states.contains(WidgetState.dragged) ||
                states.contains(WidgetState.focused)
            ? scheme.primary.withValues(alpha: .14)
            : Colors.transparent,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: dark
          ? Colors.white.withValues(alpha: .10)
          : Colors.black.withValues(alpha: .07),
      borderRadius: BorderRadius.circular(999),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark
          ? Colors.white.withValues(alpha: .065)
          : Colors.black.withValues(alpha: .042),
      hoverColor: Colors.transparent,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: inputBorder,
      enabledBorder: inputBorder,
      disabledBorder: inputBorder,
      focusedBorder: focusedInputBorder,
      errorBorder: errorInputBorder,
      focusedErrorBorder: errorInputBorder,
      labelStyle: TextStyle(color: scheme.onSurfaceVariant, fontSize: 14),
      hintStyle: TextStyle(
        color: scheme.onSurfaceVariant.withValues(alpha: .72),
        fontSize: 14,
      ),
      helperStyle: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
    ),
    chipTheme: ChipThemeData(
      showCheckmark: false,
      shape: const StadiumBorder(),
      side: BorderSide(color: hairline, width: 0.8),
      backgroundColor: dark
          ? Colors.white.withValues(alpha: .07)
          : Colors.black.withValues(alpha: .04),
      selectedColor: scheme.primary.withValues(alpha: dark ? .24 : .14),
      labelStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: dark ? const Color(0xff2c2c2e) : const Color(0xff1c1c1e),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: Colors.white.withValues(alpha: .10),
          width: 0.7,
        ),
      ),
      textStyle: const TextStyle(
        color: Color(0xfff5f5f7),
        fontSize: 12,
        fontWeight: FontWeight.w500,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surface,
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (_) =>
          AppGlass.insetIcon(const Icon(SolarIconsOutline.arrowLeft, size: 20)),
      closeButtonIconBuilder: (_) =>
          AppGlass.insetIcon(const Icon(Icons.close, size: 20)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: overlayColor,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: overlayColor,
      modalBackgroundColor: overlayColor,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: overlayColor,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}

class AppThemeController extends ChangeNotifier {
  static const preferenceKey = 'theme_color';
  static const modePreferenceKey = 'theme_mode';
  AppThemeColor _color = AppThemeColor.springGreen;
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
          orElse: () => AppThemeColor.springGreen,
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
