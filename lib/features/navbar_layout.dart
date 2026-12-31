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
                          onSettings: onSettings,
                          onProfile: onProfile,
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
                child: PlayerGlassCard(
                  coverUrl: ref.watch(
                    musicControllerProvider.select(
                      (music) => (music.resolvingSong ?? music.current)?.cover,
                    ),
                  ),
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
                              padding: const EdgeInsets.all(5),
                              child: LayoutBuilder(
                                builder: (context, constraints) => AppGlass(
                                  key: const ValueKey('mobile_glass_indicator'),
                                  clear: true,
                                  radius: constraints.maxHeight / 2,
                                  capsules: [Offset.zero & constraints.biggest],
                                  child: const SizedBox.expand(),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      NavigationBarTheme(
                        data: NavigationBarTheme.of(context).copyWith(
                          iconTheme: WidgetStatePropertyAll(
                            IconThemeData(color: scheme.onSurface),
                          ),
                          labelTextStyle: WidgetStatePropertyAll(
                            TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                        child: NavigationBar(
                          height: 60,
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
                              icon: Icon(
                                SolarIconsOutline.userRounded,
                                size: 24,
                              ),
                              selectedIcon: Icon(
                                SolarIconsBold.userRounded,
                                size: 24,
                              ),
                              label: '我的',
                            ),
                          ],
                        ),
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
