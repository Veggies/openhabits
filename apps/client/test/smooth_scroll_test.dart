import 'package:client/ui/common.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A mouse-wheel notch should glide the list to where it points, rather
/// than jump there in one frame.
void main() {
  Widget list({bool reduceMotion = false}) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: CenteredListView(
        maxWidth: 600,
        children: [
          for (var i = 0; i < 100; i++)
            SizedBox(height: 50, child: Text('Row $i')),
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
}
