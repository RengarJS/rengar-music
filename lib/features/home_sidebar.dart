part of 'home.dart';

const _destinationHeight = 48.0;

class MusicSidebarNavigation extends StatelessWidget {
  const MusicSidebarNavigation({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.themeController,
    required this.onSettings,
    required this.onProfile,
    required this.extended,
    required this.width,
    required this.indicatorExtension,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final AppThemeController themeController;
  final VoidCallback onSettings;
  final VoidCallback onProfile;
  final bool extended;
  final double width;
  final double indicatorExtension;

  double get iconSize => extended ? 22 : 20;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    final progress = (indicatorExtension / 80).clamp(0.0, 1.0).toDouble();
    const destinations = [
      (
        label: '发现',
        icon: SolarIconsOutline.compass,
        selectedIcon: SolarIconsBold.compass,
      ),
      (
        label: '歌单',
        icon: SolarIconsOutline.playlistMinimalistic2,
        selectedIcon: SolarIconsBold.playlistMinimalistic2,
      ),
      (
        label: '我的',
        icon: SolarIconsOutline.userRounded,
        selectedIcon: SolarIconsBold.userRounded,
      ),
    ];

    return SizedBox(
      width: width,
      height: double.infinity,
      child: Material(
        color: Colors.transparent,
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            children: [
              SizedBox(
                width: width,
                height: 76,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.centerLeft,
                    minWidth: 144,
                    maxWidth: 144,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 14, 4, 22),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 40,
                            height: 40,
                            child: Center(
                              child: AnimatedContainer(
                                duration: kThemeAnimationDuration,
                                curve: Curves.easeInOut,
                                width: extended ? 38 : 28,
                                height: extended ? 38 : 28,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(9),
                                  boxShadow: [
                                    BoxShadow(
                                      color: silk.accentGlow.withValues(
                                        alpha: 0.24,
                                      ),
                                      blurRadius: 10,
                                      offset: const Offset(0, 3),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(9),
                                  child: Image.asset(
                                    'assets/app_icon.png',
                                    excludeFromSemantics: true,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: ExcludeSemantics(
                              excluding: !extended,
                              child: AnimatedSwitcher(
                                duration: kThemeAnimationDuration,
                                transitionBuilder: (child, animation) =>
                                    FadeTransition(
                                      opacity: animation,
                                      child: SlideTransition(
                                        position: Tween<Offset>(
                                          begin: const Offset(-.2, 0),
                                          end: Offset.zero,
                                        ).animate(animation),
                                        child: child,
                                      ),
                                    ),
                                child: extended
                                    ? Text(
                                        'Rengar\nMusic',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        key: const ValueKey('sidebar_brand'),
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium
                                            ?.copyWith(
                                              fontSize: 13.5,
                                              height: 1.15,
                                              letterSpacing: -0.2,
                                              fontWeight: FontWeight.w700,
                                              color: silk.label,
                                            ),
                                      )
                                    : const SizedBox.shrink(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  child: Stack(
                    children: [
                      AnimatedPositioned(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : kThemeAnimationDuration,
                        curve: Curves.easeOutCubic,
                        left: 0,
                        top: selectedIndex * _destinationHeight + 6,
                        child: SizedBox(
                          key: const ValueKey('sidebar_indicator'),
                          width: 56 + indicatorExtension,
                          height: _destinationHeight - 12,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: silk.navPillGradient,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: silk.navPillBorder,
                                width: 0.9,
                              ),
                              boxShadow: silk.navPillShadows,
                            ),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: AnimatedOpacity(
                                duration: kThemeAnimationDuration,
                                opacity: progress > 0.3 ? 1.0 : 0.0,
                                child: Container(
                                  width: 3,
                                  height: 16,
                                  margin: const EdgeInsets.only(left: 4),
                                  decoration: BoxDecoration(
                                    gradient: silk.accentGradient,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Column(
                        children: [
                          for (
                            var index = 0;
                            index < destinations.length;
                            index++
                          )
                            Tooltip(
                              message: extended
                                  ? ''
                                  : destinations[index].label,
                              child: _SidebarDestinationButton(
                                width: width,
                                progress: progress,
                                iconSize: iconSize,
                                label: destinations[index].label,
                                icon: destinations[index].icon,
                                selectedIcon: destinations[index].selectedIcon,
                                selected: selectedIndex == index,
                                indicatorExtension: indicatorExtension,
                                onTap: () => onDestinationSelected(index),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: (constraints.maxHeight - 76).clamp(
                    0.0,
                    double.infinity,
                  ),
                ),
                child: SingleChildScrollView(
                  reverse: true,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      children: [
                        ListenableBuilder(
                          listenable: themeController,
                          builder: (context, _) {
                            final activeColor = themeController.color;
                            final activeSilk = AppSilkColors.resolve(
                              activeColor,
                              silk.brightness,
                            );
                            return Align(
                              alignment: Alignment.centerLeft,
                              child: Builder(
                                builder: (btnContext) => Tooltip(
                                  message: '主题色：${activeColor.label}',
                                  positionDelegate: _sidebarTooltipPosition,
                                  child: InsetGlassIconButton(
                                    target: const Size(56, _destinationHeight),
                                    diameter: 36,
                                    icon: Container(
                                      width: 18,
                                      height: 18,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: activeSilk.accentGradient,
                                        border: Border.all(
                                          color: Colors.white.withValues(
                                            alpha: silk.isDark ? 0.55 : 0.9,
                                          ),
                                          width: 1.8,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: activeSilk.accentGlow
                                                .withValues(alpha: 0.45),
                                            blurRadius: 6,
                                            offset: const Offset(0, 1.5),
                                          ),
                                        ],
                                      ),
                                    ),
                                    onPressed: () async {
                                      final picked =
                                          await showBubbleMenu<AppThemeColor>(
                                            context: btnContext,
                                            preferRight: true,
                                            width: 148,
                                            initialValue: activeColor,
                                            items: [
                                              for (final c
                                                  in AppThemeColor.values)
                                                PopupMenuItem(
                                                  value: c,
                                                  height: 40,
                                                  child: Row(
                                                    children: [
                                                      Container(
                                                        width: 13,
                                                        height: 13,
                                                        decoration:
                                                            BoxDecoration(
                                                              shape: BoxShape
                                                                  .circle,
                                                              gradient:
                                                                  AppSilkColors.resolve(
                                                                    c,
                                                                    silk.brightness,
                                                                  ).accentGradient,
                                                            ),
                                                      ),
                                                      const SizedBox(width: 10),
                                                      Expanded(
                                                        child: Text(
                                                          c.label,
                                                          style: TextStyle(
                                                            fontSize: 13.5,
                                                            fontWeight:
                                                                c == activeColor
                                                                ? FontWeight
                                                                      .w700
                                                                : FontWeight
                                                                      .w500,
                                                            color:
                                                                c == activeColor
                                                                ? silk.accentText
                                                                : silk.label,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                            ],
                                          );
                                      if (picked != null) {
                                        await themeController.select(picked);
                                      }
                                    },
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                        ListenableBuilder(
                          listenable: themeController,
                          builder: (context, _) {
                            final index = _themeModeOptions.indexWhere(
                              (option) => option.mode == themeController.mode,
                            );
                            final option = _themeModeOptions[index];
                            return Align(
                              alignment: Alignment.centerLeft,
                              child: Tooltip(
                                message: option.label,
                                positionDelegate: _sidebarTooltipPosition,
                                child: InsetGlassIconButton(
                                  target: const Size(56, _destinationHeight),
                                  diameter: 36,
                                  icon: Icon(
                                    option.icon,
                                    size: iconSize,
                                    color: silk.label2,
                                  ),
                                  onPressed: () => themeController.selectMode(
                                    _themeModeOptions[(index + 1) %
                                            _themeModeOptions.length]
                                        .mode,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Builder(
                            builder: (context) => Tooltip(
                              message: '用户',
                              positionDelegate: _sidebarTooltipPosition,
                              child: InsetGlassIconButton(
                                target: const Size(56, _destinationHeight),
                                diameter: 36,
                                icon: Icon(
                                  Portal.isLoggedIn
                                      ? SolarIconsBold.userRounded
                                      : SolarIconsOutline.userRounded,
                                  size: iconSize,
                                  color: Portal.isLoggedIn
                                      ? silk.accentText
                                      : silk.label2,
                                ),
                                onPressed: () async {
                                  if (!Portal.isLoggedIn) {
                                    await showPortalLoginDialog(context);
                                    return;
                                  }
                                  final action = await showBubbleMenu<String>(
                                    context: context,
                                    preferRight: true,
                                    items: const [
                                      PopupMenuItem(
                                        value: 'profile',
                                        child: Text('个人中心'),
                                      ),
                                      PopupMenuItem(
                                        value: 'logout',
                                        child: Text('退出登录'),
                                      ),
                                    ],
                                  );
                                  if (!context.mounted) return;
                                  if (action == 'profile') {
                                    onProfile();
                                  } else if (action == 'logout') {
                                    await confirmPortalLogout(context);
                                  }
                                },
                              ),
                            ),
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Tooltip(
                            message: '设置',
                            positionDelegate: _sidebarTooltipPosition,
                            child: InsetGlassIconButton(
                              target: const Size(56, _destinationHeight),
                              diameter: 36,
                              icon: Icon(
                                SolarIconsOutline.settings,
                                size: iconSize,
                                color: silk.label2,
                              ),
                              onPressed: onSettings,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarDestinationButton extends StatelessWidget {
  const _SidebarDestinationButton({
    required this.width,
    required this.progress,
    required this.iconSize,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.indicatorExtension,
    required this.onTap,
  });

  final double width;
  final double progress;
  final double iconSize;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final double indicatorExtension;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    final textStyle = Theme.of(context).textTheme.labelMedium;

    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: InsetGlassButton(
          selected: selected,
          onTap: onTap,
          border: _SidebarHoverBorder(
            rightInset: width - (56 + indicatorExtension),
          ),
          child: SizedBox(
            width: width,
            height: _destinationHeight,
            child: Row(
              children: [
                SizedBox(
                  width: 56,
                  child: Center(
                    child: Icon(
                      selected ? selectedIcon : icon,
                      size: iconSize,
                      color: selected ? silk.accentText : silk.label2,
                    ),
                  ),
                ),
                Expanded(
                  child: ClipRect(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Opacity(
                        opacity: progress,
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textStyle?.copyWith(
                            fontSize: 14,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: selected ? silk.accentText : silk.label,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Makes the hover tint match the selection indicator's size.
class _SidebarHoverBorder extends ShapeBorder {
  const _SidebarHoverBorder({required this.rightInset});

  final double rightInset;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            rect.left,
            rect.top + 6,
            rect.right - rightInset,
            rect.bottom - 6,
          ),
          const Radius.circular(14),
        ),
      );

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) =>
      _SidebarHoverBorder(rightInset: rightInset * t);
}
