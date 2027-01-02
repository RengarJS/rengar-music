import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/app_ui.dart';
import 'package:rengar_music/core/device_info.dart';

/// Safely checks if the current device is classified as mobile via
/// [deviceInfoProvider], returning `false` in standalone tests without a
/// [ProviderScope].
bool isMobileDevice(BuildContext context) {
  try {
    return ProviderScope.containerOf(
      context,
      listen: false,
    ).read(deviceInfoProvider).isMobile;
  } catch (_) {
    return false;
  }
}

class MobilePickerOption<T> {
  const MobilePickerOption({
    required this.value,
    this.label,
    this.child,
    this.swatch,
  }) : assert(label != null || child != null);

  final T value;
  final String? label;
  final Widget? child;
  final Color? swatch;
}

/// Native iOS Cupertino-style wheel picker presented in a lightweight frosted
/// bottom sheet with a luminous theme-tinted center selection lens.
///
/// Supports optional [onPreview] for live preview (e.g., appearance or theme
/// color) and [onCancel] to revert if the user cancels or dismisses the sheet.
Future<T?> showMobileWheelPicker<T>({
  required BuildContext context,
  required String title,
  required List<MobilePickerOption<T>> options,
  required T initialValue,
  ValueChanged<T>? onPreview,
  VoidCallback? onCancel,
}) async {
  if (options.isEmpty) return null;
  final initialIndex = options
      .indexWhere((o) => o.value == initialValue)
      .clamp(0, options.length - 1);
  var confirmed = false;

  final result = await showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(
      alpha: context.silk.isDark ? 0.54 : 0.32,
    ),
    isScrollControlled: true,
    useSafeArea: false,
    builder: (ctx) => _MobileWheelPickerSheet<T>(
      title: title,
      options: options,
      initialIndex: initialIndex,
      onPreview: onPreview,
      onConfirm: (value) {
        confirmed = true;
        Navigator.of(ctx).pop(value);
      },
      onCancel: () => Navigator.of(ctx).pop(),
    ),
  );

  if (!confirmed) {
    onCancel?.call();
    return null;
  }
  return result;
}

class _MobileWheelPickerSheet<T> extends StatefulWidget {
  const _MobileWheelPickerSheet({
    required this.title,
    required this.options,
    required this.initialIndex,
    required this.onConfirm,
    required this.onCancel,
    this.onPreview,
  });

  final String title;
  final List<MobilePickerOption<T>> options;
  final int initialIndex;
  final ValueChanged<T>? onPreview;
  final ValueChanged<T> onConfirm;
  final VoidCallback onCancel;

  @override
  State<_MobileWheelPickerSheet<T>> createState() =>
      _MobileWheelPickerSheetState<T>();
}

