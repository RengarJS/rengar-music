import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:rengar_music/core/mobile_pickers.dart';
import 'package:solar_icons/solar_icons.dart';

class BubbleClipper extends CustomClipper<Path> {
  const BubbleClipper(this.anchor);
  final Offset Function(Size) anchor;
  static const tip = 8.0;

  @override
  Path getClip(Size size) {
    final point = anchor(size);
    final above = point.dy > size.height / 2;
    final body = Rect.fromLTWH(
      0,
      above ? 0 : tip,
      size.width,
      math.max(0, size.height - tip),
    );
    final inset = math.min(18.0, size.width / 2);
    final x = point.dx.clamp(inset, size.width - inset);
    final y = above ? body.bottom : body.top;
    return Path.combine(
      PathOperation.union,
      Path()
        ..addRRect(RRect.fromRectAndRadius(body, const Radius.circular(14))),
      Path()
        ..moveTo(x - 9, y)
        ..lineTo(point.dx.clamp(0, size.width), above ? size.height : 0)
        ..lineTo(x + 9, y)
        ..close(),
    );
  }

  @override
  bool shouldReclip(BubbleClipper oldClipper) => oldClipper.anchor != anchor;
}

class _SideBubbleClipper extends CustomClipper<Path> {
  const _SideBubbleClipper({required this.onRight});
  final bool onRight;

  @override
  Path getClip(Size size) {
    final tip = BubbleClipper.tip;
    final body = Rect.fromLTRB(
      onRight ? tip : 0,
      0,
      onRight ? size.width : size.width - tip,
      size.height,
    );
    final center = size.height / 2;
    final base = center;
    final edge = onRight ? body.left : body.right;
    return Path.combine(
      PathOperation.union,
      Path()
        ..addRRect(RRect.fromRectAndRadius(body, const Radius.circular(14))),
      Path()
        ..moveTo(edge, (base - 8).clamp(0.0, size.height))
        ..lineTo(onRight ? 0 : size.width, center)
        ..lineTo(edge, (base + 8).clamp(0.0, size.height))
        ..close(),
    );
  }

  @override
  bool shouldReclip(_SideBubbleClipper oldClipper) =>
      onRight != oldClipper.onRight;
}

class _SideMenuLayout extends SingleChildLayoutDelegate {
  const _SideMenuLayout({
    required this.x,
    required this.anchorY,
    required this.top,
    required this.bottom,
    required this.width,
  });
  final double x, anchorY, top, bottom, width;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tightFor(width: width)
          .copyWith(maxHeight: math.max(0, bottom - top));

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    x,
    (anchorY - childSize.height / 2).clamp(
      top,
      math.max(top, bottom - childSize.height),
    ),
  );

  @override
  bool shouldRelayout(_SideMenuLayout oldDelegate) =>
      x != oldDelegate.x ||
      anchorY != oldDelegate.anchorY ||
      top != oldDelegate.top ||
      bottom != oldDelegate.bottom ||
      width != oldDelegate.width;
}

