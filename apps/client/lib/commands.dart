import 'dart:convert';

import 'package:core/core.dart';

import 'data/repo.dart';
import 'data/summary.dart';

/// The `openhabits` commands, for scripts and AI agents: `summary` to look
/// over everything, and commands that check in, plan habits and manage
/// tasks. Changes go through the same [Repo] methods the app's buttons use,
/// so the rules are the same and they sync like any other edit. Matches
/// Commands.swift.
const commandHelp =
    "OpenHabits, from the command line. Commands read and change this "
    "computer's copy of your data, and changes sync to your server like "
    'anything you tap in the app. If the app is open, it shows them within a '
    'couple of seconds.\n'
    '\n'
    'Look things over:\n'
    '  openhabits summary\n'
    '      Everything as JSON: each habit with its plan, streak, recent days '
    "and how it's going, plus the scorecard, weekly reviews, focus sessions, "
    'rewards and tasks.\n'
    '\n'
    'Habits (name a habit by its name, part of its name, or its id):\n'
    '  openhabits check HABIT [--day DAY]\n'
    "      Check in. For a habit you're breaking, this means you stayed clear.\n"
    '  openhabits uncheck HABIT [--day DAY]\n'
    '  openhabits day-off HABIT [--day DAY] [--undo]\n'
    "      A planned rest that doesn't break the streak.\n"
    '  openhabits add-habit NAME [--break] [--days DAYS] [--time HH:MM] [PLAN]\n'
    '  openhabits edit-habit HABIT [--name NAME] [--days DAYS] '
    '[--time HH:MM|none] [PLAN]\n'
    '  openhabits archive-habit HABIT\n'
    '\n'
    '  PLAN can be any of: --identity "a reader" (who you want to become), '
    '--start-small "Read one page", --after "pour my coffee" (what it '
    'follows), --location "the armchair", --bundle-with TEXT, --reward TEXT, '
    "and for a habit you're breaking: --make-it-invisible, "
    '--make-it-unattractive, --make-it-difficult, --make-it-unsatisfying, '
    '--contract.\n'
    '  DAYS is a list like mon,wed,fri, or every-day, weekdays or weekends.\n'
    '  DAY is today, yesterday, tomorrow or a date like 2026-12-04.\n'
    '\n'
    'Tasks (name a task by its title, part of it, or its id):\n'
    '  openhabits add-task TITLE [--due DAY] [--important] [--urgent]\n'
    '  openhabits edit-task TASK [--title TITLE] [--due DAY|none] '
    '[--important yes|no] [--urgent yes|no]\n'
    '  openhabits done-task TASK\n'
    '  openhabits reopen-task TASK\n'
    '  openhabits delete-task TASK\n'
    '\n'
    'Reflect:\n'
    '  openhabits add-scorecard TEXT [--rating good|bad|neutral]\n'
    '  openhabits review QUESTION ANSWER [--week DAY]\n'
    '      QUESTION is went-well, didnt-go-well, improve or identity. Writes '
    'your answer for the week containing DAY (this week if left out).\n'
    '\n'
    "Every change prints what it did as JSON. If something can't be done, it "
    'says why and nothing changes.\n'
    '\n'
    '  openhabits help\n'
    '      This help.\n';

typedef Outcome = ({int status, String output, String error});

class _Problem implements Exception {
  final String message;
  final bool usage;
  _Problem(this.message, {this.usage = false});
}

const _reviewPrompts = {
  'went-well': 'wentWell',
  'wentWell': 'wentWell',
  'didnt-go-well': 'didntGoWell',
  'didntGoWell': 'didntGoWell',
  'improve': 'improve',
  'identity': 'identity',
};

const _planOptions = {
  '--identity': 'identity',
  '--start-small': 'twoMinute',
  '--after': 'stackAfter',
  '--location': 'location',
  '--bundle-with': 'bundle',
  '--reward': 'reward',
  '--make-it-invisible': 'invisible',
  '--make-it-unattractive': 'unattractive',
  '--make-it-difficult': 'difficult',
  '--make-it-unsatisfying': 'unsatisfying',
  '--contract': 'contract',
};

const _valueOptions = {
  '--day',
  '--due',
  '--week',
  '--days',
  '--time',
  '--name',
  '--title',
  '--rating',
  '--important',
  '--urgent',
  ..._planOptionKeys,
};
const _planOptionKeys = [
  '--identity',
  '--start-small',
  '--after',
  '--location',
  '--bundle-with',
  '--reward',
  '--make-it-invisible',
  '--make-it-unattractive',
  '--make-it-difficult',
  '--make-it-unsatisfying',
  '--contract',
];

