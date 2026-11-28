import 'package:core/core.dart';

import '../ui/growth_chart.dart' show habitStrength;
import 'repo.dart';

/// Everything worth looking over, as plain JSON: for `openhabits summary`,
/// so a script or an AI agent can review how your habits are going without
/// reading the app's database. It only reads. Matches Summary.swift, and
/// fixtures/summary.json holds both to the same output.
///
/// Names are spelled out for someone who hasn't seen the app: a habit's
/// "twoMinute" field is `startSmall` here, "stackAfter" is `afterI`.
Map<String, Object?> summary(Repo repo) {
  final now = repo.clock();
  final today = repo.today;
  final out = <String, Object?>{
    'about':
        'Your OpenHabits data on this device, as of generatedAt. Habits are '
        "ones you're building or breaking; tasks are one-off to-dos. Each day "
        "shows as done (for a habit you're breaking, stayed clear), missed, "
        "day off (a planned rest that doesn't break a streak), not scheduled, "
        'or today (not checked in yet).',
    'generatedAt': _timestamp(now),
    'today': dateKey(today),
    'weekStartsOn': repo.weekStart == DateTime.monday ? 'Monday' : 'Sunday',
    'habits': [for (final h in repo.habits) _habit(repo, h, today)],
  };

  final archived =
      [
          for (final MapEntry(:key, :value)
              in repo.store.table(Tables.habits).entries)
            Habit.fromFields(key, value),
        ].where((h) => h.archived && !h.deleted).toList()
        ..sort((a, b) => a.order.compareTo(b.order));
  out['archivedHabits'] = [
    for (final h in archived) {'id': h.id, 'name': h.name},
  ];

  out['scorecard'] = [
    for (final s in repo.scorecard)
      {'text': s.text, 'rating': _ratingNames[s.rating] ?? 'neutral'},
  ];

  // The last eight weeks, newest first, with whatever was written.
  final thisWeek = startOfWeek(today, repo.weekStart);
  out['weeklyReviews'] = [
    for (var i = 0; i < 8; i++)
      if (repo.review(addDays(thisWeek, -7 * i)) case final review
          when review.answers.values.any((a) => a.trim().isNotEmpty))
        {
          'weekOf': review.id,
          'answers': {
            for (final MapEntry(:key, :value) in review.answers.entries)
              if (value.trim().isNotEmpty)
                WeeklyReview.prompts[key] ?? key: value,
          },
        },
  ];
  out['lastWeekReviewDue'] = repo.lastWeekReviewDue;

  final weekAgo = addDays(today, -6);
  final lastWeek = [
    for (final s in repo.focusSessions)
      if (!s.start.isBefore(weekAgo)) s,
  ];
  out['focus'] = {
    'dailyGoal': repo.focusGoal,
    'sessionsToday': repo.pomodorosToday,
    'last7Days': {
      'sessions': lastWeek.length,
      'minutes': lastWeek.fold(0, (sum, s) => sum + s.minutes),
    },
  };
  out['rewards'] = {
    'tomatoesToSpendToday': repo.tomatoesLeftToday,
    'list': [
      for (final r in repo.rewards) {'name': r.name, 'cost': r.cost},
    ],
  };

  // Open tasks, and ones finished in the last two weeks.
  final recent = addDays(today, -13);
  out['tasks'] = [
    for (final t in repo.tasks)
      if (!t.done || (t.doneAt != null && !t.doneAt!.isBefore(recent)))
        {
          'id': t.id,
          'title': t.title,
          'due': t.due,
          'important': t.important,
          'urgent': t.urgent,
          'box': taskQuadrant(t).label,
          'list': taskGroup(t, today).label,
          'done': t.done,
          'doneAt': t.doneAt == null ? null : _timestamp(t.doneAt!),
        },
  ];
  return out;
}

const _ratingNames = {'+': 'good', '-': 'bad', '=': 'neutral'};
const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// To the millisecond, as the Mac app writes it, even if the stored time
/// has microseconds.
String _timestamp(DateTime d) {
  final u = d.toUtc();
  return DateTime.utc(
    u.year,
    u.month,
    u.day,
    u.hour,
    u.minute,
    u.second,
    u.millisecond,
  ).toIso8601String();
}

Map<String, Object?> _habit(Repo repo, Habit h, DateTime today) {
  final p = h.plan;
  final plan = <String, Object?>{
    for (final (name, value) in [
      ('identity', p.identity),
      ('startSmall', p.twoMinute),
      ('afterI', p.stackAfter),
      ('location', p.location),
      ('bundleWith', p.bundle),
      ('reward', p.reward),
      ('makeItInvisible', p.invisible),
      ('makeItUnattractive', p.unattractive),
      ('makeItDifficult', p.difficult),
      ('makeItUnsatisfying', p.unsatisfying),
      ('contract', p.contract),
    ])
      if (value.isNotEmpty) name: value,
    if (p.sizeHistory.isNotEmpty)
      'sizeHistory': [
        for (final v in p.sizeHistory) {'version': v.text, 'since': v.since},
      ],
  };
  final startDay = dateOnly(h.createdAt.toLocal());
  final strength = habitStrength(repo, h);
  final week = repo.record(h, today, 7);
  final month = repo.record(h, today, 30);
  final out = <String, Object?>{
    'id': h.id,
    'name': h.name,
    'kind': h.isQuit ? 'breaking' : 'building',
    'days': h.isQuit
        ? 'every day'
        : [for (final d in h.weekdays.toList()..sort()) _dayNames[d - 1]],
    'time': p.time.isEmpty ? null : p.time,
    'plan': plan,
    'startedOn': dateKey(startDay),
    'today': _dayStatus(repo, h, today, today),
    'strength': {
      'label': strength.level.label,
      'done': strength.done,
      'scheduled': strength.scheduled,
      'about': 'The last four weeks.',
    },
    'last7Days': {'done': week.done, 'scheduled': week.scheduled},
    'last30Days': {'done': month.done, 'scheduled': month.scheduled},
    'totalCheckIns': repo.votes(h.id),
    // The last two weeks, oldest first.
    'recentDays': [
      for (var i = 13; i >= 0; i--)
        if (addDays(today, -i) case final day when !day.isBefore(startDay))
          {'day': dateKey(day), 'status': _dayStatus(repo, h, day, today)},
    ],
  };
  if (h.isQuit) {
    out['daysClear'] = repo.daysClean(h);
  } else {
    out['streak'] = repo.streak(h);
    out['missedLastTime'] = repo.missedLastTime(h);
  }
  switch (repo.sizeSuggestion(h)) {
    case SizeSuggestion.grow:
      out['sizeCheckIn'] =
          "It's been sticking. It may be ready to grow a little.";
    case SizeSuggestion.shrink:
      out['sizeCheckIn'] =
          "It's been missed often. A smaller version may help for a while.";
    case null:
  }
  return out;
}

/// "done" ("stayed clear" for a habit being broken), "missed", "day off",
/// "not scheduled", or "today" for today before it's checked in.
String _dayStatus(Repo repo, Habit h, DateTime day, DateTime today) {
  if (repo.isHabitOff(h.id, day)) return 'day off';
  if (repo.isHabitDone(h.id, day)) return h.isQuit ? 'stayed clear' : 'done';
  if (!h.isScheduled(day)) return 'not scheduled';
  return day == today ? 'today' : 'missed';
}