class _SideMenuPanel<T> extends StatelessWidget {
  const _SideMenuPanel({
    required this.onRight,
    required this.menuKey,
    required this.items,
  });
  final bool onRight;
  final Key? menuKey;
  final List<PopupMenuEntry<T>> items;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(boxShadow: context.silk.popoverShadows),
    child: PhysicalShape(
      key: menuKey,
      color: Colors.transparent,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      clipper: _SideBubbleClipper(onRight: onRight),
      child: AppGlass(
        radius: 0,
        panel: true,
        child: Padding(
          padding: EdgeInsets.only(
            left: onRight ? BubbleClipper.tip : 0,
            right: onRight ? 0 : BubbleClipper.tip,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Semantics(
              role: SemanticsRole.menu,
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              label: MaterialLocalizations.of(context).popupMenuLabel,
              child: SingleChildScrollView(
                primary: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: items,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<T?> showBubbleMenu<T>({
  required BuildContext context,
  required List<PopupMenuEntry<T>> items,
  Offset? globalPosition,
  T? initialValue,
  double width = 164,
  Key? menuKey,
  bool preferRight = false,
}) async {
  if (items.isEmpty) return null;
  final navigator = Navigator.of(context);
  final overlay = navigator.overlay!.context.findRenderObject() as RenderBox;
  final box = context.findRenderObject() as RenderBox;
  final anchor = globalPosition == null
      ? box.localToGlobal(Offset.zero, ancestor: overlay) & box.size
      : overlay.globalToLocal(globalPosition) & Size.zero;
  final theme = Theme.of(context);
  final silk = context.silk;
  final route = RawDialogRoute<T>(
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (ctx, animation, _) => LayoutBuilder(
      builder: (ctx, constraints) {
        final safe = MediaQuery.viewPaddingOf(ctx);
        final screen = constraints.biggest;
        if (preferRight) {
          final rightSpace = screen.width - safe.right - anchor.right - 12;
          final leftSpace = anchor.left - safe.left - 12;
          final onRight = rightSpace >= width || rightSpace >= leftSpace;
          final w = math.min(width, onRight ? rightSpace : leftSpace);
          final availableHeight =
              screen.height -
              safe.vertical -
              MediaQuery.viewInsetsOf(ctx).bottom -
              16;
          if (w <= BubbleClipper.tip || availableHeight <= 0) {
            return const SizedBox.shrink();
          }
          final x = onRight ? anchor.right + 4 : anchor.left - 4 - w;
          return Theme(
            data: theme,
            child: CustomSingleChildLayout(
              delegate: _SideMenuLayout(
                x: x,
                anchorY: anchor.center.dy,
                top: safe.top + 8,
                bottom:
                    screen.height -
                    safe.bottom -
                    8 -
                    MediaQuery.viewInsetsOf(ctx).bottom,
                width: w,
              ),
              child: FadeTransition(
                opacity: animation,
                child: Builder(
                  builder: (context) => _SideMenuPanel(
                    onRight: onRight,
                    menuKey: menuKey,
                    items: items,
                  ),
                ),
              ),
            ),
          );
        }
        final bottom = math.max(
          safe.bottom,
          MediaQuery.viewInsetsOf(ctx).bottom,
        );
        final above = anchor.top - safe.top - 12;
        final below = screen.height - bottom - anchor.bottom - 12;
        final up = above > below;
        final height = math.max(above, below);
        final w = math.min(width, screen.width - safe.horizontal - 16);
        if (w <= 0 || height <= BubbleClipper.tip) {
          return const SizedBox.shrink();
        }
        final x = anchor.center.dx;
        final right = screen.width - safe.right - 8 - w;
        final left =
            (globalPosition == null
                    ? x - w / 2
                    : x <= right
                    ? x
                    : x - w)
                .clamp(safe.left + 8, right);
        final progress = animation.drive(
          CurveTween(curve: Curves.easeOutCubic),
        );
        return Theme(
          data: theme,
          child: Stack(
            children: [
              Positioned(
                left: left,
                width: w,
                top: up ? null : anchor.bottom + 4,
                bottom: up ? screen.height - anchor.top + 4 : null,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: height),
                  child: FadeTransition(
                    opacity: progress,
                    child: ScaleTransition(
                      scale: Tween(begin: .90, end: 1.0).animate(progress),
                      alignment: Alignment((x - left) * 2 / w - 1, up ? 1 : -1),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          boxShadow: silk.popoverShadows,
                        ),
                        child: PhysicalShape(
                          key: menuKey,
                          color: Colors.transparent,
                          elevation: 0,
                          clipBehavior: Clip.antiAlias,
                          clipper: BubbleClipper(
                            (size) => Offset(x - left, up ? size.height : 0),
                          ),
                          child: AppGlass(
                            radius: 0,
                            panel: true,
                            child: Padding(
                              padding: EdgeInsets.only(
                                top: up ? 4 : 12,
                                bottom: up ? 12 : 4,
                              ),
                              child: Material(
                                type: MaterialType.transparency,
                                child: Semantics(
                                  role: SemanticsRole.menu,
                                  scopesRoute: true,
                                  namesRoute: true,
                                  explicitChildNodes: true,
                                  label: MaterialLocalizations.of(ctx)
                                      .popupMenuLabel,
                                  child: SingleChildScrollView(
                                    primary: false,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        for (final item in items)
                                          if (initialValue != null &&
                                              item.represents(initialValue))
                                            Semantics(
                                              selected: true,
                                              child: Ink(
                                                color: silk.accentSoft,
                                                child: item,
                                              ),
                                            )
                                          else
                                            item,
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
  final result = await navigator.push(route);
  await route.completed;
  return result;
}

class BubbleMenuButton<T> extends StatelessWidget {
  const BubbleMenuButton({
    super.key,
    required this.child,
    required this.itemBuilder,
    required this.onSelected,
    this.tooltip,
    this.enabled = true,
    this.initialValue,
    this.mobilePickerTitle,
  });

  final Widget child;
  final String? tooltip;
  final bool enabled;
  final T? initialValue;
  final PopupMenuItemBuilder<T> itemBuilder;
  final ValueChanged<T> onSelected;

  /// When set on mobile devices, tapping opens a native iOS wheel picker
  /// instead of a floating dropdown bubble.
  final String? mobilePickerTitle;

  Future<void> _open(BuildContext context) async {
    final entries = itemBuilder(context);
    if (mobilePickerTitle != null && isMobileDevice(context)) {
      final options = <MobilePickerOption<T>>[];
      for (final entry in entries) {
        if (entry is PopupMenuItem<T> && entry.value != null && entry.enabled) {
          options.add(
            MobilePickerOption<T>(
              value: entry.value as T,
              child: entry.child,
            ),
          );
        }
      }
      if (options.isNotEmpty) {
        final fallback = initialValue ?? options.first.value;
        final value = await showMobileWheelPicker<T>(
          context: context,
          title: mobilePickerTitle!,
          options: options,
          initialValue: fallback,
        );
        if (context.mounted && value != null) onSelected(value);
        return;
      }
    }
    final value = await showBubbleMenu<T>(
      context: context,
      items: entries,
      initialValue: initialValue,
    );
    if (context.mounted && value != null) onSelected(value);
  }

  @override
  Widget build(BuildContext context) {
    final button = InkWell(
      borderRadius: BorderRadius.circular(999),
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      onTap: !enabled ? null : () => _open(context),
      child: child,
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

class BubbleDropdown<T> extends StatelessWidget {
  const BubbleDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.pickerTitle,
    this.onPreview,
    this.onCancel,
  });

  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T> onChanged;

  /// Title shown on the iOS Wheel Picker sheet on mobile devices.
  final String? pickerTitle;

  /// Optional live preview callback fired while scrolling the mobile wheel.
  final ValueChanged<T>? onPreview;

  /// Optional revert callback fired when dismissing the mobile wheel picker.
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final silk = context.silk;
    final mobile = isMobileDevice(context);
    final currentChild = items
        .firstWhere(
          (item) => item.value == value,
          orElse: () => items.first,
        )
        .child;

    final pillContent = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 34),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            DefaultTextStyle(
              style: (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: silk.label,
              ),
              child: currentChild,
            ),
            const SizedBox(width: 4),
            Icon(
              mobile
                  ? SolarIconsOutline.altArrowRight
                  : SolarIconsOutline.altArrowDown,
              size: 15,
              color: silk.label2,
            ),
          ],
        ),
      ),
    );

    if (mobile) {
      return AppGlass.inset(
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          splashFactory: NoSplash.splashFactory,
          splashColor: Colors.transparent,
          onTap: () async {
            final options = [
              for (final item in items)
                if (item.value != null)
                  MobilePickerOption<T>(
                    value: item.value as T,
                    child: item.child,
                  ),
            ];
            final selected = await showMobileWheelPicker<T>(
              context: context,
              title: pickerTitle ?? '请选择',
              options: options,
              initialValue: value,
              onPreview: onPreview,
              onCancel: onCancel,
            );
            if (context.mounted && selected != null) onChanged(selected);
          },
          child: pillContent,
        ),
      );
    }

    return AppGlass.inset(
      child: BubbleMenuButton<T>(
        initialValue: value,
        onSelected: onChanged,
        itemBuilder: (_) => [
          for (final item in items)
            PopupMenuItem(value: item.value, child: item.child),
        ],
        child: pillContent,
      ),
    );
  }
}
