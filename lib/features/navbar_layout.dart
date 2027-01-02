part of 'home.dart';

class NavbarLayout extends ConsumerWidget {
  const NavbarLayout({
    super.key,
    required this.child,
    required this.tab,
    required this.selectTab,
    required this.themeController,
    required this.onSettings,
    required this.onProfile,
    this.extendBody = false,
  });
  final Widget child;
  final int tab;
  final ValueChanged<int> selectTab;
  final AppThemeController themeController;
  final VoidCallback onSettings;
  final VoidCallback onProfile;
  final bool extendBody;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final device = ref.watch(deviceInfoProvider);
    final useSideNavigation = device.isPad || device.isPc;
    final extendSideNavigation = MediaQuery.sizeOf(context).width >= 800;
    final silk = context.silk;

    final roomWash = DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(-0.4, -1.15),
          radius: 1.35,
          colors: [silk.ambientWashColor, silk.bg],
          stops: const [0.0, 0.72],
        ),
      ),
      child: child,
    );

    return Scaffold(
      extendBody: extendBody && !useSideNavigation,
      body: useSideNavigation
          ? Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: silk.bgSidebar,
                    border: Border(
                      right: BorderSide(color: silk.separator, width: 0.6),
                    ),
                  ),
                  child: SafeArea(
                    right: false,
                    minimum: const EdgeInsets.only(left: 10, right: 6),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: extendSideNavigation ? 80 : 0),
                      duration: kThemeAnimationDuration,
                      curve: Curves.easeInOut,
                      builder: (context, indicatorExtension, _) =>
                          MusicSidebarNavigation(
                            selectedIndex: tab,
                            onDestinationSelected: selectTab,
                            themeController: themeController,
                            onSettings: onSettings,
                            onProfile: onProfile,
                            extended: extendSideNavigation,
                            width: 56 + indicatorExtension * (88 / 80),
                            indicatorExtension: indicatorExtension,
                          ),
                    ),
                  ),
                ),
                Expanded(child: roomWash),
              ],
            )
          : roomWash,
      bottomNavigationBar: useSideNavigation
          ? null
          : _MobileBottomNavBar(
              tab: tab,
              selectTab: selectTab,
              coverUrl: ref.watch(
                musicControllerProvider.select(
                  (music) => (music.resolvingSong ?? music.current)?.cover,
                ),
              ),
            ),
      backgroundColor: silk.bg,
    );
  }
}

class _MobileBottomNavBar extends StatelessWidget {
  const _MobileBottomNavBar({
    required this.tab,
    required this.selectTab,
    required this.coverUrl,
  });

  static const _height = 60.0;
  static const _inset = 4.0;
  static const _outerRadius = _height / 2;
  static const _innerRadius = _outerRadius - _inset;

  static const _destinations = [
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

  final int tab;
  final ValueChanged<int> selectTab;
  final String? coverUrl;

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final count = _destinations.length;
    final safeTab = tab.clamp(0, count - 1);
    final pillAlignX = count > 1 ? -1.0 + 2.0 * safeTab / (count - 1) : 0.0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: SafeArea(
        top: false,
        child: PlayerGlassCard(
          coverUrl: coverUrl,
          radius: _outerRadius,
          child: SizedBox(
            height: _height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Padding(
                  padding: const EdgeInsets.all(_inset),
                  child: AnimatedAlign(
                    duration: disableAnimations
                        ? Duration.zero
                        : const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    alignment: AlignmentDirectional(pillAlignX, 0),
                    child: FractionallySizedBox(
                      widthFactor: 1 / count,
                      heightFactor: 1,
                      child: DecoratedBox(
                        key: const ValueKey('mobile_glass_indicator'),
                        decoration: BoxDecoration(
                          gradient: silk.mobileNavPillGradient,
                          borderRadius: BorderRadius.circular(_innerRadius),
                          border: Border.all(
                            color: highContrast
                                ? silk.accent.withValues(alpha: 0.45)
                                : silk.mobileNavPillBorder,
                            width: highContrast ? 1.15 : 0.75,
                          ),
                          boxShadow: silk.mobileNavPillShadows,
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: _inset),
                  child: Row(
                    children: [
                      for (var i = 0; i < count; i++)
                        Expanded(
                          child: _MobileNavDestinationButton(
                            label: _destinations[i].label,
                            icon: _destinations[i].icon,
                            selectedIcon: _destinations[i].selectedIcon,
                            selected: safeTab == i,
                            onTap: () {
                              if (safeTab != i) {
                                HapticFeedback.selectionClick();
                              }
                              selectTab(i);
                            },
                          ),
                        ),
                    ],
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

class _MobileNavDestinationButton extends StatefulWidget {
  const _MobileNavDestinationButton({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_MobileNavDestinationButton> createState() =>
      _MobileNavDestinationButtonState();
}

class _MobileNavDestinationButtonState
    extends State<_MobileNavDestinationButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value && mounted) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final silk = context.silk;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final duration = disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 180);
    final color = widget.selected ? silk.accentText : silk.label2;

    return Semantics(
      container: true,
      button: true,
      selected: widget.selected,
      label: widget.label,
      onTap: widget.onTap,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => _setPressed(true),
          onTapUp: (_) => _setPressed(false),
          onTapCancel: () => _setPressed(false),
          child: Center(
            child: AnimatedScale(
              scale: _pressed ? 0.94 : 1.0,
              duration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 110),
              curve: Curves.easeOutCubic,
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.25,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TweenAnimationBuilder<Color?>(
                          tween: ColorTween(end: color),
                          duration: duration,
                          curve: Curves.easeOutCubic,
                          builder: (_, animatedColor, _) => Icon(
                            widget.selected ? widget.selectedIcon : widget.icon,
                            size: 22,
                            color: animatedColor ?? color,
                          ),
                        ),
                        const SizedBox(height: 3),
                        AnimatedDefaultTextStyle(
                          duration: duration,
                          curve: Curves.easeOutCubic,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.15,
                            letterSpacing: 0.1,
                            fontWeight: widget.selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: color,
                            fontFamily: '.AppleSystem',
                          ),
                          child: Text(
                            widget.label,
                            maxLines: 1,
                            softWrap: false,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
