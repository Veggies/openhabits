import 'dart:convert';
import 'dart:io';

import 'package:core/core.dart';
import 'package:client/data/focus_controller.dart';
import 'package:client/data/local_store.dart';
import 'package:client/data/repo.dart';
import 'package:client/data/sync_engine.dart';
import 'package:client/data/updater.dart';
import 'package:client/main.dart';
import 'package:client/ui/common.dart';
import 'package:client/ui/habit_editor.dart';
import 'package:client/ui/update_bar.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

Future<Repo> pumpApp(
  WidgetTester tester,
  Size size, {
  bool onboarded = true,
  DateTime Function()? clock,
  Updater Function(LocalStore store)? updater,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = LocalStore.inMemory();
  if (onboarded) store.setMeta('onboarded', '1');
  final repo = Repo(store, clock: clock);
  await tester.pumpWidget(
    App(
      repo: repo,
      sync: SyncEngine(store),
      focus: FocusController(repo, clock: tester.binding.clock.now),
      updater: updater?.call(store),
    ),
  );
  return repo;
}

/// A destination in the app's navigation: the bottom bar on phones, the
/// tabs across the top on computers.
Finder nav(String label) => find.descendant(
  of: find.byWidgetPredicate(
    (w) => w is NavigationBar || w is MacSegmented<AppTab>,
  ),
  matching: find.text(label),
);

/// Goes to a screen. On computers, Settings is a button, not a tab.
Future<void> go(WidgetTester tester, String label) async {
  final tab = nav(label);
  await tester.tap(tab.evaluate().isNotEmpty ? tab : find.byTooltip(label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the habit list shows this week, from the chosen first day', (
    tester,
  ) async {
    // A Wednesday, with weeks starting on Monday.
    final now = DateTime(2026, 11, 18, 12);
    final repo = await pumpApp(tester, const Size(420, 900), clock: () => now);
    repo.setPrefs({'weekStart': DateTime.monday});
    final id = repo.createHabit({'name': 'Read'});
    await tester.pumpAndSettle();

    // Monday to Sunday, in order, under the circles.
    final names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final xs = [for (final n in names) tester.getCenter(find.text(n)).dx];
    expect(xs, orderedEquals([...xs]..sort()));

    // Earlier this week can be ticked; later this week can't, yet.
    await tester.tap(find.text('Mon'));
    await tester.tap(find.text('Fri'));
    await tester.pumpAndSettle();
    expect(repo.isHabitDone(id, DateTime(2026, 11, 16)), isTrue);
    expect(repo.isHabitDone(id, DateTime(2026, 11, 20)), isFalse);
    // Tapping a later day does nothing at all (it doesn't open the habit).
    expect(find.text('Your plan'), findsNothing);

    // With weeks starting on Sunday, the row starts on Sunday instead.
    repo.setPrefs({'weekStart': DateTime.sunday});
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(find.text('Sun')).dx,
      lessThan(tester.getCenter(find.text('Mon')).dx),
    );
  });

  for (final (name, size) in [
    ('desktop', const Size(1400, 900)),
    ('phone', const Size(400, 860)),
  ]) {
    testWidgets('$name: visit every screen', (tester) async {
      final repo = await pumpApp(tester, size);
      repo.createHabit({'name': 'Read'});
      expect(find.text('Calendar'), findsNothing);
      // On phones the bar fits five tabs, so Settings is a gear on Habits
      // and opens as its own page.
      final tabs = name == 'phone'
          ? ['Tasks', 'Progress', 'Reflect', 'Focus', 'Habits', 'Settings']
          : ['Tasks', 'Progress', 'Reflect', 'Focus', 'Settings', 'Today'];
      for (final tab in tabs) {
        await go(tester, tab);
        expect(tester.takeException(), isNull, reason: tab);
      }
      if (name == 'phone') {
        expect(nav('Settings'), findsNothing);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      expect(find.text('Read'), findsWidgets);
    });
  }

  testWidgets('the habit editor scrolls from anywhere in the window', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1400, 500));
    await tester.tap(find.text('New habit'));
    await tester.pumpAndSettle();

    final before = tester.getTopLeft(find.text('Repeat on')).dy;
    // Mouse wheel near the window's left edge, far outside the form.
    tester.binding.handlePointerEvent(
      const PointerScrollEvent(
        position: Offset(30, 300),
        scrollDelta: Offset(0, 200),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Repeat on')).dy, lessThan(before));
  });

  for (final (name, size) in [
    ('desktop', const Size(1400, 900)),
    ('phone', const Size(400, 860)),
  ]) {
    testWidgets('$name: Reflect has the weekly review and the scorecard', (
      tester,
    ) async {
      final repo = await pumpApp(tester, size);
      repo.createHabit({'name': 'Read'});
      await tester.pumpAndSettle();

      // With few habits, the list suggests the scorecard, in Reflect.
      await tester.tap(find.text('Not sure what to work on?'));
      await tester.pumpAndSettle();
      expect(find.text('Scorecard'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Check phone in bed');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(repo.scorecard.single.text, 'Check phone in bed');
      // Rated with coloured pills.
      await tester.tap(find.byTooltip('Hurts'));
      await tester.pumpAndSettle();
      expect(repo.scorecard.single.rating, '-');

      await tester.tap(find.text('Weekly review'));
      await tester.pumpAndSettle();
      expect(find.text('How the week went'), findsOneWidget);
    });
  }

  testWidgets("a Progress square's details stay inside the window", (
    tester,
  ) async {
    const size = Size(600, 900);
    final repo = await pumpApp(tester, size);
    final today = dateOnly(DateTime.now());
    final id = repo.createHabit({
      'name': 'A habit with quite a long name, to make a wide bubble',
      'weekdays': [1, 2, 3, 4, 5, 6, 7],
    });
    repo.updateHabit(id, {
      'createdAt': addDays(today, -40).toUtc().toIso8601String(),
    });
    await go(tester, 'Progress');
    final squares = find.byWidgetPredicate(
      (w) => w is Semantics && (w.properties.tooltip ?? '').contains('Week'),
    );
    expect(squares, findsWidgets);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    for (var i = 0; i < squares.evaluate().length; i++) {
      final square = squares.at(i);
      final at = tester.getCenter(square);
      if (at.dx < 0 || at.dx > size.width) continue; // scrolled out of view
      final details = tester.widget<Semantics>(square).properties.tooltip!;
      await mouse.moveTo(at);
      await mouse.down(at);
      await mouse.up();
      await tester.pump();
      final bubble = tester.getRect(find.text(details));
      expect(bubble.left, greaterThanOrEqualTo(0));
      expect(bubble.right, lessThanOrEqualTo(size.width));
      // Click again to close it.
      await mouse.down(at);
      await mouse.up();
      await tester.pump();
    }
    await mouse.removePointer();
  });

  testWidgets("scrolling closes a Progress square's details", (tester) async {
    final repo = await pumpApp(tester, const Size(1000, 500));
    for (var i = 0; i < 12; i++) {
      repo.createHabit({'name': 'Habit $i'});
    }
    await go(tester, 'Progress');
    final square = find
        .byWidgetPredicate(
          (w) =>
              w is Semantics &&
              (w.properties.tooltip ?? '').startsWith('Habit 0\n'),
        )
        .first;
    final details = tester.widget<Semantics>(square).properties.tooltip!;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(square));
    await mouse.down(tester.getCenter(square));
    await mouse.up();
    await tester.pump();
    expect(find.text(details), findsOneWidget);
    // A wheel notch scrolls the page, and the bubble goes rather than
    // drifting with its square.
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: const Offset(500, 450),
        scrollDelta: const Offset(0, 100),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(details), findsNothing);
    await mouse.removePointer();
  });

  testWidgets('size check-in: grow it, and see it on the Progress tab', (
    tester,
  ) async {
    final repo = await pumpApp(tester, const Size(1400, 900));
    final today = dateOnly(DateTime.now());
    final id = repo.createHabit({
      'name': 'Read',
      'color': 0xFF3F51B5,
      'weekdays': [1, 2, 3, 4, 5, 6, 7],
      'twoMinute': 'Read one page',
    });
    final walk = repo.createHabit({'name': 'Walk', 'color': 0xFF009688});
    for (final h in [id, walk]) {
      repo.updateHabit(h, {
        'createdAt': addDays(today, -40).toUtc().toIso8601String(),
      });
    }
    for (var d = 0; d < 14; d++) {
      if (d != 3) repo.setHabitDone(id, addDays(today, -d), true);
    }
    await tester.pumpAndSettle();

    expect(find.text('Read one page'), findsOneWidget);
    await tester.tap(find.text('Time for a check-in'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('you did this on 13 of the 14 days it was scheduled'),
      findsOneWidget,
    );
    expect(find.text('Is it starting to feel too easy?'), findsOneWidget);
    expect(find.text('Keep it as it is'), findsOneWidget);
    expect(find.text('This feels right, stop asking'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Your new version'),
      'Read five pages',
    );
    await tester.tap(find.text('Make it bigger'));
    await tester.pumpAndSettle();
    expect(repo.habit(id)!.plan.twoMinute, 'Read five pages');
    expect(find.textContaining('Read five pages'), findsOneWidget);
    expect(find.text('Time for a check-in'), findsNothing);

    final scroll = repo.createHabit({
      'name': 'Scrolling in bed',
      'kind': 'quit',
    });
    repo.updateHabit(scroll, {
      'createdAt': addDays(today, -40).toUtc().toIso8601String(),
    });
    // Stayed clear every day of the last four weeks but one.
    for (var d = 0; d < 28; d++) {
      if (d != 2) repo.setHabitDone(scroll, addDays(today, -d), true);
    }
    await tester.tap(find.text('Progress'));
    await tester.pumpAndSettle();
    // One button for the period, which opens a menu of them all, and one
    // for which habits to show.
    expect(find.text('All habits'), findsOneWidget);
    await tester.tap(find.text('Since you started'));
    await tester.pumpAndSettle();
    for (final range in ['1 month', '3 months', '6 months', '1 year']) {
      expect(find.widgetWithText(MenuItemButton, range), findsOneWidget);
    }
    await tester.tap(find.widgetWithText(MenuItemButton, '3 months'));
    await tester.pumpAndSettle();
    expect(find.text('3 months'), findsOneWidget); // now the button's label

    // Each habit says how the last four weeks went, in words.
    expect(find.text('BUILDING'), findsOneWidget);
    expect(find.text('BREAKING'), findsOneWidget);
    // The period is part of each line, so nothing needs a heading.
    expect(find.text('Last 4 weeks'), findsNothing);
    expect(find.text('27 of the last 28 days clear'), findsOneWidget);
    final read = repo.record(repo.habit(id)!, repo.clock(), 28);
    expect(
      find.text('${read.done} of the last ${read.scheduled} days'),
      findsOneWidget,
    );

    // Clicking or tapping a square says how that week went, and what the
    // version changed from and to. Screen readers hear it too.
    final week = repo.weekRecord(
      repo.habit(id)!,
      startOfWeek(today, repo.weekStart),
    );
    final details =
        'Read\nThis week: ${week.done} of ${week.scheduled} '
        'day${week.scheduled == 1 ? '' : 's'} so far\n\n'
        'You changed your version on ${fullDate(today)}\n'
        'From: Read one page\nTo: Read five pages';
    Finder square(String details) => find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.tooltip == details,
    );
    expect(square(details), findsOneWidget);

    // Clicking a square with the mouse opens its week, as a tap does.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(5, 5));
    Future<void> click(Offset at) async {
      await mouse.moveTo(at);
      await mouse.down(at);
      await mouse.up();
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(find.text(details), findsNothing);
    await click(tester.getCenter(square(details)));
    expect(find.text(details), findsOneWidget);

    // Moving the mouse on to another square doesn't open that one: only a
    // click does.
    final lastWeekStart = addDays(startOfWeek(today, repo.weekStart), -7);
    final lastWeek = repo.weekRecord(repo.habit(id)!, lastWeekStart);
    final lastWeekDetails =
        'Read\nWeek of ${shortDate(lastWeekStart)}: '
        '${lastWeek.done} of ${lastWeek.scheduled} days';
    await mouse.moveTo(tester.getCenter(square(lastWeekDetails)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(lastWeekDetails), findsNothing);
    // A click anywhere else closes it.
    await click(const Offset(5, 5));
    expect(find.text(details), findsNothing);
    await mouse.removePointer();

    // Switching a habit off in the filter menu hides its row, and the
    // button says how many are showing.
    await tester.tap(find.text('All habits'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxMenuButton, 'Walk'));
    await tester.pumpAndSettle();
    await tester.tapAt(Offset.zero); // close the menu
    await tester.pumpAndSettle();
    expect(find.text('2 of 3 habits'), findsOneWidget);
    expect(find.byKey(const ValueKey('progress-grid')), findsOneWidget);
    expect(find.text('Walk'), findsNothing);
    expect(find.text('Read'), findsWidgets);
  });

  testWidgets('habits can be created and checked in', (tester) async {
    final repo = await pumpApp(tester, const Size(1400, 900));
    await tester.tap(find.text('New habit'));
    await tester.pumpAndSettle();
    // Days are one row, starting on Sunday.
    final sun = tester.getCenter(find.text('Sun'));
    final sat = tester.getCenter(find.text('Sat'));
    expect(sun.dy, sat.dy);
    expect(sun.dx, lessThan(sat.dx));
    await tester.enterText(find.byType(TextField).first, 'Meditate');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Meditate'), findsWidgets); // card and overview

    await tester.tap(find.byTooltip('Done today'));
    await tester.pumpAndSettle();
    expect(repo.streak(repo.habits.single), 1);
    expect(find.byTooltip('A streak of 1 day'), findsOneWidget);
  });

  testWidgets('the Today column header stays on one line', (tester) async {
    // A Wednesday, so the week has a "Mon" column to compare with.
    final repo = await pumpApp(
      tester,
      const Size(1400, 900),
      clock: () => DateTime(2026, 11, 18, 12),
    );
    repo.createHabit({
      'name': 'Read',
      'weekdays': [1, 2, 3, 4, 5, 6, 7],
    });
    await tester.pumpAndSettle();
    // The header's "Today" is wider than its column here, as it is with
    // some fonts on Linux and Windows. It should spill a little to the
    // sides rather than wrap, and stay centred over today's circle.
    final header = find.text('Today').last;
    final line = tester.getSize(find.text(weekdayShort(1)).first).height;
    expect(tester.getSize(header).height, line);
    final today = find.byKey(ValueKey('today-${repo.habits.single.id}'));
    expect(tester.getCenter(header).dx, closeTo(tester.getCenter(today).dx, 1));
  });

  group('when a new day starts while the app is open', () {
    // Just before midnight on a Wednesday.
    late DateTime now;
    Future<void> open(WidgetTester tester) async {
      now = DateTime(2026, 11, 18, 23, 59, 55);
      final repo = await pumpApp(
        tester,
        const Size(1400, 900),
        clock: () => now,
      );
      repo.createHabit({
        'name': 'Read',
        'weekdays': [1, 2, 3, 4, 5, 6, 7],
      });
      await tester.pumpAndSettle();
      expect(find.text(weekdayShort(DateTime.thursday)), findsOneWidget);
      expect(find.text(weekdayShort(DateTime.wednesday)), findsNothing);
    }

    void expectThursday() {
      // "Today" has moved on to Thursday, and Wednesday is named again.
      expect(find.text(weekdayShort(DateTime.thursday)), findsNothing);
      expect(find.text(weekdayShort(DateTime.wednesday)), findsOneWidget);
    }

    testWidgets('the screen moves on to it by itself', (tester) async {
      await open(tester);
      now = DateTime(2026, 11, 19, 0, 0, 5);
      await tester.pump(const Duration(seconds: 10));
      expectThursday();
    });

    testWidgets('coming back to the app shows it straight away', (
      tester,
    ) async {
      await open(tester);
      void become(AppLifecycleState state) =>
          tester.binding.handleAppLifecycleStateChanged(state);
      become(AppLifecycleState.inactive);
      become(AppLifecycleState.hidden);
      now = DateTime(2026, 11, 19, 7);
      become(AppLifecycleState.inactive);
      become(AppLifecycleState.resumed);
      // Sooner than the regular check would notice.
      await tester.pump(const Duration(milliseconds: 100));
      expectThursday();
    });
  });

  testWidgets(
    'on a wide window, rows fill it like the Mac, with no hover text on the plan',
    (tester) async {
      final repo = await pumpApp(tester, const Size(2400, 900));
      repo.createHabit({
        'name': 'Read',
        'weekdays': [1, 2, 3, 4, 5, 6, 7],
        'twoMinute': 'Read one page',
        'stackAfter': 'pour my coffee',
      });
      await tester.pumpAndSettle();

      // The week sits at the window's right edge rather than in a centered
      // column, under its day labels.
      final today = tester.getCenter(find.byTooltip('Done today'));
      expect(today.dx, greaterThan(2400 - 400));
      expect(tester.getCenter(find.text('Today').last).dx, today.dx);

      // The plan line shows as text, with nothing popping up over it.
      final plan = find.text('Read one page · After I pour my coffee');
      expect(plan, findsOneWidget);
      expect(
        find.ancestor(of: plan, matching: find.byType(Tooltip)),
        findsNothing,
      );
    },
  );

  testWidgets('resting the pointer on something shows no pop-up', (
    tester,
  ) async {
    final repo = await pumpApp(tester, const Size(1400, 900));
    repo.createHabit({'name': 'Read'});
    await tester.pumpAndSettle();

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    for (final label in ['Done today', 'A streak of 0 days']) {
      await mouse.moveTo(tester.getCenter(find.byTooltip(label)));
      await tester.pump(const Duration(seconds: 3));
      // Only the label kept for screen readers, never a pop-up.
      expect(find.text(label), findsNothing);
    }
  });

  testWidgets('the new habit page has short day capsules, like the Mac', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1400, 900));
    await tester.tap(find.text('New habit'));
    await tester.pumpAndSettle();
    final day = find.ancestor(
      of: find.text('Sun'),
      matching: find.byType(InkWell),
    );
    expect(tester.getSize(day).height, lessThanOrEqualTo(36));
    expect(find.byType(MacSegmented<HabitKind>), findsOneWidget);
  });

  testWidgets('focus: one centred column, like the Mac', (tester) async {
    await pumpApp(tester, const Size(1400, 900));
    await go(tester, 'Focus');
    final start = tester.getCenter(find.text('Start'));
    final pomodoros = tester.getCenter(find.text("Today's pomodoros"));
    // Below the timer, not in a sidebar beside it.
    expect(pomodoros.dy, greaterThan(start.dy));
    expect((pomodoros.dx - start.dx).abs(), lessThan(340));
    expect(find.byType(VerticalDivider), findsNothing);
  });

  testWidgets('the top bar uses light line icons, like the Mac', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1400, 900));
    final gear = find.descendant(
      of: find.byTooltip('Settings'),
      matching: find.byType(Icon),
    );
    final icon = tester.widget<Icon>(gear);
    expect(icon.icon!.fontFamily, startsWith('MaterialSymbols'));
    expect(icon.size, 20);
    final style = IconTheme.of(tester.element(gear));
    expect(style.weight, iconWeight);
    // It keeps the theme's colour rather than turning black.
    final scheme = Theme.of(tester.element(gear)).colorScheme;
    expect(style.color, isNot(Colors.black));
    expect([scheme.onSurface, scheme.onSurfaceVariant], contains(style.color));
  });

  testWidgets('in dark mode the Settings gear is light, so it shows', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await pumpApp(tester, const Size(1400, 900));
    final gear = find.descendant(
      of: find.byTooltip('Settings'),
      matching: find.byType(Icon),
    );
    final color = IconTheme.of(tester.element(gear)).color!;
    expect(color.computeLuminance(), greaterThan(0.4));
  });

  testWidgets('the tour can be taken again from Settings', (tester) async {
    await pumpApp(tester, const Size(1400, 900));
    await go(tester, 'Settings');
    await tester.scrollUntilVisible(
      find.text('Show the tour again'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(find.text('Show the tour again'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show the tour again'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    // Straight to the tour: no need to connect again.
    expect(find.text('Check in each day'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Miss once, but never twice'), findsOneWidget);
    await tester.tap(find.text('Skip tour'));
    await tester.pumpAndSettle();
    await tester.tap(find.text("I'll do it later"));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start using OpenHabits'));
    await tester.pumpAndSettle();
    expect(
      find.text('Show the tour again'),
      findsOneWidget,
    ); // back in Settings
  });

  testWidgets('setup wizard: skip the server, take the tour, build a habit', (
    tester,
  ) async {
    final repo = await pumpApp(tester, const Size(500, 900), onboarded: false);
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(find.text('Connect to your server'), findsOneWidget);
    await tester.tap(find.text('Skip — use on this device only'));
    await tester.pumpAndSettle();

    // The tour, one page at a time.
    for (final title in [
      'Check in each day',
      'Miss once, but never twice',
      'Start small, then grow it',
      'Break bad habits too',
      'Give each habit a plan',
      "See how it's going",
      'Look back each week',
      'Focus, and earn your tomatoes',
      'On all your devices',
    ]) {
      expect(find.text(title), findsOneWidget);
      await tester.ensureVisible(
        find.text('Next').evaluate().isEmpty
            ? find.text('Continue')
            : find.text('Next'),
      );
      await tester.tap(
        find.text('Next').evaluate().isEmpty
            ? find.text('Continue')
            : find.text('Next'),
      );
      await tester.pumpAndSettle();
    }
    expect(find.text('Build your first habit?'), findsOneWidget);
    await tester.tap(find.text("Let's build one"));
    await tester.pumpAndSettle();

    Future<void> fill(String label, String text) async {
      await tester.enterText(find.widgetWithText(TextField, label), text);
      await tester.pump();
    }

    Future<void> next() async {
      await tester.ensureVisible(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }

    await fill('Who you want to become', 'a reader');
    await next();
    await fill('Habit', 'Read');
    // Starting small is optional: the boxes appear once it's switched on.
    expect(find.text('Your version for now'), findsNothing);
    await tester.tap(find.text('Start small and grow it'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('For a daily habit, "most days" means 12 out of 14.'),
      findsOneWidget,
    );
    await fill('Your version for now', 'Read one page');
    await next();
    // Clicking the "When" box itself opens the time picker.
    await tester.tap(find.widgetWithText(TextField, 'When'));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('07:00'), findsOneWidget);
    // "After I" is shown in front of the box; typing it too doesn't double it.
    await fill(
      'Right after something you already do',
      'After I pour my morning coffee',
    );
    await fill('Where', 'on the couch');
    await next();
    await fill('Reward', 'A square of chocolate');
    await next();
    expect(
      find.textContaining(
        'After I pour my morning coffee, I will read one page at 7:00 AM on the couch.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Create habit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start using OpenHabits'));
    await tester.pumpAndSettle();

    final habit = repo.habits.single;
    expect(habit.name, 'Read');
    expect(habit.plan.identity, 'a reader');
    expect(habit.plan.reward, 'A square of chocolate');
    expect(find.text('Read'), findsWidgets); // now in the app, in the list
  });

  testWidgets("saving the editor doesn't undo another device's edit", (
    tester,
  ) async {
    final repo = await pumpApp(tester, const Size(1400, 2400));
    final id = repo.createHabit({'name': 'Read', 'color': listColors[0]});
    await tester.pumpAndSettle();
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => HabitEditor(existing: repo.habit(id)),
          ),
        );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Read'),
      'Read before bed',
    );
    // While the editor is open, a sync brings a new colour from the laptop.
    repo.updateHabit(id, {'color': listColors[5]});
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(repo.habit(id)!.name, 'Read before bed');
    expect(repo.habit(id)!.color, listColors[5]);
  });

  testWidgets('the editor shows the four laws', (tester) async {
    // Tall enough that the whole editor is laid out without scrolling.
    await pumpApp(tester, const Size(1400, 2400));
    await tester.tap(find.text('New habit'));
    await tester.pumpAndSettle();
    for (final law in [
      'Make it obvious',
      'Make it attractive',
      'Make it easy',
      'Make it satisfying',
    ]) {
      expect(find.text(law), findsOneWidget);
    }
    await tester.tap(find.text('Break a habit'));
    await tester.pumpAndSettle();
    for (final law in [
      'Make it invisible',
      'Make it unattractive',
      'Make it difficult',
      'Make it unsatisfying',
    ]) {
      expect(find.text(law), findsOneWidget);
    }
  });

  testWidgets(
    "focus: lengths are adjustable and switching phases doesn't move the timer",
    (tester) async {
      await pumpApp(tester, const Size(1400, 900));
      await go(tester, 'Focus');
      expect(find.text('25:00'), findsOneWidget);
      await tester.tap(find.byTooltip('5 minutes more'));
      await tester.pump();
      expect(find.text('30:00'), findsOneWidget);

      // The minutes can be typed too.
      await tester.enterText(find.widgetWithText(TextField, '30'), '45');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(find.text('45:00'), findsOneWidget);

      // Just two phases: Focus and Break.
      expect(find.text('Long break'), findsNothing);
      final startButton = tester.getCenter(find.text('Start'));
      await tester.tap(find.text('Break').first);
      await tester.pumpAndSettle();
      expect(find.text('05:00'), findsOneWidget);
      expect(tester.getCenter(find.text('Start')), startButton);
    },
  );

  testWidgets('focus: a typed length counts when you go straight to Start', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1400, 900));
    await go(tester, 'Focus');
    await tester.enterText(find.widgetWithText(TextField, '25'), '40');
    await tester.tap(find.text('Start'));
    await tester.pump();
    expect(find.text('40:00'), findsOneWidget);
    await tester.tap(find.byTooltip('Reset'));
    await tester.pump();
  });

  testWidgets('focus: screen readers hear what the sound switch is for', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester, const Size(1400, 900));
    await go(tester, 'Focus');
    expect(
      tester.getSemantics(find.byType(Switch)),
      isSemantics(label: "Play a sound when time's up"),
    );
    semantics.dispose();
  });

  testWidgets("focus: the hidden Skip button can't be clicked", (tester) async {
    await pumpApp(tester, const Size(1400, 900));
    await go(tester, 'Focus');
    // Before you start, Skip is hidden but keeps its place.
    await tester.tap(find.byTooltip('Skip'), warnIfMissed: false);
    await tester.pump();
    expect(find.text('25:00'), findsOneWidget);
    expect(
      find.text('Work on one thing until the timer ends.'),
      findsOneWidget,
    );
  });

  testWidgets("focus: the keyboard can't change the length mid-session", (
    tester,
  ) async {
    await pumpApp(tester, const Size(1400, 900));
    await go(tester, 'Focus');
    await tester.enterText(find.widgetWithText(TextField, '25'), '40');
    await tester.tap(find.text('Start'));
    await tester.pump();
    expect(find.text('40:00'), findsOneWidget);

    final lengthRow = [
      find.widgetWithText(TextField, '40'),
      find.byTooltip('5 minutes less'),
      find.byTooltip('5 minutes more'),
    ];
    bool inLengthRow() {
      final focused = FocusManager.instance.primaryFocus?.context;
      if (focused == null) return false;
      return lengthRow.any(
        (f) => f.evaluate().any(
          (e) =>
              e == focused ||
              find
                  .descendant(
                    of: f,
                    matching: find.byElementPredicate((_) => true),
                  )
                  .evaluate()
                  .contains(focused),
        ),
      );
    }

    // Starting takes the cursor out of the minutes box...
    expect(inLengthRow(), isFalse);
    // ...and Tab skips over the length while the timer runs.
    for (var i = 0; i < 30; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(inLengthRow(), isFalse);
    }
    await tester.tap(find.byTooltip('Reset'));
    await tester.pump();
  });

  testWidgets('focus: looking at Break leaves the session running', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1400, 900));
    await go(tester, 'Focus');
    await tester.tap(find.text('Start'));
    await tester.pump();
    await tester.tap(find.text('Break').first);
    await tester.pump();
    expect(find.text('05:00'), findsOneWidget);
    expect(find.text('Your focus session is still going.'), findsOneWidget);
    expect(
      tester
          .widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator),
          )
          .value,
      0,
    );
    // A length typed here is the break's, not the running session's.
    await tester.enterText(find.widgetWithText(TextField, '5'), '10');
    await tester.pump();
    expect(find.text('10:00'), findsOneWidget);
    await tester.pump(const Duration(minutes: 1));
    await tester.tap(find.text('Back to Timer'));
    await tester.pump();
    expect(find.text('24:00'), findsOneWidget);
    await tester.pump();
    await tester.tap(find.byTooltip('Reset'));
    await tester.pump();
    // And it doesn't follow you back to Focus.
    expect(find.text('25:00'), findsOneWidget);
    expect(find.widgetWithText(TextField, '25'), findsOneWidget);
  });

  testWidgets('focus: the end is a quiet note that goes away by itself', (
    tester,
  ) async {
    final sounds = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemSound.play') sounds.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final repo = await pumpApp(tester, const Size(1400, 900));
    await go(tester, 'Focus');

    Future<void> runOut(int minutes) async {
      await tester.tap(find.text('Start'));
      await go(tester, 'Today');
      sounds.clear();
      await tester.pump(Duration(minutes: minutes, seconds: 1));
      await tester.pump();
    }

    await runOut(25);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text("Time's up"), findsOneWidget);
    expect(sounds, ['SystemSoundType.alert']);
    expect(repo.focusSessions, hasLength(1));
    await tester.pump(const Duration(minutes: 1, seconds: 1));
    expect(find.text("Time's up"), findsNothing);

    // With the sound off, there's only the note.
    await go(tester, 'Focus');
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await runOut(5);
    expect(find.text("Break's over"), findsOneWidget);
    expect(sounds, isEmpty);

    // It can be dismissed early.
    await go(tester, 'Focus');
    await tester.tap(find.byTooltip('Dismiss'));
    await go(tester, 'Today');
    expect(find.text("Break's over"), findsNothing);
  });

  testWidgets('missing a habit adds a note without hiding its plan', (
    tester,
  ) async {
    // A Wednesday. The habit was done before, but not yesterday.
    final now = DateTime(2026, 11, 18, 12);
    for (final size in const [Size(420, 900), Size(1200, 800)]) {
      final repo = await pumpApp(tester, size, clock: () => now);
      final id = repo.createHabit({
        'name': 'Read',
        'twoMinute': 'Read one page',
      });
      repo.updateHabit(id, {
        'createdAt': DateTime(2026, 11, 10).toUtc().toIso8601String(),
      });
      for (final d in [14, 15, 16]) {
        repo.setHabitDone(id, DateTime(2026, 11, d), true);
      }
      await tester.pumpAndSettle();
      expect(repo.missedLastTime(repo.habit(id)!), isTrue);
      expect(find.text('Read one page'), findsOneWidget, reason: '$size');
      expect(find.text('You missed this last time'), findsOneWidget);

      // Once it's done today, the note goes and the plan stays.
      repo.setHabitDone(id, DateTime(2026, 11, 18), true);
      await tester.pumpAndSettle();
      expect(find.text('You missed this last time'), findsNothing);
      expect(find.text('Read one page'), findsOneWidget);
    }
  });

  testWidgets('a day off keeps the streak and the nudge away', (tester) async {
    // A Wednesday, with weeks starting on Monday.
    final now = DateTime(2026, 11, 18, 12);
    final repo = await pumpApp(tester, const Size(420, 900), clock: () => now);
    repo.setPrefs({'weekStart': DateTime.monday});
    final id = repo.createHabit({'name': 'Inbox zero'});
    repo.updateHabit(id, {
      'createdAt': DateTime(2026, 11, 10).toUtc().toIso8601String(),
    });
    for (final d in [12, 13, 14, 15, 16]) {
      repo.setHabitDone(id, DateTime(2026, 11, d), true);
    }
    await tester.pumpAndSettle();
    // Tuesday was missed.
    expect(repo.missedLastTime(repo.habit(id)!), isTrue);
    expect(repo.streak(repo.habit(id)!), 5);

    await tester.longPress(find.text('Tue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take the day off'));
    await tester.pumpAndSettle();
    final tuesday = DateTime(2026, 11, 17);
    expect(repo.isHabitOff(id, tuesday), isTrue);
    expect(repo.missedLastTime(repo.habit(id)!), isFalse);
    expect(repo.streak(repo.habit(id)!), 5);
    expect(find.byType(DashedCircle), findsOneWidget);

    // Ticking it anyway ends the day off and counts.
    await tester.tap(find.text('Tue'));
    await tester.pumpAndSettle();
    expect(repo.isHabitOff(id, tuesday), isFalse);
    expect(repo.streak(repo.habit(id)!), 6);

    // Days ahead can be given the day off too, but done days can't.
    await tester.longPress(find.text('Fri'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take the day off'));
    await tester.pumpAndSettle();
    expect(repo.isHabitOff(id, DateTime(2026, 11, 20)), isTrue);
    await tester.longPress(find.text('Tue'));
    await tester.pumpAndSettle();
    expect(find.text('Take the day off'), findsNothing);

    // Taking a day off never writes done, so it can't undo a check-in
    // from another device; and unticking doesn't bring a day off back.
    final wednesday = DateTime(2026, 11, 19);
    repo.setHabitOff(id, wednesday, true);
    final row = repo.store.row(
      Tables.habitChecks,
      Habit.checkId(id, wednesday),
    );
    expect(row?.containsKey('done'), isFalse);
    repo.store.write(Tables.habitChecks, Habit.checkId(id, wednesday), {
      'done': true,
    });
    repo.setHabitOff(id, wednesday, true);
    expect(repo.isHabitDone(id, wednesday), isTrue);
    repo.setHabitDone(id, wednesday, false);
    expect(repo.isHabitOff(id, wednesday), isFalse);
  });

  testWidgets('rewards spend only the tomatoes earned today', (tester) async {
    final now = DateTime(2026, 11, 27, 15);
    final repo = await pumpApp(
      tester,
      const Size(1400, 1000),
      clock: () => now,
    );
    repo.createHabit({'name': 'Read'});
    await go(tester, 'Focus');
    expect(find.text('🍅 0 to spend today'), findsOneWidget);

    await tester.tap(find.text('Add a reward'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          )
          .first,
      'An episode of a show',
    );
    // Tap a tomato to set the price, or type it.
    await tester.tap(find.bySemanticsLabel('6 tomatoes'));
    await tester.pump();
    expect(find.widgetWithText(TextField, '6'), findsOneWidget);
    // A screen reader's tap picks a price too.
    tester
        .getSemantics(find.bySemanticsLabel('3 tomatoes'))
        .owner!
        .performAction(
          tester.getSemantics(find.bySemanticsLabel('3 tomatoes')).id,
          SemanticsAction.tap,
        );
    await tester.pump();
    expect(find.widgetWithText(TextField, '3'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '3'), '6');
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextField, '6'), '2');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('2 more to go'), findsOneWidget);

    // Yesterday's tomatoes don't count today.
    repo.recordFocus(start: DateTime(2026, 11, 26, 9), minutes: 25);
    repo.recordFocus(start: DateTime(2026, 11, 27, 9), minutes: 25);
    await tester.pumpAndSettle();
    expect(find.text('1 more to go'), findsOneWidget);
    repo.recordFocus(start: DateTime(2026, 11, 27, 10), minutes: 25);
    await tester.pumpAndSettle();
    // Today says so, and takes you to it.
    await go(tester, 'Today');
    expect(find.text("You've earned a reward"), findsOneWidget);
    expect(
      find.text(
        'You can enjoy An episode of a show. You have 2 tomatoes to spend today.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text("You've earned a reward"));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enjoy'));
    await tester.pumpAndSettle();
    expect(find.text('🍅 0 to spend today'), findsOneWidget);
    expect(find.text('Enjoyed today'), findsOneWidget);
    expect(repo.rewardSpends.single.name, 'An episode of a show');
    // Nothing left to afford: Today stays quiet.
    await go(tester, 'Today');
    expect(find.text("You've earned a reward"), findsNothing);
    await go(tester, 'Focus');

    // The rewards card sits under the timer now, so scroll down to it.
    await tester.ensureVisible(find.text('Take back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take back'));
    await tester.pumpAndSettle();
    expect(find.text('🍅 2 to spend today'), findsOneWidget);
  });

  testWidgets("Today puts habits that aren't due underneath", (tester) async {
    // A Saturday, with weeks starting on Monday.
    final now = DateTime(2026, 11, 21, 12);
    final repo = await pumpApp(tester, const Size(420, 900), clock: () => now);
    repo.setPrefs({'weekStart': DateTime.monday});
    final work = repo.createHabit({
      'name': 'Inbox zero',
      'weekdays': [1, 2, 3, 4, 5],
    });
    repo.createHabit({'name': 'Read'});
    repo.updateHabit(work, {
      'createdAt': DateTime(2026, 11, 1).toUtc().toIso8601String(),
    });
    await tester.pumpAndSettle();
    expect(find.text('NOT TODAY'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Read')).dy,
      lessThan(tester.getTopLeft(find.text('Inbox zero')).dy),
    );
    // Its Saturday and Sunday are small dots, not circles.
    expect(
      find.descendant(
        of: find.byKey(ValueKey('today-$work')),
        matching: find.byKey(const ValueKey('not-scheduled')),
      ),
      findsOneWidget,
    );
    // Saturday isn't one of its days, so it can't be ticked, and the tap
    // doesn't open the habit either.
    await tester.tap(find.byKey(ValueKey('today-$work')));
    await tester.pumpAndSettle();
    expect(repo.isHabitDone(work, now), isFalse);
    expect(find.text('Your plan'), findsNothing);
    // A tick from before (say, from an older version) can still be undone.
    repo.setHabitDone(work, now, true);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('today-$work')));
    await tester.pumpAndSettle();
    expect(repo.isHabitDone(work, now), isFalse);
  });

  testWidgets('phone: a habit opens as its own page', (tester) async {
    final repo = await pumpApp(tester, const Size(400, 860));
    final id = repo.createHabit({'name': 'Read', 'twoMinute': 'Read one page'});
    await tester.pumpAndSettle();
    await tester.tap(find.text('Read'));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Your plan'), findsOneWidget);
    // Archive is in the ⋯ menu, and takes you back to the list.
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    expect(repo.habit(id)!.archived, isTrue);
    expect(find.text('Your plan'), findsNothing);
  });

  testWidgets('desktop: a habit slides in over the list, Esc closes it', (
    tester,
  ) async {
    final repo = await pumpApp(tester, const Size(1400, 900));
    repo.createHabit({'name': 'Read'});
    await tester.pumpAndSettle();
    await tester.tap(find.text('Read'));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    expect(find.byTooltip('Close (Esc)'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close (Esc)'), findsNothing);
  });

  testWidgets('finished focus sessions earn tomatoes toward the goal', (
    tester,
  ) async {
    final repo = await pumpApp(tester, const Size(1400, 900));
    await go(tester, 'Focus');
    expect(find.text('0 of 4'), findsOneWidget);
    repo.recordFocus(start: DateTime.now(), minutes: 25);
    await tester.pumpAndSettle();
    expect(find.text('1 of 4'), findsOneWidget);
    expect(find.text('🍅'), findsOneWidget);
  });

  test('emoji habit icons are recognised', () {
    for (final e in ['📚', '✍️', '☀️', '👩‍💻', '🇯🇵', '👍🏽']) {
      expect(isEmojiIcon(e), isTrue, reason: e);
    }
    for (final t in ['book', 'check', 'a', '1', '', 'ab']) {
      expect(isEmojiIcon(t), isFalse, reason: t);
    }
  });

  testWidgets('the icon picker offers every emoji, not just the grid', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                pickHabitIcon(context, selected: 'check', color: 0xFF4CAF50),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    // No box to type into, but a way to reach any emoji.
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('More emoji'));
    await tester.pumpAndSettle();
    expect(find.byType(EmojiPicker), findsOneWidget);
    // The full list loads in the background; once it's there, the picker
    // shows it (on smileys) without throwing.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('😀'), findsOneWidget);
  });

  testWidgets('the end of a page never hides behind the update bar', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('bar_test');
    addTearDown(() => temp.deleteSync(recursive: true));
    late Updater updater;
    await pumpApp(
      tester,
      const Size(1100, 700),
      updater: (store) => updater = Updater(
        store,
        current: const Version(0, 4, 0),
        suffix: '-windows-x64-setup.exe',
        app: temp,
        downloads: temp,
        method: InstallMethod.manual,
        client: MockClient(
          (_) async => http.Response(
            jsonEncode([
              {
                'tag_name': 'v0.5.0',
                'html_url':
                    'https://github.com/Veggies/openhabits/releases/tag/v0.5.0',
                'assets': [
                  {
                    'name': 'OpenHabits-v0.5.0-windows-x64-setup.exe',
                    'digest': 'sha256:${'a' * 64}',
                    'browser_download_url': 'https://github.com/Veggies/openhabits/releases/download/v0.5.0/OpenHabits-v0.5.0-windows-x64-setup.exe',
                  },
                ],
              },
            ]),
            200,
          ),
        ),
      ),
    );
    await tester.runAsync(updater.check);
    await tester.pumpAndSettle();
    await go(tester, 'Settings');
    final checkNow = find.text('Check now');
    await tester.scrollUntilVisible(
      checkNow,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -2000));
    await tester.pumpAndSettle();

    final bar = find.text('Not now');
    expect(bar, findsOneWidget);
    expect(
      tester
          .getRect(find.ancestor(of: checkNow, matching: find.byType(ListTile)))
          .bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(UpdateBar)).top),
    );
  });
}
