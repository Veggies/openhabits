import 'package:client/ui/common.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A mouse-wheel notch should glide the list to where it points, rather
/// than jump there in one frame.
void main() {
  Widget list({bool reduceMotion = false, void Function(int)? onTap}) =>
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: CenteredListView(
            maxWidth: 600,
            children: [
              for (var i = 0; i < 100; i++)
                GestureDetector(
                  onTap: () => onTap?.call(i),
                  child: SizedBox(height: 50, child: Text('Row $i')),
                ),
            ],
          ),
        ),
      );

  double offset(WidgetTester tester) =>
      tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels;

  Future<void> wheel(WidgetTester tester, double dy) async {
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    final at = tester.getCenter(find.byType(Scrollable));
    await tester.sendEventToBinding(pointer.hover(at));
    await tester.sendEventToBinding(pointer.scroll(Offset(0, dy)));
  }

  testWidgets('a wheel notch glides instead of jumping', (tester) async {
    await tester.pumpWidget(list());
    await wheel(tester, 100);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(offset(tester), greaterThan(0));
    expect(offset(tester), lessThan(100));

    await tester.pumpAndSettle();
    expect(offset(tester), 100);
  });

  testWidgets('quick notches add up into one glide', (tester) async {
    await tester.pumpWidget(list());
    await wheel(tester, 100);
    await tester.pump(const Duration(milliseconds: 50));
    await wheel(tester, 100);
    await tester.pump(const Duration(milliseconds: 50));
    await wheel(tester, 100);
    await tester.pumpAndSettle();
    expect(offset(tester), 300);
  });

  testWidgets('a notch that arrives with others still adds up', (tester) async {
    await tester.pumpWidget(list());
    tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position
        .jumpTo(1000);
    await tester.pump();
    // Three notches delivered together (down, down, up) head for 1100,
    // then 1200, then 1100 again. The first glide ending mustn't forget
    // where the third is going, or the next notch would start from
    // wherever the list has got to.
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    final at = tester.getCenter(find.byType(Scrollable));
    await tester.sendEventToBinding(pointer.hover(at));
    for (final dy in [100.0, 100.0, -100.0]) {
      tester.binding.handlePointerEvent(pointer.scroll(Offset(0, dy)));
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await wheel(tester, 100);
    await tester.pumpAndSettle();
    expect(offset(tester), 1200);
  });

  testWidgets('a glide stops at the end of the list', (tester) async {
    await tester.pumpWidget(list());
    await wheel(tester, -100);
    await tester.pumpAndSettle();
    expect(offset(tester), 0);
  });

  testWidgets('with less motion asked for, a notch jumps straight there', (
    tester,
  ) async {
    await tester.pumpWidget(list(reduceMotion: true));
    await wheel(tester, 100);
    await tester.pump();
    expect(offset(tester), 100);
  });

  testWidgets('you can click a row while the list is still gliding', (
    tester,
  ) async {
    final tapped = <int>[];
    await tester.pumpWidget(list(onTap: tapped.add));
    await wheel(tester, 100);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // Mid-glide, the click still reaches the row under the pointer.
    await tester.tap(find.text('Row 5'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(tapped, [5]);
  });

  testWidgets('a list inside the list scrolls while the outer one glides', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: CenteredListView(
          maxWidth: 600,
          children: [
            const SizedBox(height: 50, child: Text('Top')),
            SizedBox(
              height: 200,
              child: ListView(
                key: const ValueKey('inner'),
                children: [
                  for (var i = 0; i < 50; i++)
                    SizedBox(height: 50, child: Text('Inner $i')),
                ],
              ),
            ),
            for (var i = 0; i < 100; i++)
              SizedBox(height: 50, child: Text('Row $i')),
          ],
        ),
      ),
    );
    final outer = tester.state<ScrollableState>(find.byType(Scrollable).first);
    final inner = tester.state<ScrollableState>(
      find.descendant(
        of: find.byKey(const ValueKey('inner')),
        matching: find.byType(Scrollable),
      ),
    );
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    // A notch over the top of the page starts the outer glide...
    await tester.sendEventToBinding(
      pointer.hover(tester.getCenter(find.text('Top'))),
    );
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 10)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // ...and a notch over the inner list moments later scrolls that list.
    final over = tester.getCenter(find.byKey(const ValueKey('inner')));
    await tester.sendEventToBinding(pointer.hover(over));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
    await tester.pumpAndSettle();
    expect(inner.position.pixels, 100);
    expect(outer.position.pixels, 10);
  });
}
