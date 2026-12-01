import 'dart:io';

import 'package:client/commands.dart';
import 'package:client/data/local_store.dart';
import 'package:client/data/repo.dart';
import 'package:core/core.dart';
import 'package:flutter_test/flutter_test.dart';

// Matches CommandsTests in HabitsCoreTests/CoreTests.swift.
void main() {
  Repo repo() =>
      Repo(LocalStore.inMemory(), clock: () => DateTime(2026, 11, 28, 10));
  Outcome run(Repo r, List<String> args) => runCommandOn(args, r);

  test('habits can be added, planned and checked in', () {
    final r = repo();
    expect(
      run(r, [
        'add-habit', 'Read', '--days', 'mon,wed,fri', '--time', '9:05', //
        '--identity', 'I am a reader', '--start-small', 'Read one page',
        '--after', 'After I pour my coffee',
      ]).status,
      0,
    );
    final h = r.habits.single;
    expect(h.weekdays, {1, 3, 5});
    expect(h.plan.time, '09:05');
    expect(h.plan.identity, 'a reader');
    expect(h.plan.stackAfter, 'pour my coffee');
    expect(h.plan.twoMinute, 'Read one page');

    expect(run(r, ['check', 'read']).status, 0);
    expect(r.isHabitDone(h.id, r.today), isTrue);
    expect(run(r, ['uncheck', 'Read', '--day', 'today']).status, 0);
    expect(r.isHabitDone(h.id, r.today), isFalse);
    expect(run(r, ['day-off', 'rea', '--day', 'yesterday']).status, 0);
    expect(r.isHabitOff(h.id, addDays(r.today, -1)), isTrue);
    expect(
      run(r, ['day-off', 'Read', '--day', 'yesterday', '--undo']).status,
      0,
    );
    expect(r.isHabitOff(h.id, addDays(r.today, -1)), isFalse);

    expect(
      run(r, [
        'edit-habit', 'Read', '--start-small', 'Read five pages', //
        '--name', 'Reading',
      ]).status,
      0,
    );
    final edited = r.habit(h.id)!;
    expect(edited.name, 'Reading');
    expect(edited.plan.sizeHistory.map((v) => v.text), [
      'Read one page',
      'Read five pages',
    ]);

    expect(run(r, ['archive-habit', 'Reading']).status, 0);
    expect(r.habits, isEmpty);
  });

  test('tasks can be added, changed and finished', () {
    final r = repo();
    final added = run(r, [
      'add-task', 'Pay the rent', '--due', '2026-12-01', '--important', //
    ]);
    expect(added.status, 0);
    expect(added.output, contains('"ok": true'));
    final t = r.tasks.single;
    expect((t.due, t.important, t.urgent), ('2026-12-01', true, false));
    expect(
      run(r, [
        'edit-task', 'rent', '--urgent', 'yes', '--important', 'no', //
        '--due', 'none',
      ]).status,
      0,
    );
    final e = r.tasks.single;
    expect((e.urgent, e.important, e.due), (true, false, null));
    expect(run(r, ['done-task', 'Pay the rent']).status, 0);
    expect(r.tasks.single.done, isTrue);
    expect(run(r, ['reopen-task', 'Pay the rent']).status, 0);
    expect(r.tasks.single.done, isFalse);
    expect(run(r, ['delete-task', t.id]).status, 0);
    expect(r.tasks, isEmpty);
  });

  test('reflect commands', () {
    final r = repo();
    expect(
      run(r, ['add-scorecard', 'Check my phone', '--rating', 'bad']).status,
      0,
    );
    expect(r.scorecard.single.rating, '-');
    expect(run(r, ['review', 'went-well', 'Read every night']).status, 0);
    expect(r.review(r.today).answers['wentWell'], 'Read every night');
  });

  test('problems say why and change nothing', () {
    final r = repo();
    r.createHabit({'name': 'Read'});
    r.createHabit({'name': 'Read the news'});
    final ambiguous = run(r, ['check', 'rea']);
    expect(ambiguous.status, 1);
    expect(ambiguous.error, contains('matches more than one habit'));
    expect(run(r, ['check', 'Read']).status, 0);
    expect(
      run(r, ['check', 'Walk']).error,
      contains("There's no habit called “Walk”"),
    );
    expect(run(r, ['check', 'Read', '--day', '2026-02-31']).status, 2);
    expect(run(r, ['add-task', 'Pay', '--sometime']).status, 2);
    expect(run(r, ['nope']).status, 2);
    expect(r.tasks, isEmpty);
  });

  test("the app picks up a command's changes", () {
    final dir = Directory.systemTemp.createTempSync('cli');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/data.sqlite';
    final app = LocalStore.open(path);
    addTearDown(app.dispose);
    final appRepo = Repo(app);
    final read = appRepo.createHabit({'name': 'Read'});

    final tool = LocalStore.open(path, separateDevice: true);
    addTearDown(tool.dispose);
    expect(tool.nodeId, isNot(app.nodeId));
    expect(runCommandOn(['check', 'Read'], Repo(tool)).status, 0);

    var heard = false;
    app.addListener(() => heard = true);
    expect(app.reloadIfChangedElsewhere(), isTrue);
    expect(appRepo.isHabitDone(read, appRepo.today), isTrue);
    expect(heard, isTrue); // so the screens update and sync sends it
    expect(app.reloadIfChangedElsewhere(), isFalse);
    expect(app.pendingCount, greaterThan(1));
  });

  test('an exact task title wins over a partial one', () {
    final r = repo();
    final paid = r.addTask('Pay rent');
    r.setTaskDone(paid, true);
    final soon = r.addTask('Pay rent soon');
    expect(run(r, ['delete-task', 'Pay rent']).status, 0);
    expect(r.tasks.map((t) => t.id), [soon]);
  });
}
