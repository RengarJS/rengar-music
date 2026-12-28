import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/desktop_navigation.dart';

void main() {
  testWidgets('desktop back and forward restore home visits and page routes', (
    tester,
  ) async {
    final navigation = DesktopNavigation();
    addTearDown(navigation.dispose);
    var section = 0;
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [navigation],
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              navigation.visitHome(() => section = 0, () => section = 1);
              section = 1;
              Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const Text('detail page')),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('detail page'), findsOneWidget);
    expect(navigation.canGoBack, isTrue);

    navigation.back();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(section, 1);
    expect(navigation.canGoBack, isTrue);
    expect(navigation.canGoForward, isTrue);

    navigation.back();
    await tester.pumpAndSettle();
    expect(section, 0);
    expect(navigation.canGoForward, isTrue);

    navigation.forward();
    await tester.pump();
    expect(section, 1);
    navigation.forward();
    await tester.pumpAndSettle();
    expect(find.text('detail page'), findsOneWidget);
    expect(navigation.canGoForward, isFalse);
  });

  testWidgets('desktop navigation restores sections within a page', (
    tester,
  ) async {
    final navigation = DesktopNavigation();
    addTearDown(navigation.dispose);
    var section = 0;
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [navigation],
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const Text('settings')),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    navigation.visitWithinPage(() => section = 0, () => section = 1);
    section = 1;
    navigation.back();
    expect(section, 0);
    expect(find.text('settings'), findsOneWidget);
    navigation.forward();
    expect(section, 1);
    navigation.back();
    navigation.back();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    navigation.forward();
    await tester.pumpAndSettle();
    navigation.forward();
    expect(section, 1);
  });
}
