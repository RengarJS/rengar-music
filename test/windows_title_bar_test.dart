import 'package:solar_icons/solar_icons.dart';
import 'package:rengar_music/features/music_app_bar.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/features/desktop_title_bar.dart';
import 'package:rengar_music/core/desktop_navigation.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/glass_settings.dart';

void main() {
  testWidgets('窗口按钮随播放控件隐藏并恢复，鼠标移动会通知播放页', (tester) async {
    final visible = ValueNotifier(true);
    addTearDown(visible.dispose);
    var activityCount = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: DesktopTitleBar(
              controlsVisible: visible,
              onPointerActivity: () => activityCount++,
            ),
          ),
        ),
      ),
    );
    final surface = find.byKey(const ValueKey('desktop_title_surface'));
    expect(tester.getSize(surface), const Size(800, desktopTitleBarHeight));
    final previous = GlassSettings.current.value;
    addTearDown(() => GlassSettings.current.value = previous);
    expect(tester.widget<AppGlass>(surface).clear, isTrue);
    expect(tester.widget<AppGlass>(surface).tint, Colors.transparent);
    GlassSettings.current.value = const GlassSettings(enabled: false);
    await tester.pump();
    expect(
      find.descendant(
        of: surface,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).color == Colors.transparent,
        ),
      ),
      findsWidgets,
    );
    GlassSettings.current.value = previous;
    await tester.pump();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 10));
    await mouse.moveTo(const Offset(20, 10));
    await tester.pump();
    expect(activityCount, greaterThan(0));

    visible.value = false;
    await tester.pumpAndSettle();
    expect(
      tester.widget<AnimatedSlide>(find.byType(AnimatedSlide)).offset,
      const Offset(0, -1),
    );
    expect(
      find.descendant(
        of: find.byType(DesktopTitleBar),
        matching: find.byWidgetPredicate(
          (widget) => widget is IgnorePointer && widget.ignoring,
        ),
      ),
      findsWidgets,
    );

    visible.value = true;
    await tester.pumpAndSettle();
    expect(
      tester.widget<AnimatedSlide>(find.byType(AnimatedSlide)).offset,
      Offset.zero,
    );
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('macOS 导航按钮为原生窗口按钮留出空间并随历史启用', (tester) async {
    final visible = ValueNotifier(true);
    final navigation = DesktopNavigation();
    addTearDown(visible.dispose);
    addTearDown(navigation.dispose);
    var section = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          navigatorObservers: [navigation],
          home: const Scaffold(),
          builder: (context, child) => Stack(
            fit: StackFit.expand,
            children: [
              child!,
              DesktopTitleBar(
                isMacOS: true,
                controlsVisible: visible,
                navigation: navigation,
                onPointerActivity: () {},
              ),
            ],
          ),
        ),
      ),
    );

    final buttons = find.byType(IconButton);
    expect(buttons, findsNWidgets(2));
    expect(find.byIcon(SolarIconsOutline.arrowLeft), findsOneWidget);
    expect(find.byIcon(SolarIconsOutline.arrowRight), findsOneWidget);
    for (final button in tester.widgetList<IconButton>(buttons)) {
      final glass = button.icon as AppGlass;
      expect(glass.capsules!.single.size, const Size.square(30));
      expect(glass.clear, isTrue);
    }
    expect(tester.getTopLeft(buttons.first).dx, 78);
    expect(tester.widget<IconButton>(buttons.first).onPressed, isNull);

    navigation.visitHome(() => section = 0, () => section = 1);
    section = 1;
    await tester.pump();
    await tester.pump();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(300, 200));
    await mouse.moveTo(tester.getCenter(buttons.first));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('返回'), findsOneWidget);
    await mouse.removePointer();
    await tester.pumpAndSettle();
    await tester.tap(buttons.first);
    await tester.pump();
    expect(section, 0);
    await tester.tap(buttons.last);
    await tester.pump();
    expect(section, 1);
  });
  testWidgets('桌面标题跟随普通页面和滚动页面前进后退', (tester) async {
    final navigation = DesktopNavigation();
    final visible = ValueNotifier(true);
    addTearDown(navigation.dispose);
    addTearDown(visible.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          navigatorObservers: [navigation],
          home: const Scaffold(),
          builder: (context, child) => Stack(
            fit: StackFit.expand,
            children: [
              child!,
              DesktopTitleBar(
                isMacOS: true,
                controlsVisible: visible,
                navigation: navigation,
                onPointerActivity: () {},
              ),
            ],
          ),
        ),
      ),
    );
    final title = find.byKey(const ValueKey('desktop_page_title'));
    navigation.navigator!.push(
      MaterialPageRoute<void>(
        builder: (context) =>
            Scaffold(appBar: musicAppBar(context, title: '设置')),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(title).data, '设置');
    expect(find.byType(AppBar), findsNothing);
    navigation.navigator!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(
          body: CustomScrollView(slivers: [GlassSliverAppBar(title: '最近播放')]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(title).data, '最近播放');
    expect(find.byType(SliverAppBar), findsNothing);
    navigation.back();
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(title).data, '设置');
    navigation.forward();
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(title).data, '最近播放');
    navigation.back();
    await tester.pumpAndSettle();
    navigation.back();
    await tester.pumpAndSettle();
    expect(title, findsNothing);
  });
}