/// Options that are a switch on their own for add-task, and take yes or no
/// for edit-task.
const _switches = {'--break', '--undo', '--important', '--urgent'};

/// Runs [args] against [repo].
Outcome runCommandOn(List<String> args, Repo repo) {
  if (args.isEmpty) return _fail(commandHelp, 2);
  final command = args.first;
  try {
    final a = _Args(args.sublist(1));
    final Object? result;
    switch (command) {
      case 'help' || '--help':
        return (status: 0, output: commandHelp, error: '');
      case 'summary':
        result = summary(repo);
      case 'check' || 'uncheck':
        final h = _habit(a.positional('a habit'), repo);
        final day = a.day('--day', repo) ?? repo.today;
        a.done();
        repo.setHabitDone(h.id, day, command == 'check');
        result = _changed(
          command == 'check'
              ? (h.isQuit
                    ? 'Marked ${h.name} as clear on ${dateKey(day)}.'
                    : 'Checked in ${h.name} for ${dateKey(day)}.')
              : "Undid ${h.name}'s check-in for ${dateKey(day)}.",
          {'habit': h.name, 'day': dateKey(day)},
        );
      case 'day-off':
        final h = _habit(a.positional('a habit'), repo);
        final day = a.day('--day', repo) ?? repo.today;
        final undo = a.flag('--undo');
        a.done();
        if (!undo && repo.isHabitDone(h.id, day)) {
          throw _Problem(
            "${h.name} is already checked in on ${dateKey(day)}, so it can't "
            'have that day off.',
          );
        }
        repo.setHabitOff(h.id, day, !undo);
        result = _changed(
          undo
              ? '${h.name} no longer has ${dateKey(day)} off.'
              : '${h.name} has ${dateKey(day)} off.',
          {'habit': h.name, 'day': dateKey(day)},
        );
      case 'add-habit':
        final name = a.positional('a name');
        final fields = <String, Object?>{'name': name};
        if (a.flag('--break')) fields['kind'] = 'quit';
        if (a.days() case final days?) fields['weekdays'] = days;
        if (a.time() case final time?) fields['time'] = time;
        fields.addAll(a.plan(null, repo));
        a.done();
        final id = repo.createHabit(fields);
        result = _changed('Added $name.', {'id': id, 'habit': name});
      case 'edit-habit':
        final h = _habit(a.positional('a habit'), repo);
        final fields = <String, Object?>{};
        if (a.value('--name') case final name?) fields['name'] = name;
        if (a.days() case final days?) fields['weekdays'] = days;
        if (a.time() case final time?) fields['time'] = time;
        fields.addAll(a.plan(h, repo));
        a.done();
        if (fields.isEmpty) {
          throw _Problem(
            'Say what to change, for example --start-small "Read ten pages".',
            usage: true,
          );
        }
        repo.updateHabit(h.id, fields);
        result = _changed('Updated ${h.name}.', {
          'id': h.id,
          'changed': fields.keys.toList()..sort(),
        });
      case 'archive-habit':
        final h = _habit(a.positional('a habit'), repo);
        a.done();
        repo.updateHabit(h.id, {'archived': true});
        result = _changed('Archived ${h.name}.', {'id': h.id});
      case 'add-task':
        final title = a.positional('a title');
        final due = a.day('--due', repo);
        final important = a.flag('--important');
        final urgent = a.flag('--urgent');
        a.done();
        final id = repo.addTask(
          title,
          due: due,
          important: important,
          urgent: urgent,
        );
        result = _changed('Added the task $title.', {'id': id, 'task': title});
      case 'edit-task':
        final t = _task(a.positional('a task'), repo);
        final title = a.value('--title') ?? t.title;
        var due = t.due == null ? null : tryParseDateKey(t.due!);
        if (a.value('--due') case final d?) {
          due = d == 'none' ? null : _parseDay(d, repo);
        }
        final important = a.yesNo('--important') ?? t.important;
        final urgent = a.yesNo('--urgent') ?? t.urgent;
        a.done();
        repo.updateTask(
          t.id,
          title: title,
          due: due,
          important: important,
          urgent: urgent,
        );
        result = _changed('Updated the task $title.', {'id': t.id});
      case 'done-task' || 'reopen-task':
        final t = _task(a.positional('a task'), repo);
        a.done();
        repo.setTaskDone(t.id, command == 'done-task');
        result = _changed(
          command == 'done-task'
              ? 'Ticked off ${t.title}.'
              : 'Reopened ${t.title}.',
          {'id': t.id},
        );
      case 'delete-task':
        final t = _task(a.positional('a task'), repo);
        a.done();
        repo.deleteTask(t.id);
        result = _changed('Deleted the task ${t.title}.', {'id': t.id});
      case 'add-scorecard':
        final text = a.positional('the habit to add');
        final rating = a.value('--rating');
        final r = rating == null ? '=' : _parseRating(rating);
        a.done();
        repo.addScorecardItem(text);
        if (r != '=') {
          repo.updateScorecardItem(repo.scorecard.last.id, {'rating': r});
        }
        result = _changed('Added $text to your scorecard.', {'text': text});
      case 'review':
        final question = a.positional('a question');
        final prompt = _reviewPrompts[question];
        if (prompt == null) {
          throw _Problem(
            "“$question” isn't a review question. Use went-well, "
            'didnt-go-well, improve or identity.',
            usage: true,
          );
        }
        final answer = a.positional('your answer');
        final day = a.day('--week', repo) ?? repo.today;
        a.done();
        repo.saveReview(day, prompt, answer);
        final week = repo.review(day).id;
        result = _changed('Saved your answer for the week of $week.', {
          'weekOf': week,
        });
      default:
        return _fail(
          "“$command” isn't an OpenHabits command.\n\n$commandHelp",
          2,
        );
    }
    return (status: 0, output: encodeOutput(result), error: '');
  } on _Problem catch (p) {
    return _fail(
      p.message +
          (p.usage ? '\nRun openhabits help to see every command.' : ''),
      p.usage ? 2 : 1,
    );
  }
}