class _MobileWheelPickerSheetState<T>
    extends State<_MobileWheelPickerSheet<T>> {
  late final FixedExtentScrollController _controller;
  late int _selectedIndex;

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialIndex;
    _controller = FixedExtentScrollController(initialItem: _selectedIndex);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _selectIndex(int index) {
    if (index == _selectedIndex) return;
    setState(() => _selectedIndex = index);
    HapticFeedback.selectionClick();
    widget.onPreview?.call(widget.options[index].value);
  }

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        child: AppGlass(
          radius: 0,
          panel: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4.5,
                decoration: BoxDecoration(
                  color: silk.label3,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
                child: Row(
                  children: [
                    TextButton(
                      onPressed: widget.onCancel,
                      style: TextButton.styleFrom(
                        foregroundColor: silk.label2,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                      ),
                      child: const Text(
                        '取消',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        widget.title,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: silk.label,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          widget.onConfirm(widget.options[_selectedIndex].value),
                      style: TextButton.styleFrom(
                        foregroundColor: silk.accentText,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                      ),
                      child: Text(
                        '完成',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: silk.accentText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 0.5, thickness: 0.5, color: silk.separator),
              SizedBox(
                height: 220,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    IgnorePointer(
                      child: Container(
                        height: 44,
                        margin: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          gradient: silk.chipActiveGradient,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: silk.chipActiveBorder,
                            width: 1,
                          ),
                          boxShadow: silk.chipActiveShadows,
                        ),
                      ),
                    ),
                    ShaderMask(
                      shaderCallback: (bounds) => const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x22ffffff),
                          Colors.white,
                          Colors.white,
                          Color(0x22ffffff),
                        ],
                        stops: [0.0, 0.24, 0.76, 1.0],
                      ).createShader(bounds),
                      blendMode: BlendMode.modulate,
                      child: ListWheelScrollView.useDelegate(
                        controller: _controller,
                        physics: const FixedExtentScrollPhysics(),
                        itemExtent: 44,
                        squeeze: 1.08,
                        diameterRatio: 1.35,
                        useMagnifier: true,
                        magnification: 1.05,
                        overAndUnderCenterOpacity: 0.56,
                        onSelectedItemChanged: _selectIndex,
                        childDelegate: ListWheelChildBuilderDelegate(
                          childCount: widget.options.length,
                          builder: (ctx, index) {
                            final option = widget.options[index];
                            final selected = index == _selectedIndex;
                            return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                if (!selected) {
                                  _controller.animateToItem(
                                    index,
                                    duration: const Duration(milliseconds: 220),
                                    curve: Curves.easeOutCubic,
                                  );
                                }
                              },
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24,
                                  ),
                                  child: DefaultTextStyle(
                                    style: TextStyle(
                                      fontSize: selected ? 16.5 : 15,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: selected
                                          ? silk.accentText
                                          : silk.label2,
                                      fontFamily: '.AppleSystem',
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (option.swatch != null) ...[
                                          Container(
                                            width: 14,
                                            height: 14,
                                            decoration: BoxDecoration(
                                              color: option.swatch,
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: Colors.white.withValues(
                                                  alpha: 0.7,
                                                ),
                                                width: 1.2,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                        ],
                                        Flexible(
                                          child:
                                              option.child ??
                                              Text(option.label ?? ''),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: bottomInset + 14),
            ],
          ),
        ),
      ),
    );
  }
}

class MobileActionSheetItem<T> {
  const MobileActionSheetItem({
    required this.value,
    required this.label,
    this.icon,
    this.destructive = false,
  });

  final T value;
  final String label;
  final IconData? icon;
  final bool destructive;
}

/// iOS-style frosted Bottom Action Sheet with a detached cancel pill.
Future<T?> showMobileActionSheet<T>({
  required BuildContext context,
  String? title,
  String? message,
  required List<MobileActionSheetItem<T>> actions,
  String cancelLabel = '取消',
}) {
  if (actions.isEmpty) return Future.value(null);
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(
      alpha: context.silk.isDark ? 0.54 : 0.32,
    ),
    isScrollControlled: true,
    useSafeArea: false,
    builder: (ctx) {
      final silk = ctx.silk;
      final bottomInset = MediaQuery.viewPaddingOf(ctx).bottom;
      return SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, 0, 12, bottomInset + 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: silk.popoverShadows,
                ),
                child: AppGlass(
                  radius: 20,
                  panel: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (title != null || message != null) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
                          child: Column(
                            children: [
                              if (title != null)
                                Text(
                                  title,
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: silk.label,
                                  ),
                                ),
                              if (message != null) ...[
                                const SizedBox(height: 3),
                                Text(
                                  message,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: silk.label2,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Divider(
                          height: 0.5,
                          thickness: 0.5,
                          color: silk.separator,
                        ),
                      ],
                      for (final (i, item) in actions.indexed) ...[
                        if (i > 0)
                          Divider(
                            height: 0.5,
                            thickness: 0.5,
                            color: silk.separator,
                          ),
                        InkWell(
                          splashFactory: NoSplash.splashFactory,
                          splashColor: Colors.transparent,
                          highlightColor: silk.fillActive,
                          onTap: () => Navigator.of(ctx).pop(item.value),
                          child: SizedBox(
                            height: 52,
                            child: Center(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (item.icon != null) ...[
                                    Icon(
                                      item.icon,
                                      size: 19,
                                      color: item.destructive
                                          ? silk.red
                                          : silk.label,
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  Text(
                                    item.label,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: item.destructive
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: item.destructive
                                          ? silk.red
                                          : silk.label,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: silk.popoverShadows,
                ),
                child: AppGlass(
                  radius: 18,
                  panel: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    splashFactory: NoSplash.splashFactory,
                    splashColor: Colors.transparent,
                    highlightColor: silk.fillActive,
                    onTap: () => Navigator.of(ctx).pop(),
                    child: SizedBox(
                      height: 52,
                      child: Center(
                        child: Text(
                          cancelLabel,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: silk.label,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Thumb-friendly bottom sheet for switching Appearance Mode + all 8 official
/// Acoustic Silk theme colors with instant live feedback.
Future<void> showMobileThemeSheet({
  required BuildContext context,
  required AppThemeController themeController,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(
      alpha: context.silk.isDark ? 0.54 : 0.32,
    ),
    isScrollControlled: true,
    useSafeArea: false,
    builder: (ctx) => ListenableBuilder(
      listenable: themeController,
      builder: (ctx, _) {
        final silk = ctx.silk;
        final bottomInset = MediaQuery.viewPaddingOf(ctx).bottom;
        return ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          child: AppGlass(
            radius: 0,
            panel: true,
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 10, 20, bottomInset + 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4.5,
                      decoration: BoxDecoration(
                        color: silk.label3,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '外观与主题色',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: silk.label,
                          ),
                        ),
                      ),
                      GlassButton.ghost(
                        compact: true,
                        foregroundColor: silk.accentText,
                        onPressed: () => Navigator.of(ctx).pop(),
                        label: const Text('完成'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  AppSegmentedControl<ThemeMode>(
                    selected: themeController.mode,
                    onChanged: themeController.selectMode,
                    options: const [
                      (value: ThemeMode.system, label: '跟随系统'),
                      (value: ThemeMode.light, label: '浅色'),
                      (value: ThemeMode.dark, label: '深色'),
                    ],
                  ),
                  const SizedBox(height: 18),
                  GridView.count(
                    crossAxisCount: 4,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.05,
                    children: [
                      for (final option in AppThemeColor.values)
                        _ThemeSwatchOrb(
                          color: option,
                          selected: themeController.color == option,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            themeController.select(option);
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _ThemeSwatchOrb extends StatelessWidget {
  const _ThemeSwatchOrb({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final AppThemeColor color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    final preview = AppSilkColors.resolve(color, silk.brightness);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            width: 38,
            height: 38,
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? preview.accent : Colors.transparent,
                width: 2,
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: preview.accentGradient,
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: preview.accentGlow,
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              child: selected
                  ? const Icon(Icons.check, size: 17, color: Colors.white)
                  : null,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            color.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? silk.accentText : silk.label2,
            ),
          ),
        ],
      ),
    );
  }
}
