import 'package:client/ui/segmented.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The app's Mac-style switch, used for the tabs, Focus or Break, List or
/// Matrix, and Build or Break.
void main() {
  Future<List<String>> pump(WidgetTester tester, {String? selected}) async {
    final picked = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: StatefulBuilder(
            builder: (context, setState) => MacSegmented<String>(
              segments: const [('a', 'Today'), ('b', 'Progress')],
              selected: selected,
              onChanged: (v) => setState(() {
                picked.add(v);
                selected = v;
              }),
            ),
          ),
        ),
      ),
    );
    return picked;
  }

  testWidgets('tapping an option picks it', (tester) async {
    final picked = await pump(tester, selected: 'a');
    await tester.tap(find.text('Progress'));
    await tester.pumpAndSettle();
    expect(picked, ['b']);
    // Screen readers hear which option is picked.
    expect(
      tester.getSemantics(find.text('Progress')),
      isSemantics(label: 'Progress', isButton: true, isSelected: true),
    );
    expect(
      tester.getSemantics(find.text('Today')),
      isSemantics(label: 'Today', isButton: true, isSelected: false),
    );
  });

  testWidgets('every option is as wide as the widest', (tester) async {
    await pump(tester, selected: 'a');
    double width(String label) => tester
        .getSize(
          find.ancestor(of: find.text(label), matching: find.byType(InkWell)),
        )
        .width;
    expect(width('Today'), width('Progress'));
  });

  testWidgets('nothing is picked when there is no choice yet', (tester) async {
    await pump(tester);
    expect(find.byType(AnimatedAlign), findsNothing);
  });

  testWidgets('it grows to fit bigger text', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Center(
            child: MacSegmented<String>(
              segments: const [('a', 'Today'), ('b', 'Progress')],
              selected: 'a',
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    final control = tester.getRect(find.byType(MacSegmented<String>));
    for (final label in ['Today', 'Progress']) {
      final text = tester.getRect(find.text(label));
      // The label gets all the height its text needs, so nothing is cut off.
      final paragraph = tester.renderObject<RenderBox>(find.text(label));
      expect(
        paragraph.size.height,
        greaterThanOrEqualTo(
          paragraph.getMaxIntrinsicHeight(paragraph.size.width),
        ),
      );
      expect(text.top, greaterThanOrEqualTo(control.top));
      expect(text.bottom, lessThanOrEqualTo(control.bottom));
      // Still centred top to bottom.
      expect(text.center.dy, closeTo(control.center.dy, 1));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('at normal text size it stays 30 high', (tester) async {
    await pump(tester, selected: 'a');
    expect(tester.getSize(find.byType(MacSegmented<String>)).height, 30);
  });
}
