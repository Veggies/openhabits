import 'package:client/data/local_store.dart';
import 'package:client/data/repo.dart';
import 'package:core/core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show go, pumpApp;

void main() {
  // Matches `addingTickingOffAndDeleting` in HabitsCoreTests/CoreTests.swift.
  test('adding, ticking off and deleting tasks', () {
    var now = DateTime(2026, 11, 28, 9);
    final r = Repo(LocalStore.inMemory(), clock: () => now);
    final today = r.today;
    final rent = r.addTask(
      ' Pay the rent ',
      due: today,
      important: true,
      urgent: true,
    );
    final juggle = r.addTask('Learn to juggle');
    final dentist = r.addTask('Call the dentist', due: addDays(today, 1));
    final late = r.addTask('Return the library book', due: addDays(today, -3));
    ids(List<TaskItem> l) => [for (final t in l) t.id];

    expect(r.tasks.firstWhere((t) => t.id == rent).title, 'Pay the rent');
    expect(ids(r.tasksIn(TaskGroup.today)), [rent, late]);
    expect(ids(r.tasksIn(TaskGroup.upcoming)), [dentist]);
    expect(ids(r.tasksIn(TaskGroup.someday)), [juggle]);
    expect(ids(r.tasksInBox(TaskQuadrant.doNow)), [rent]);
    expect(ids(r.tasksForToday), [rent, late]);

    r.setTaskDone(rent, true);
    expect(ids(r.tasksIn(TaskGroup.done)), [rent]);
    expect(r.tasksInBox(TaskQuadrant.doNow), isEmpty);
    expect(ids(r.finishedTodayInBox(TaskQuadrant.doNow)), [rent]);
    expect(r.finishedTodayInBox(TaskQuadrant.later), isEmpty);
    expect(ids(r.tasksForToday), [late, rent]);
    r.setTaskDone(rent, false);
    expect(r.tasks.firstWhere((t) => t.id == rent).doneAt, isNull);
    expect(ids(r.tasksInBox(TaskQuadrant.doNow)), [rent]);
    expect(r.finishedTodayInBox(TaskQuadrant.doNow), isEmpty);

    // Taking the date away moves it to someday.
    r.updateTask(
      dentist,
      title: 'Call the dentist',
      due: null,
      important: false,
      urgent: true,
    );
    expect(ids(r.tasksIn(TaskGroup.someday)), [dentist, juggle]);
    expect(ids(r.tasksInBox(TaskQuadrant.keepQuick)), [dentist]);

    r.deleteTask(juggle);
    expect(r.tasks.any((t) => t.id == juggle), isFalse);

    // The next day, yesterday's finished task drops off Today.
    r.setTaskDone(late, true);
    expect(ids(r.finishedTodayInBox(TaskQuadrant.later)), [late]);
    now = DateTime(2026, 11, 29, 9);
    expect(ids(r.tasksForToday), [rent]);
    // It leaves its box on the matrix too, but stays with the finished tasks.
    expect(r.finishedTodayInBox(TaskQuadrant.later), isEmpty);
    expect(ids(r.tasksIn(TaskGroup.done)), [late]);

    // Finished tasks groups them by the day they were ticked off.
    r.setTaskDone(dentist, true);
    expect(r.finishedByDay.map((g) => g.day), [
      DateTime(2026, 11, 29),
      DateTime(2026, 11, 28),
    ]);
    expect(r.finishedByDay.map((g) => ids(g.tasks)), [
      [dentist],
      [late],
    ]);
  });

  for (final (name, size) in [
    ('desktop', const Size(1400, 900)),
    ('phone', const Size(400, 860)),
  ]) {
    testWidgets('$name: add a task, see it today, and sort it in the matrix', (
      tester,
    ) async {
      final repo = await pumpApp(tester, size);
      repo.createHabit({'name': 'Read'});
      await go(tester, 'Tasks');

      // Added quickly, it has no date or marks.
      await tester.enterText(
        find.widgetWithText(TextField, 'New task'),
        'Learn to juggle',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(repo.tasks.map((t) => t.title), ['Learn to juggle']);
      expect(find.text('SOMEDAY'), findsOneWidget);

      // Give it today's date and mark it important and urgent.
      await tester.tap(find.text('Learn to juggle'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Important'));
      await tester.tap(find.text('Urgent'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('This one goes in “Do it now.”'),
        findsOneWidget,
      );
      await tester.tap(find.text('Due date'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('TODAY'), findsOneWidget);

      await tester.tap(find.text('Matrix'));
      await tester.pumpAndSettle();
      expect(
        repo.tasksInBox(TaskQuadrant.doNow).single.title,
        'Learn to juggle',
      );
      expect(find.text('Learn to juggle'), findsOneWidget);

      // It shows with today's habits, and can be ticked off there.
      await go(tester, name == 'phone' ? 'Habits' : 'Today');
      expect(find.text('Learn to juggle'), findsOneWidget);
      await tester.tap(find.byTooltip('Mark Learn to juggle as done'));
      await tester.pumpAndSettle();
      expect(repo.tasks.single.done, isTrue);
      expect(find.text('Learn to juggle'), findsOneWidget); // stays for today
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'a task finished in the matrix stays there to untick, with Undo',
    (tester) async {
      final repo = await pumpApp(tester, const Size(400, 860));
      repo.addTask('Pay the rent', important: true, urgent: true);
      await go(tester, 'Tasks');
      await tester.tap(find.text('Matrix'));
      await tester.pumpAndSettle();

      // Ticked off, it says so, and Undo brings it back.
      await tester.tap(find.byTooltip('Mark Pay the rent as done'));
      await tester.pumpAndSettle();
      expect(find.text('Pay the rent completed!'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(repo.tasks.single.done, isFalse);

      // The message goes away by itself after a few seconds.
      await tester.tap(find.byTooltip('Mark Pay the rent as done'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Pay the rent completed!'), findsNothing);
      await tester.tap(find.byTooltip('Mark Pay the rent as not done'));
      await tester.pumpAndSettle();

      // It stays in its box for the rest of the day, so you can untick it.
      await tester.tap(find.byTooltip('Mark Pay the rent as done'));
      await tester.pumpAndSettle();
      expect(find.text('Pay the rent'), findsOneWidget);
      await tester.tap(find.byTooltip('Mark Pay the rent as not done'));
      await tester.pumpAndSettle();
      expect(repo.tasks.single.done, isFalse);
    },
  );

  for (final (name, size) in [
    ('desktop', const Size(1400, 900)),
    ('phone', const Size(400, 860)),
  ]) {
    testWidgets('$name: an older finished task can be brought back', (
      tester,
    ) async {
      var now = DateTime(2026, 11, 28, 9);
      final repo = await pumpApp(tester, size, clock: () => now);
      final id = repo.addTask('Book the flights', important: true);
      repo.setTaskDone(id, true);
      now = DateTime(2026, 11, 29, 9);
      await go(tester, 'Tasks');
      await tester.tap(find.text('Matrix'));
      await tester.pumpAndSettle();
      expect(find.text('Book the flights'), findsNothing); // yesterday's

      if (name == 'desktop') {
        await tester.tap(find.text('Finished tasks'));
      } else {
        await tester.tap(find.byTooltip('Finished tasks'));
      }
      await tester.pumpAndSettle();
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.text('Plan it'), findsWidgets); // the box it goes back to
      await tester.tap(find.byTooltip('Mark Book the flights as not done'));
      await tester.pumpAndSettle();
      expect(repo.tasks.single.done, isFalse);

      if (name == 'phone') {
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      expect(find.text('Book the flights'), findsOneWidget); // in its box
    });
  }

  for (final (name, size) in [
    ('desktop', const Size(1400, 900)),
    ('phone', const Size(400, 860)),
  ]) {
    testWidgets("$name: today's tasks show on Habits with no habits yet", (
      tester,
    ) async {
      final repo = await pumpApp(tester, size);
      repo.addTask('Pay the rent', due: repo.today);
      await tester.pumpAndSettle();
      expect(find.text('Pay the rent'), findsOneWidget);
    });
  }

  testWidgets('Settings from the gear keeps a way back when widened', (
    tester,
  ) async {
    await pumpApp(tester, const Size(400, 860));
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(1400, 900);
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Show the tour again'), findsNothing);
  });

  testWidgets('a due date far in the past can still be changed', (
    tester,
  ) async {
    final repo = await pumpApp(tester, const Size(1400, 900));
    repo.addTask('Old task', due: DateTime(repo.today.year - 20, 1, 1));
    await go(tester, 'Tasks');
    await tester.tap(find.text('Old task'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change date'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('OK'), findsOneWidget);
  });
}
