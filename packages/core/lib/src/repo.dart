import 'change.dart';
import 'dates.dart';
import 'field_store.dart';
import 'models.dart';

/// What a size check-in offers: [grow] asks whether a habit that's sticking
/// feels too easy (and could be a little bigger); [shrink] offers to make a
/// habit that's often missed a little smaller for a while.
enum SizeSuggestion { grow, shrink }

/// Typed reads and writes over a [FieldStore]: the same rules for the
/// apps, the `openhabits` commands and the server's MCP tools.
class Repo {
  final FieldStore store;
  final DateTime Function() clock;

  Repo(this.store, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now;

  // ---- Habits ----

  List<Habit> get habits =>
      [
        for (final MapEntry(:key, :value) in store.table(Tables.habits).entries)
          Habit.fromFields(key, value),
      ].where((h) => !h.deleted && !h.archived).toList()..sort(
        (a, b) => a.order.compareTo(b.order),
      );

  /// Creates a habit from [fields] (name, color, icon, kind, weekdays and any
  /// Atomic Habits plan fields).
  String createHabit(Fields fields) {
    final id = store.newId();
    final now = clock();
    store.write(Tables.habits, id, {
      ...fields,
      'order': now.millisecondsSinceEpoch.toDouble(),
      'createdAt': now.toUtc().toIso8601String(),
    });
    return id;
  }

  Habit? habit(String id) => switch (store.row(Tables.habits, id)) {
    final f? => Habit.fromFields(id, f),
    null => null,
  };

  // ---- Preferences ----

  Prefs get prefs => Prefs.fromFields(store.row(Tables.prefs, Prefs.rowId));

  void setPrefs(Fields fields) =>
      store.write(Tables.prefs, Prefs.rowId, fields);

  /// How many pomodoros to aim for each day.
  int get focusGoal => prefs.focusGoal;

  /// Focus sessions finished today: each one earns a tomato.
  int get pomodorosToday {
    final today = dateOnly(clock());
    return focusSessions.where((s) => dateOnly(s.start) == today).length;
  }

  /// First day of the week for calendars and habit grids.
  int get weekStart => prefs.weekStart;

  // ---- Atomic Habits: scorecard and weekly review ----

  List<ScorecardItem> get scorecard =>
      [
          for (final MapEntry(:key, :value)
              in store.table(Tables.scorecard).entries)
            ScorecardItem.fromFields(key, value),
        ].where((s) => !s.deleted).toList()
        ..sort((a, b) => a.order.compareTo(b.order));

  void addScorecardItem(String text) =>
      store.write(Tables.scorecard, store.newId(), {
        'text': text,
        'rating': '=',
        'order': clock().millisecondsSinceEpoch.toDouble(),
      });

  void updateScorecardItem(String id, Fields fields) =>
      store.write(Tables.scorecard, id, fields);

  void deleteScorecardItem(String id) =>
      store.write(Tables.scorecard, id, {deletedField: true});

  /// The review for the week containing [day].
  WeeklyReview review(DateTime day) {
    final id = dateKey(startOfWeek(day, weekStart));
    return WeeklyReview.fromFields(
      id,
      store.row(Tables.reviews, id) ?? const {},
    );
  }

  void saveReview(DateTime day, String prompt, String answer) => store.write(
    Tables.reviews,
    dateKey(startOfWeek(day, weekStart)),
    {prompt: answer},
  );

  /// Last week's review, if it hasn't been written yet: prompts the review
  /// banner from the start of the new week.
  bool get lastWeekReviewDue {
    if (habits.isEmpty) return false;
    final thisWeek = startOfWeek(clock(), weekStart);
    final hadHabitsLastWeek = habits.any(
      (h) => dateOnly(toPersonLocal(h.createdAt)).isBefore(thisWeek),
    );
    return hadHabitsLastWeek && review(addDays(thisWeek, -7)).answers.isEmpty;
  }

  void updateHabit(String id, Fields fields) =>
      store.write(Tables.habits, id, fields);

  void deleteHabit(String id) =>
      store.write(Tables.habits, id, {deletedField: true});

  bool isHabitDone(String habitId, DateTime day) =>
      store.row(Tables.habitChecks, Habit.checkId(habitId, day))?['done'] ==
      true;

  /// The habit has [day] off, so the day isn't missed. A day that was done
  /// anyway counts as done.
  bool isHabitOff(String habitId, DateTime day) {
    final row = store.row(Tables.habitChecks, Habit.checkId(habitId, day));
    return row?[Habit.offField] == true && row?['done'] != true;
  }

  /// Today's habits: how many are due (not counting days off) and how many
  /// of those are done. A habit done on a day it isn't due still counts, as
  /// one you did anyway. (Matches Repo.todayProgress in the Apple app.)
  ({int done, int total}) todayProgress() {
    final day = today;
    var done = 0, total = 0;
    for (final h in habits) {
      final ticked = isHabitDone(h.id, day);
      if (!ticked && (!h.isScheduled(day) || isHabitOff(h.id, day))) continue;
      total++;
      if (ticked) done++;
    }
    return (done: done, total: total);
  }

  /// Checks a habit in for [day]. For a habit being broken, a check-in
  /// means "I stayed clear today". Checking in or out ends a day off, so
  /// unticking a day doesn't bring one back.
  void setHabitDone(String habitId, DateTime day, bool done) {
    final row = store.row(Tables.habitChecks, Habit.checkId(habitId, day));
    store.write(Tables.habitChecks, Habit.checkId(habitId, day), {
      'habitId': habitId,
      'date': dateKey(day),
      'done': done,
      if (row?[Habit.offField] == true) Habit.offField: false,
    });
  }

  /// Gives a habit [day] off, or takes it back. It doesn't count as missed,
  /// and the streak carries on past it. A day that's done stays done, and
  /// this never writes `done`, so it can't undo a check-in made on another
  /// device before the two synced.
  void setHabitOff(String habitId, DateTime day, bool off) {
    if (isHabitDone(habitId, day)) return;
    store.write(Tables.habitChecks, Habit.checkId(habitId, day), {
      'habitId': habitId,
      'date': dateKey(day),
      Habit.offField: off,
    });
  }

  /// For build habits: scheduled days done in a row. A single miss is
  /// forgiven ("never miss twice").
  int streak(Habit habit) => habit.streak(
    (d) => isHabitDone(habit.id, d),
    clock(),
    forgiving: true,
    isOff: (d) => isHabitOff(habit.id, d),
  );

  /// The Goldilocks rule: keep each habit at a size that's a little
  /// challenging but still easy to keep doing. Consistency can't tell how
  /// hard a habit feels, so: done on most scheduled days (80%) over two
  /// weeks means it's sticking, and the person is *asked* whether it's
  /// starting to feel too easy ([SizeSuggestion.grow]); done on under half
  /// suggests making it smaller. Otherwise, or if the person said the size
  /// feels right, nothing is suggested.
  SizeSuggestion? sizeSuggestion(Habit habit) {
    final plan = habit.plan;
    if (habit.isQuit || plan.twoMinute.isEmpty) return null;
    if (plan.sizeSettled) return null;
    final today = dateOnly(clock());
    // A date that can't be read counts from the start, as in the Apple app.
    final since =
        tryParseDateKey(plan.steppedUpAt) ??
        dateOnly(toPersonLocal(habit.createdAt));
    if (daysBetween(since, today) < 14) return null;
    final (:done, :scheduled) = record(habit, today, 14);
    if (scheduled == 0) return null;
    if (done >= growDaysNeeded(scheduled)) return SizeSuggestion.grow;
    if (done * 2 < scheduled) return SizeSuggestion.shrink;
    return null;
  }

  /// How many of [scheduled] days need doing before growing is suggested:
  /// 80%, rounded up (12 of 14, 8 of 10, 5 of 6). Whole-number maths, so
  /// 80% of 10 is exactly 8.
  static int growDaysNeeded(int scheduled) => (scheduled * 4 + 4) ~/ 5;

  /// Makes [next] the habit's current version, remembering the old one.
  void resize(Habit habit, String next) =>
      updateHabit(habit.id, resizeFields(habit, next));

  /// The fields that change [habit]'s version to [next] (and start a new
  /// two-week check-in period). Nothing changes if [next] is the same.
  Fields resizeFields(Habit habit, String next) {
    final plan = habit.plan;
    next = next.trim();
    if (next.isEmpty || next == plan.twoMinute) return const {};
    final today = dateKey(clock());
    return {
      'twoMinute': next,
      'steppedUpAt': today,
      'sizeHistory': [
        // The first change also records where it started.
        if (plan.sizeHistory.isEmpty && plan.twoMinute.isNotEmpty)
          {
            'text': plan.twoMinute,
            'since': dateKey(toPersonLocal(habit.createdAt)),
          },
        for (final v in plan.sizeHistory) {'text': v.text, 'since': v.since},
        {'text': next, 'since': today},
      ],
    };
  }

  /// "Keep it as it is": check in again in two weeks.
  void keepSize(Habit habit) =>
      updateHabit(habit.id, {'steppedUpAt': dateKey(clock())});

  /// "This feels right, stop asking" (or, with [settled] false, start
  /// checking in again from today).
  void settleSize(Habit habit, {bool settled = true}) => updateHabit(habit.id, {
    'sizeSettled': settled,
    'steppedUpAt': dateKey(clock()),
  });

  /// For the Progress grid: the days [habit] was done, out of the days it
  /// was due, in the week starting [weekStart]. Only counts days from when
  /// the habit was created up to today, so this week means "so far".
  ({int done, int scheduled}) weekRecord(Habit habit, DateTime weekStart) {
    final today = dateOnly(clock());
    final weekEnd = addDays(dateOnly(weekStart), 6);
    final end = weekEnd.isAfter(today) ? today : weekEnd;
    if (end.isBefore(weekStart)) return (done: 0, scheduled: 0);
    return record(habit, end, daysBetween(weekStart, end) + 1);
  }

  /// Total check-ins: each one is a vote for the habit's identity.
  int votes(String habitId) => store
      .table(Tables.habitChecks)
      .values
      .where((c) => c['habitId'] == habitId && c['done'] == true)
      .length;

  bool missedLastTime(Habit habit) => habit.missedLastTime(
    (d) => isHabitDone(habit.id, d),
    clock(),
    isOff: (d) => isHabitOff(habit.id, d),
  );

  /// For quit habits, a check-in means a day you stayed clear.
  int daysClean(Habit habit) => habit.streak(
    (d) => isHabitDone(habit.id, d),
    clock(),
    isOff: (d) => isHabitOff(habit.id, d),
  );

  /// Fraction of scheduled days done in the [days] before and including
  /// [end], counting only days since the habit started.
  double completionRate(Habit habit, DateTime end, int days) {
    final (:done, :scheduled) = record(habit, end, days);
    return scheduled == 0 ? 0 : done / scheduled;
  }

  /// Scheduled days done, out of scheduled days, in the [days] before and
  /// including [end] (only counting days since the habit started). Days off
  /// don't count either way.
  ({int done, int scheduled}) record(Habit habit, DateTime end, int days) =>
      habit.record(
        (d) => isHabitDone(habit.id, d),
        end,
        days,
        isOff: (d) => isHabitOff(habit.id, d),
      );

  // ---- Focus ----

  List<FocusSession> get focusSessions =>
      [
          for (final MapEntry(:key, :value)
              in store.table(Tables.focusSessions).entries)
            FocusSession.fromFields(key, value),
        ].where((s) => !s.deleted).toList()
        ..sort((a, b) => b.start.compareTo(a.start));

  void recordFocus({
    required DateTime start,
    required int minutes,
    String? habitId,
  }) => store.write(Tables.focusSessions, store.newId(), {
    'start': start.toUtc().toIso8601String(),
    'minutes': minutes,
    'habitId': habitId,
  });

  // ---- Rewards ----

  List<Reward> get rewards =>
      [
        for (final MapEntry(:key, :value)
            in store.table(Tables.rewards).entries)
          Reward.fromFields(key, value),
      ].where((r) => !r.deleted).toList()..sort(
        (a, b) => a.order != b.order
            ? a.order.compareTo(b.order)
            : a.name.compareTo(b.name),
      );

  String addReward(String name, int cost) {
    final id = store.newId();
    final last = rewards.fold<double>(0, (m, r) => r.order > m ? r.order : m);
    store.write(Tables.rewards, id, {
      'name': name.trim(),
      'cost': cost.clamp(1, Reward.maxCost),
      'order': last + 1,
    });
    return id;
  }

  void updateReward(String id, String name, int cost) => store.write(
    Tables.rewards,
    id,
    {'name': name.trim(), 'cost': cost.clamp(1, Reward.maxCost)},
  );

  void deleteReward(String id) =>
      store.write(Tables.rewards, id, {deletedField: true});

  /// Everything tomatoes were spent on, newest first.
  List<RewardSpend> get rewardSpends => [
    for (final MapEntry(:key, :value)
        in store.table(Tables.rewardSpends).entries)
      RewardSpend.fromFields(key, value),
  ].where((s) => !s.deleted).toList()..sort((a, b) => b.at.compareTo(a.at));

  /// Tomatoes left to spend today. Unspent ones reset at midnight.
  int get tomatoesLeftToday =>
      tomatoesToSpend(pomodorosToday, rewardSpends, dateKey(clock()));

  /// Rewards today's tomatoes can pay for now, cheapest first.
  List<Reward> get rewardsReady {
    final left = tomatoesLeftToday;
    return [
      for (final r in rewards)
        if (r.cost <= left) r,
    ]..sort((a, b) => a.cost.compareTo(b.cost));
  }

  /// Spends today's tomatoes on [reward]. Does nothing if there aren't
  /// enough.
  void spendOn(Reward reward) {
    if (tomatoesLeftToday < reward.cost) return;
    store.write(Tables.rewardSpends, store.newId(), {
      'rewardId': reward.id,
      'name': reward.name,
      'cost': reward.cost,
      'day': dateKey(clock()),
      'at': clock().toUtc().toIso8601String(),
    });
  }

  /// Takes a spend back, so its tomatoes can be spent again (if it was
  /// today).
  void takeBack(RewardSpend spend) =>
      store.write(Tables.rewardSpends, spend.id, {deletedField: true});

  // ---- Tasks ----

  /// Every task that hasn't been deleted, in list order: important ones
  /// first, then urgent ones, then by due date (no date last), then oldest
  /// first. Done tasks come last, newest first.
  List<TaskItem> get tasks => [
    for (final MapEntry(:key, :value) in store.table(Tables.tasks).entries)
      TaskItem.fromFields(key, value),
  ].where((t) => !t.deleted).toList()..sort(_taskOrder);

  static int _taskOrder(TaskItem a, TaskItem b) {
    if (a.done != b.done) return a.done ? 1 : -1;
    if (a.done) return (b.doneAt ?? b.created).compareTo(a.doneAt ?? a.created);
    if (a.important != b.important) return a.important ? -1 : 1;
    if (a.urgent != b.urgent) return a.urgent ? -1 : 1;
    if (a.due != b.due) return (a.due ?? '9999').compareTo(b.due ?? '9999');
    final c = a.created.compareTo(b.created);
    return c != 0 ? c : a.id.compareTo(b.id);
  }

  DateTime get today => dateOnly(clock());

  List<TaskItem> tasksIn(TaskGroup group) {
    final day = today;
    return tasks.where((t) => taskGroup(t, day) == group).toList();
  }

  /// Unfinished tasks in one box of the matrix.
  List<TaskItem> tasksInBox(TaskQuadrant box) =>
      tasks.where((t) => !t.done && taskQuadrant(t) == box).toList();

  /// Tasks in one box of the matrix that were ticked off today, newest
  /// first. They stay in the box, crossed out, until the day is over; older
  /// ones are in [finishedByDay].
  List<TaskItem> finishedTodayInBox(TaskQuadrant box) {
    final day = today;
    return tasks
        .where(
          (t) =>
              t.done &&
              taskQuadrant(t) == box &&
              t.doneAt != null &&
              dateOnly(t.doneAt!) == day,
        )
        .toList();
  }

  /// Every finished task, grouped by the day it was ticked off, newest day
  /// first, for the Finished tasks panel.
  List<({DateTime day, List<TaskItem> tasks})> get finishedByDay {
    final groups = <({DateTime day, List<TaskItem> tasks})>[];
    for (final t in tasksIn(TaskGroup.done)) {
      final day = dateOnly(t.doneAt ?? t.created);
      if (groups.isNotEmpty && groups.last.day == day) {
        groups.last.tasks.add(t);
      } else {
        groups.add((day: day, tasks: [t]));
      }
    }
    return groups;
  }

  /// Unfinished tasks due today or overdue, plus the ones ticked off today,
  /// for the Habits tab's Today list.
  List<TaskItem> get tasksForToday {
    final day = today;
    return tasks.where((t) {
      if (t.done) return t.doneAt != null && dateOnly(t.doneAt!) == day;
      return taskGroup(t, day) == TaskGroup.today;
    }).toList();
  }

  String addTask(
    String title, {
    DateTime? due,
    bool important = false,
    bool urgent = false,
  }) {
    final id = store.newId();
    store.write(Tables.tasks, id, {
      'title': title.trim(),
      'due': due == null ? null : dateKey(due),
      'important': important,
      'urgent': urgent,
      'done': false,
      'created': clock().toUtc().toIso8601String(),
    });
    return id;
  }

  void updateTask(
    String id, {
    required String title,
    required DateTime? due,
    required bool important,
    required bool urgent,
  }) => store.write(Tables.tasks, id, {
    'title': title.trim(),
    'due': due == null ? null : dateKey(due),
    'important': important,
    'urgent': urgent,
  });

  void setTaskDone(String id, bool done) => store.write(Tables.tasks, id, {
    'done': done,
    'doneAt': done ? clock().toUtc().toIso8601String() : null,
  });

  void deleteTask(String id) =>
      store.write(Tables.tasks, id, {deletedField: true});
}