Map<String, Object?> _changed(String message, Map<String, Object?> extra) => {
  ...extra,
  'ok': true,
  'message': message,
};

Outcome _fail(String message, int status) => (
  status: status,
  output: '',
  error: message.endsWith('\n') ? message : '$message\n',
);

/// Indented JSON with keys in alphabetical order, as the Mac app prints it.
String encodeOutput(Object? value) =>
    '${const JsonEncoder.withIndent('  ').convert(sortKeys(value))}\n';

/// Keys in alphabetical order at every level, as the Mac app prints them.
Object? sortKeys(Object? v) => switch (v) {
  Map() => {
    for (final k in (v.keys.cast<String>().toList()..sort())) k: sortKeys(v[k]),
  },
  List() => [for (final e in v) sortKeys(e)],
  _ => v,
};

/// An active habit by id, exact name, or a name containing [text].
Habit _habit(String text, Repo repo) =>
    _pick(text, repo.habits, (h) => h.name, (h) => h.id, 'habit');

/// A task by id, exact title, or a title containing [text]. An id or exact
/// title always wins over a partial match, and when finished and open tasks
/// share a title, the open one wins.
TaskItem _task(String text, Repo repo) {
  final all = repo.tasks;
  for (final t in all) {
    if (t.id == text) return t;
  }
  final exact = all
      .where((t) => t.title.toLowerCase() == text.toLowerCase())
      .toList();
  final open = exact.where((t) => !t.done).toList();
  if (open.length == 1) return open.single;
  if (open.isEmpty && exact.length == 1) return exact.single;
  if (exact.isNotEmpty) {
    return _pick(
      text,
      open.isEmpty ? exact : open,
      (t) => t.title,
      (t) => t.id,
      'task',
    );
  }
  return _pick(text, all, (t) => t.title, (t) => t.id, 'task');
}

T _pick<T>(
  String text,
  List<T> items,
  String Function(T) name,
  String Function(T) id,
  String kind,
) {
  for (final i in items) {
    if (id(i) == text) return i;
  }
  final lower = text.toLowerCase();
  final exact = items.where((i) => name(i).toLowerCase() == lower).toList();
  if (exact.length == 1) return exact.single;
  final partial = exact.isEmpty
      ? items.where((i) => name(i).toLowerCase().contains(lower)).toList()
      : exact;
  if (partial.length == 1) return partial.single;
  if (partial.isEmpty) throw _Problem("There's no $kind called “$text”.");
  final names = partial.map((i) => '“${name(i)}” (${id(i)})').join(', ');
  throw _Problem(
    '“$text” matches more than one $kind: $names. Use more of the name, or '
    'the id.',
  );
}

