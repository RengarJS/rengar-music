part of 'home.dart';

class DefaultLayout extends ConsumerWidget {
  const DefaultLayout({
    super.key,
    required this.child,
    required this.tab,
    required this.selectTab,
    required this.themeController,
    required this.onSearch,
    required this.onSettings,
    this.extendBody = false,
  });
  final Widget child;
  final int tab;
  final ValueChanged<int> selectTab;
  final AppThemeController themeController;
  final VoidCallback onSearch, onSettings;
  final bool extendBody;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final device = ref.watch(deviceInfoProvider);
    final useSideNavigation = device.isPad || device.isPc;
    final extendSideNavigation = MediaQuery.sizeOf(context).width >= 800;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      extendBody: extendBody && !useSideNavigation,
      body: useSideNavigation
          ? Row(
              children: [
                SafeArea(
                  right: false,
                  minimum: const EdgeInsets.only(left: 12),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: extendSideNavigation ? 80 : 0),
                    duration: kThemeAnimationDuration,
                    curve: Curves.easeInOut,
                    builder: (context, indicatorExtension, _) =>
                        MusicSidebarNavigation(
                          selectedIndex: tab,
                          onDestinationSelected: selectTab,
                          themeController: themeController,
                          onSearch: onSearch,
                          onSettings: onSettings,
                          extended: extendSideNavigation,
                          width: 56 + indicatorExtension * (88 / 80),
                          indicatorExtension: indicatorExtension,
                        ),
                  ),
                ),
                Expanded(child: child),
              ],
            )
          : child,
      bottomNavigationBar: useSideNavigation
          ? null
          : Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: SafeArea(
                top: false,
                child: AppGlass(
                  radius: 32,
                  panel: true,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned.fill(
                        child: AnimatedAlign(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : kThemeAnimationDuration,
                          curve: Curves.easeInOutCubic,
                          alignment: AlignmentDirectional(tab - 1.0, 0),
                          child: FractionallySizedBox(
                            widthFactor: 1 / 3,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 6,
                              ),
                              child: AppGlass(
                                key: const ValueKey('mobile_glass_indicator'),
                                radius: 32,
                                tint: scheme.secondaryContainer,
                                panel: true,
                                child: const SizedBox.expand(),
                              ),
                            ),
                          ),
                        ),
                      ),
                      NavigationBar(
                        indicatorColor: Colors.transparent,
                        backgroundColor: Colors.transparent,
                        elevation: 0,
                        selectedIndex: tab,
                        onDestinationSelected: selectTab,
                        destinations: const [
                          NavigationDestination(
                            icon: Icon(SolarIconsOutline.compass, size: 24),
                            selectedIcon: Icon(
                              SolarIconsBold.compass,
                              size: 24,
                            ),
                            label: '发现',
                          ),
                          NavigationDestination(
                            icon: Icon(
                              SolarIconsOutline.playlistMinimalistic2,
                              size: 24,
                            ),
                            selectedIcon: Icon(
                              SolarIconsBold.playlistMinimalistic2,
                              size: 24,
                            ),
                            label: '歌单',
                          ),
                          NavigationDestination(
                            icon: Icon(SolarIconsOutline.userRounded, size: 24),
                            selectedIcon: Icon(
                              SolarIconsBold.userRounded,
                              size: 24,
                            ),
                            label: '我的',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
      backgroundColor: scheme.surface,
    );
  }
}
