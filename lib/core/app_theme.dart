import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_icons/solar_icons.dart';

enum AppThemeColor {
  lavender('薰衣草', Color(0xff7563b8)),
  ocean('海洋蓝', Color(0xff3979b9)),
  mint('薄荷绿', Color(0xff388b78)),
  coral('珊瑚橙', Color(0xffc96b50)),
  rose('玫瑰粉', Color(0xffb85f83)),
  amber('琥珀金', Color(0xffa77a32));

  const AppThemeColor(this.label, this.seed);
  final String label;
  final Color seed;
}

final _themeCache = <(AppThemeColor, Brightness), ThemeData>{};

/// Builds the application theme with neutral surfaces and the selected accent.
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
  final scheme = ColorScheme.fromSeed(
    seedColor: color.seed,
    brightness: brightness,
    surface: dark ? const Color(0xff121212) : const Color(0xfff5f5f5),
    surfaceDim: neutral.surfaceDim,
    surfaceBright: neutral.surfaceBright,
    surfaceContainerLowest: neutral.surfaceContainerLowest,
    surfaceContainerLow: dark ? const Color(0xff242424) : Colors.white,
    surfaceContainer: neutral.surfaceContainer,
    surfaceContainerHigh: neutral.surfaceContainerHigh,
    surfaceContainerHighest: neutral.surfaceContainerHighest,
    onSurface: neutral.onSurface,
    onSurfaceVariant: neutral.onSurfaceVariant,
    outline: neutral.outline,
    outlineVariant: neutral.outlineVariant,
    inverseSurface: neutral.inverseSurface,
    onInverseSurface: neutral.onInverseSurface,
    surfaceTint: Colors.transparent,
  );
  final overlayColor = brightness == Brightness.dark
      ? scheme.surfaceContainerHigh
      : scheme.surfaceContainerLowest;
  final overlay = WidgetStateProperty.resolveWith<Color?>((states) {
    if (states.contains(WidgetState.hovered) &&
        !states.contains(WidgetState.pressed) &&
        !states.contains(WidgetState.focused)) {
      return Colors.transparent;
    }
    return null;
  });
  final buttonStyle = ButtonStyle(overlayColor: overlay);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    hoverColor: Colors.transparent,
    iconButtonTheme: IconButtonThemeData(style: buttonStyle),
    textButtonTheme: TextButtonThemeData(style: buttonStyle),
    filledButtonTheme: FilledButtonThemeData(style: buttonStyle),
    outlinedButtonTheme: OutlinedButtonThemeData(style: buttonStyle),
    menuButtonTheme: MenuButtonThemeData(style: buttonStyle),
    switchTheme: SwitchThemeData(overlayColor: overlay),
    checkboxTheme: CheckboxThemeData(overlayColor: overlay),
    sliderTheme: SliderThemeData(
      overlayColor: WidgetStateColor.resolveWith(
        (states) =>
            states.contains(WidgetState.dragged) ||
                states.contains(WidgetState.focused)
            ? scheme.primary.withValues(alpha: .1)
            : Colors.transparent,
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      hoverColor: Colors.transparent,
    ),
    chipTheme: const ChipThemeData(showCheckmark: false),
    scaffoldBackgroundColor: scheme.surface,
    cardTheme: CardThemeData(color: scheme.surfaceContainerLow, elevation: 0),
    fontFamily: '.AppleSystem',
    navigationBarTheme: NavigationBarThemeData(backgroundColor: scheme.surface),
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (_) =>
          AppGlass.insetIcon(const Icon(SolarIconsOutline.arrowLeft, size: 20)),
      closeButtonIconBuilder: (_) =>
          AppGlass.insetIcon(const Icon(Icons.close, size: 20)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: overlayColor,
      surfaceTintColor: Colors.transparent,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: overlayColor,
      modalBackgroundColor: overlayColor,
      surfaceTintColor: Colors.transparent,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: overlayColor,
      surfaceTintColor: Colors.transparent,
    ),
  );
}

class AppThemeController extends ChangeNotifier {
  static const preferenceKey = 'theme_color';
  static const modePreferenceKey = 'theme_mode';
  AppThemeColor _color = AppThemeColor.lavender;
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
      _color = AppThemeColor.values.firstWhere(
        (color) => color.name == saved,
        orElse: () => AppThemeColor.lavender,
      );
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

  /// Apply values already persisted by a backup restore.
  void applyRestored(AppThemeColor color, ThemeMode mode) {
    _colorChanged = true;
    _modeChanged = true;
    _color = color;
    _mode = mode;
    notifyListeners();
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