DateTime _parseDay(String text, Repo repo) {
  switch (text.toLowerCase()) {
    case 'today':
      return repo.today;
    case 'yesterday':
      return addDays(repo.today, -1);
    case 'tomorrow':
      return addDays(repo.today, 1);
  }
  final d = tryParseDateKey(text);
  if (d == null || dateKey(d) != text) {
    throw _Problem(
      "“$text” isn't a day. Use today, yesterday, tomorrow or a date like "
      '2026-12-04.',
      usage: true,
    );
  }
  return d;
}

String _parseRating(String text) => switch (text.toLowerCase()) {
  'good' || '+' => '+',
  'bad' || '-' => '-',
  'neutral' || '=' => '=',
  _ => throw _Problem(
    "“$text” isn't a rating. Use good, bad or neutral.",
    usage: true,
  ),
};

/// The arguments after the command: plain words in order, and options.
class _Args {
  final words = <String>[];
  final options = <String, String>{};
  final flags = <String>{};

  _Args(List<String> args) {
    for (var i = 0; i < args.length; i++) {
      final a = args[i];
      if (!a.startsWith('--')) {
        words.add(a);
        continue;
      }
      final next = i + 1 < args.length ? args[i + 1] : null;
      final takesValue = _switches.contains(a)
          ? _valueOptions.contains(a) &&
                ['yes', 'no'].contains(next?.toLowerCase())
          : _valueOptions.contains(a);
      if (takesValue && next != null) {
        options[a] = next;
        i++;
      } else {
        flags.add(a);
      }
    }
  }

  String positional(String what) {
    if (words.isEmpty) throw _Problem('Say $what.', usage: true);
    return words.removeAt(0);
  }

  String? value(String name) => options.remove(name);

  bool flag(String name) => flags.remove(name);

  bool? yesNo(String name) {
    if (flags.remove(name)) return true;
    final v = options.remove(name);
    if (v == null) return null;
    return switch (v.toLowerCase()) {
      'yes' || 'true' => true,
      'no' || 'false' => false,
      _ => throw _Problem('$name takes yes or no.', usage: true),
    };
  }

  DateTime? day(String name, Repo repo) {
    final v = value(name);
    return v == null ? null : _parseDay(v, repo);
  }

  List<int>? days() {
    final text = value('--days');
    if (text == null) return null;
    const names = {
      'mon': 1,
      'tue': 2,
      'wed': 3,
      'thu': 4,
      'fri': 5,
      'sat': 6,
      'sun': 7,
    };
    final List<int> set = switch (text.toLowerCase()) {
      'every-day' || 'everyday' || 'daily' => [1, 2, 3, 4, 5, 6, 7],
      'weekdays' => [1, 2, 3, 4, 5],
      'weekends' => [6, 7],
      _ => [
        for (final part in text.toLowerCase().split(','))
          names[part.trim().length < 3
                  ? part.trim()
                  : part.trim().substring(0, 3)] ??
              (throw _Problem(
                "“$part” isn't a day of the week. Use a list like mon,wed,fri.",
                usage: true,
              )),
      ],
    };
    return set.toSet().toList()..sort();
  }

  String? time() {
    final text = value('--time');
    if (text == null) return null;
    if (text == 'none') return '';
    final parts = text.split(':').map(int.tryParse).toList();
    if (parts.length != 2 ||
        parts.contains(null) ||
        parts[0]! < 0 ||
        parts[0]! > 23 ||
        parts[1]! < 0 ||
        parts[1]! > 59) {
      throw _Problem(
        "“$text” isn't a time. Use 24-hour time like 07:30 or 21:00, or none.",
        usage: true,
      );
    }
    return '${parts[0].toString().padLeft(2, '0')}:'
        '${parts[1].toString().padLeft(2, '0')}';
  }

  /// The plan fields given, ready to save. A new small version on an
  /// existing habit is saved as a resize, so its history is kept.
  Map<String, Object?> plan(Habit? existing, Repo repo) {
    final fields = <String, Object?>{};
    for (final MapEntry(key: option, value: field) in _planOptions.entries) {
      final text = value(option);
      if (text == null) continue;
      if (field == 'twoMinute' && existing != null) {
        fields.addAll(repo.resizeFields(existing, text));
      } else {
        fields[field] = HabitPlan.tidy(field, text);
      }
    }
    return fields;
  }

  /// Fails if anything was given that the command doesn't use.
  void done() {
    final extra = [
      for (final w in words) '“$w”',
      ...(options.keys.toList()..sort()),
      ...(flags.toList()..sort()),
    ];
    if (extra.isNotEmpty) {
      throw _Problem(
        "This command doesn't use ${extra.join(', ')}.",
        usage: true,
      );
    }
  }
}
