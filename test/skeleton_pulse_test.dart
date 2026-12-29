import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rengar_music/features/widgets/skeleton_pulse.dart';

void main() {
  testWidgets('artwork pulses only until the first frame', (tester) async {
    Widget build(int? frame, {bool reduce = false}) => MediaQuery(
      data: MediaQueryData(disableAnimations: reduce),
      child: Builder(
        builder: (context) =>
            artworkFrame(context, const Placeholder(), frame, false),
      ),
    );
    Color color() => tester.widget<ColoredBox>(find.byType(ColoredBox)).color;
    await tester.pumpWidget(build(null));
    final start = color();
    await tester.pump(const Duration(milliseconds: 550));
    expect(color(), isNot(start));
    await tester.pumpWidget(build(null, reduce: true));
    final fixed = color();
    await tester.pump(const Duration(milliseconds: 550));
    expect(color(), fixed);
    await tester.pumpWidget(build(0));
    expect(find.byType(Placeholder), findsOneWidget);
    expect(find.byType(SkeletonPulse), findsNothing);
  });
}
