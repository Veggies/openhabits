import 'package:client/data/local_store.dart';
import 'package:client/data/repo.dart';
import 'package:core/core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show go, pumpApp;

void main() {
  // A Wednesday.
  final now = DateTime(2026, 11, 18, 12);
  final today = DateTime(2026, 11, 18);

  test("today's progress leaves out days off and habits not due", () {
    final repo = Repo(LocalStore.inMemory(), clock: () => now);
    final read = repo.createHabit({'name': 'Read'});
    final walk = repo.createHabit({'name': 'Walk'});
    final gym = repo.createHabit({
      'name': 'Gym',
      'weekdays': [1, 5], // Monday and Friday
    });
    final rest = repo.createHabit({'name': 'Stretch'});
    repo.setHabitOff(rest, today, true);
    expect(repo.todayProgress(), (done: 0, total: 2));
    repo.setHabitDone(read, today, true);
    repo.setHabitDone(walk, today, true);
    expect(repo.todayProgress(), (done: 2, total: 2));
    // Doing one that wasn't due counts as well.
    repo.setHabitDone(gym, today, true);
    expect(repo.todayProgress(), (done: 3, total: 3));
  });

  testWidgets('ticking a habit today says what it means', (tester) async {
    final repo = await pumpApp(tester, const Size(420, 900), clock: () => now);
    final id = repo.createHabit({'name': 'Read', 'identity': 'a reader'});
    repo.updateHabit(id, {
      'createdAt': DateTime(2026, 11, 1).toUtc().toIso8601String(),
    });
    for (final d in [13, 14, 15, 16, 17]) {
      repo.setHabitDone(id, DateTime(2026, 11, d), true);
    }
    await tester.pumpAndSettle();
    expect(find.text('0 of 1 done today'), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('today-$id')));
    await tester.pumpAndSettle();
    expect(
      find.text("6 days in a row. That's one more vote for being a reader."),
      findsOneWidget,
    );
    expect(find.text('1 of 1 done today'), findsOneWidget);
    expect(find.text(Cheer.dayComplete), findsOneWidget);

    // The line goes away by itself.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.textContaining('days in a row'), findsNothing);
    expect(find.text(Cheer.dayComplete), findsOneWidget);

    // Unticking is quiet: no line, and the day isn't complete any more.
    await tester.tap(find.byKey(ValueKey('today-$id')));
    await tester.pumpAndSettle();
    expect(find.textContaining('days in a row'), findsNothing);
    expect(find.text(Cheer.dayComplete), findsNothing);
    expect(find.text('0 of 1 done today'), findsOneWidget);
  });

  testWidgets('a new habit is welcomed until you first tick it', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1400, 900), clock: () => now);
    await tester.tap(find.text('New habit'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Floss');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    const welcome =
        'Your new habit is ready. Tick it off today to start your streak.';
    expect(find.text(welcome), findsOneWidget);

    await tester.tap(find.byTooltip('Done today'));
    await tester.pumpAndSettle();
    expect(find.text(welcome), findsNothing);
    expect(
      find.text('Day one is done. Every streak starts with this one.'),
      findsOneWidget,
    );
  });

  testWidgets('a finished task is crossed out before it moves to Finished', (
    tester,
  ) async {
    final repo = await pumpApp(tester, const Size(420, 900), clock: () => now);
    repo.addTask('Pay the rent', due: today);
    await go(tester, 'Tasks');

    await tester.tap(find.byTooltip('Mark Pay the rent as done'));
    await tester.pump(const Duration(milliseconds: 200));
    // Saved straight away, but still in Today for a moment.
    expect(repo.tasks.single.done, isTrue);
    expect(find.text('Pay the rent'), findsOneWidget);
    expect(find.text("That's everything on today's list."), findsNothing);

    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    expect(find.text("That's everything on today's list."), findsOneWidget);
    expect(find.text('Show finished tasks (1)'), findsOneWidget);
  });
}
