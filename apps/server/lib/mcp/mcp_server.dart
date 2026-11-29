import 'dart:convert';

import 'package:core/core.dart';
import 'package:core/repo.dart';

/// The Model Context Protocol versions this server speaks, newest first.
const mcpProtocolVersions = [
  '2025-11-25',
  '2025-06-18',
  '2025-03-26',
  '2024-11-05',
];

/// The version of the tools below, told to AI tools as the server's
/// version. Goes up when a tool changes in a way a client would notice.
const mcpToolsVersion = '1';

/// One MCP tool: what an AI tool sees in `tools/list`, and what runs when
/// it calls it. Write tools only exist for keys that can write.
class McpTool {
  final String name;
  final String description;
  final Map<String, Object?> inputSchema;
  final bool writes;
  final Object? Function(Repo repo, Map<String, Object?> args) run;

  const McpTool(
    this.name,
    this.description,
    this.inputSchema, {
    required this.run,
    this.writes = false,
  });

  Map<String, Object?> toJson() => {
    'name': name,
    'description': description,
    'inputSchema': inputSchema,
    'annotations': {
      'readOnlyHint': !writes,
      'destructiveHint': false,
      'idempotentHint': !writes || name == 'check_in',
    },
  };
}

/// A problem with what a tool was asked to do, told to the AI tool so it
/// can fix the request. Nothing changes.
class ToolProblem implements Exception {
  final String message;
  const ToolProblem(this.message);
}

/// Answers one JSON-RPC message for a person's [repo]. Returns null for a
/// notification, which gets no answer.
Map<String, Object?>? handleMcpMessage(
  Object? message, {
  required Repo Function() repo,
  required bool canWrite,
}) {
  if (message is! Map<String, Object?> || message['jsonrpc'] != '2.0') {
    return _error(null, -32600, 'Expected a JSON-RPC 2.0 request.');
  }
  final id = message['id'];
  final method = message['method'];
  if (!message.containsKey('id')) return null; // a notification
  if (method is! String) return _error(id, -32600, 'Missing method.');
  final params = message['params'] is Map<String, Object?>
      ? message['params'] as Map<String, Object?>
      : const <String, Object?>{};
  final tools = [
    for (final t in mcpTools)
      if (canWrite || !t.writes) t,
  ];
  switch (method) {
    case 'initialize':
      final asked = params['protocolVersion'];
      return _result(id, {
        'protocolVersion': mcpProtocolVersions.contains(asked)
            ? asked
            : mcpProtocolVersions.first,
        'capabilities': {
          'tools': {'listChanged': false},
        },
        'serverInfo': {
          'name': 'openhabits',
          'title': 'OpenHabits',
          'version': mcpToolsVersion,
        },
        'instructions': canWrite ? _instructions + _writeNote : _instructions,
      });
    case 'ping':
      return _result(id, {});
    case 'tools/list':
      return _result(id, {
        'tools': [for (final t in tools) t.toJson()],
      });
    case 'tools/call':
      final name = params['name'];
      final tool = tools.where((t) => t.name == name).firstOrNull;
      if (tool == null) return _error(id, -32602, 'Unknown tool: $name');
      final args = params['arguments'] is Map<String, Object?>
          ? params['arguments'] as Map<String, Object?>
          : const <String, Object?>{};
      try {
        _checkArguments(tool.inputSchema, args);
        final out = tool.run(repo(), args);
        return _result(id, {
          'content': [
            {
              'type': 'text',
              'text': const JsonEncoder.withIndent('  ').convert(out),
            },
          ],
          if (out is Map) 'structuredContent': out,
          'isError': false,
        });
      } on ToolProblem catch (e) {
        return _result(id, {
          'content': [
            {'type': 'text', 'text': e.message},
          ],
          'isError': true,
        });
      }
    default:
      return _error(id, -32601, 'Unknown method: $method');
  }
}

/// Holds [args] to the tool's schema before anything runs: no unknown or
/// missing arguments, and each of the right type (and one of its choices,
/// if it has them). Covers the shapes the tools here use.
void _checkArguments(Map<String, Object?> schema, Map<String, Object?> args) {
  final properties = schema['properties'] as Map<String, Object?>;
  for (final name in args.keys) {
    if (!properties.containsKey(name)) {
      throw ToolProblem(
        '"$name" isn\'t an argument here. It takes: '
        '${properties.keys.join(', ')}.',
      );
    }
  }
  for (final name in (schema['required'] as List? ?? const [])) {
    if (!args.containsKey(name)) throw ToolProblem('"$name" is needed.');
  }
  for (final MapEntry(key: name, :value) in args.entries) {
    final rule = properties[name] as Map<String, Object?>;
    final types = switch (rule['type']) {
      final List t => t.cast<String>(),
      final String t => [t],
      _ => const <String>[],
    };
    final fits = types.any(
      (t) => switch (t) {
        'string' => value is String,
        'boolean' => value is bool,
        'null' => value == null,
        _ => true,
      },
    );
    if (!fits) {
      throw ToolProblem('"$name" needs to be ${types.join(' or ')}.');
    }
    if (rule['enum'] case final List choices when !choices.contains(value)) {
      throw ToolProblem('"$name" needs to be one of: ${choices.join(', ')}.');
    }
  }
}

Map<String, Object?> _result(Object? id, Object result) => {
  'jsonrpc': '2.0',
  'id': id,
  'result': result,
};

Map<String, Object?> _error(Object? id, int code, String message) => {
  'jsonrpc': '2.0',
  'id': id,
  'error': {'code': code, 'message': message},
};

const _instructions =
    'OpenHabits is a habit tracker built around the book Atomic Habits. '
    "People track habits they're building (like reading) and ones they're "
    'breaking (like snacking at night; a check-in means they stayed clear), '
    'plus one-off tasks sorted by important and urgent, and a short weekly '
    'review. Start with get_summary: it has every habit with its plan, '
    'streak and recent days, plus tasks and recent reviews. Dates are '
    'YYYY-MM-DD in the person\'s time zone; "today" in get_summary says '
    'what today is. Habits and tasks can be named by id or by name.';

const _writeNote =
    ' This key can also check habits in, add and change tasks, and fill in '
    "this week's review. Nothing can be deleted, and habits themselves, "
    'their plans and settings can only be changed in the app.';

/// Every tool, read ones first. A read-only key only sees `writes: false`.
final mcpTools = <McpTool>[
  McpTool(
    'get_summary',
    'Everything worth looking over, in one go: each habit with its plan '
        '(identity, start-small version, what it follows), streak, strength '
        'and the last two weeks, plus the scorecard, recent weekly reviews, '
        'focus sessions, rewards, and open and recent tasks. The same summary '
        'the OpenHabits apps print.',
    _object({}),
    run: (repo, _) => summary(repo),
  ),
  McpTool(
    'list_habits',
    'Every current habit, briefly: id, name, whether it is being built or '
        'broken, its days and time.',
    _object({}),
    run: (repo, _) => {
      'habits': [
        for (final h in repo.habits)
          {
            'id': h.id,
            'name': h.name,
            'kind': h.isQuit ? 'breaking' : 'building',
            'days': h.isQuit
                ? 'every day'
                : [
                    for (final d in h.weekdays.toList()..sort())
                      _dayNames[d - 1],
                  ],
            'time': h.plan.time.isEmpty ? null : h.plan.time,
          },
      ],
    },
  ),
  McpTool(
    'get_habit_history',
    "One habit's days between two dates: done (or stayed clear, for a habit "
        "being broken), missed, day off, not scheduled, or today if it isn't "
        'checked in yet. At most a year at a time.',
    _object(
      {
        'habit': _string('The habit id or name.'),
        'from': _string('First day, YYYY-MM-DD. Defaults to 30 days ago.'),
        'to': _string('Last day, YYYY-MM-DD. Defaults to today.'),
      },
      required: ['habit'],
    ),
    run: (repo, args) {
      final h = _habit(repo, args['habit']);
      final today = repo.today;
      final to = _date(args['to'], 'to') ?? today;
      final from = _date(args['from'], 'from') ?? addDays(to, -29);
      if (to.isBefore(from)) {
        throw const ToolProblem('"from" needs to be on or before "to".');
      }
      if (daysBetween(from, to) > 365) {
        throw const ToolProblem('Ask for a year or less at a time.');
      }
      return {
        'habit': {'id': h.id, 'name': h.name},
        'days': [
          for (var d = from; !d.isAfter(to); d = addDays(d, 1))
            {'day': dateKey(d), 'status': _dayStatus(repo, h, d, today)},
        ],
      };
    },
  ),
  McpTool(
    'list_tasks',
    'Tasks with their due date, whether they are important and urgent, '
        'which box of the matrix that puts them in, and whether they are done.',
    _object({
      'include_done': {
        'type': 'boolean',
        'description': 'Include finished tasks too. Defaults to false.',
      },
    }),
    run: (repo, args) => {
      'today': dateKey(repo.today),
      'tasks': [
        for (final t in repo.tasks)
          if (args['include_done'] == true || !t.done) _taskJson(repo, t),
      ],
    },
  ),
  McpTool(
    'get_weekly_review',
    "A week's review answers, plus the scorecard (daily habits rated good, "
        'bad or neutral).',
    _object({
      'week_of': _string(
        'Any day in the week, YYYY-MM-DD. Defaults to this week.',
      ),
    }),
    run: (repo, args) {
      final day = _date(args['week_of'], 'week_of') ?? repo.today;
      final review = repo.review(day);
      return {
        'weekOf': review.id,
        'answers': {
          for (final MapEntry(key: k, value: question)
              in WeeklyReview.prompts.entries)
            k: {'question': question, 'answer': review.answers[k] ?? ''},
        },
        'scorecard': [
          for (final s in repo.scorecard)
            {'text': s.text, 'rating': _ratingNames[s.rating] ?? 'neutral'},
        ],
      };
    },
  ),
  McpTool(
    'check_in',
    'Checks a habit in for a day: done (for a habit being broken, this '
        'means the person stayed clear), not_done to take a check-in back, '
        "or day_off for a planned rest that doesn't break the streak. A day "
        "that's done can't be made a day off.",
    _object(
      {
        'habit': _string('The habit id or name.'),
        'status': {
          'type': 'string',
          'enum': ['done', 'not_done', 'day_off'],
        },
        'date': _string('YYYY-MM-DD. Defaults to today. Not in the future.'),
      },
      required: ['habit', 'status'],
    ),
    writes: true,
    run: (repo, args) {
      final h = _habit(repo, args['habit']);
      final today = repo.today;
      final day = _date(args['date'], 'date') ?? today;
      if (day.isAfter(today)) {
        throw const ToolProblem("You can't check in for a day in the future.");
      }
      switch (args['status']) {
        case 'done':
          repo.setHabitDone(h.id, day, true);
        case 'not_done':
          repo.setHabitDone(h.id, day, false);
        case 'day_off':
          if (repo.isHabitDone(h.id, day)) {
            throw ToolProblem(
              '${h.name} is already done on ${dateKey(day)}, so it '
              "can't be a day off.",
            );
          }
          repo.setHabitOff(h.id, day, true);
        default:
          throw const ToolProblem(
            'status needs to be done, not_done or day_off.',
          );
      }
      return {
        'habit': {'id': h.id, 'name': h.name},
        'day': dateKey(day),
        'status': _dayStatus(repo, h, day, today),
      };
    },
  ),
  McpTool(
    'add_task',
    'Adds a one-off task.',
    _object(
      {
        'title': _string('What needs doing.'),
        'due': _string('Due date, YYYY-MM-DD. Leave out for no date.'),
        'important': {'type': 'boolean', 'description': 'It matters.'},
        'urgent': {'type': 'boolean', 'description': "It can't wait."},
      },
      required: ['title'],
    ),
    writes: true,
    run: (repo, args) {
      final title = _title(args['title']);
      final id = repo.addTask(
        title,
        due: _date(args['due'], 'due'),
        important: args['important'] == true,
        urgent: args['urgent'] == true,
      );
      return _taskJson(repo, repo.tasks.firstWhere((t) => t.id == id));
    },
  ),
  McpTool(
    'update_task',
    'Changes a task: its title, due date (null clears it), whether it is '
        'important or urgent, or finishes or reopens it with done. Only the '
        'fields given change.',
    _object(
      {
        'task': _string('The task id or title.'),
        'title': {'type': 'string'},
        'due': {
          'type': ['string', 'null'],
          'description': 'YYYY-MM-DD, or null for no date.',
        },
        'important': {'type': 'boolean'},
        'urgent': {'type': 'boolean'},
        'done': {'type': 'boolean'},
      },
      required: ['task'],
    ),
    writes: true,
    run: (repo, args) {
      final t = _task(repo, args['task']);
      if (const ['title', 'due', 'important', 'urgent'].any(args.containsKey)) {
        repo.updateTask(
          t.id,
          title: args.containsKey('title') ? _title(args['title']) : t.title,
          due: args.containsKey('due')
              ? _date(args['due'], 'due')
              : t.due == null
              ? null
              : tryParseDateKey(t.due!),
          important: args['important'] is bool
              ? args['important'] as bool
              : t.important,
          urgent: args['urgent'] is bool ? args['urgent'] as bool : t.urgent,
        );
      }
      if (args['done'] is bool && args['done'] != t.done) {
        repo.setTaskDone(t.id, args['done'] as bool);
      }
      return _taskJson(repo, repo.tasks.firstWhere((x) => x.id == t.id));
    },
  ),
  McpTool(
    'save_weekly_review',
    "Fills in this week's review. Give any of the answers; the others stay "
        'as they are. ${WeeklyReview.prompts.entries.map((e) => '${e.key}: "${e.value}"').join(' ')}',
    _object({
      for (final MapEntry(:key, :value) in WeeklyReview.prompts.entries)
        key: _string(value),
    }),
    writes: true,
    run: (repo, args) {
      final given = {
        for (final k in WeeklyReview.prompts.keys)
          if (args[k] case final String answer) k: answer,
      };
      if (given.isEmpty) {
        throw ToolProblem(
          'Give at least one answer: ${WeeklyReview.prompts.keys.join(', ')}.',
        );
      }
      for (final MapEntry(:key, :value) in given.entries) {
        repo.saveReview(repo.today, key, value.trim());
      }
      return {
        'weekOf': repo.review(repo.today).id,
        'saved': given.keys.toList(),
      };
    },
  ),
];

const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _ratingNames = {'+': 'good', '-': 'bad', '=': 'neutral'};

Map<String, Object?> _object(
  Map<String, Object?> properties, {
  List<String> required = const [],
}) => {
  'type': 'object',
  'properties': properties,
  if (required.isNotEmpty) 'required': required,
  'additionalProperties': false,
};

Map<String, Object?> _string(String description) => {
  'type': 'string',
  'description': description,
};

/// A date argument, or null if it was left out (or null).
DateTime? _date(Object? value, String name) {
  if (value == null) return null;
  final text = value is String ? value.trim() : '';
  final d = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)
      ? tryParseDateKey(text)
      : null;
  // A day that doesn't exist, like February 31, would otherwise roll over
  // into the next month.
  if (d == null || dateKey(d) != text) {
    throw ToolProblem('$name needs to be a real date, like 2026-12-04.');
  }
  return d;
}

String _title(Object? value) {
  final t = value is String ? value.trim() : '';
  if (t.isEmpty) throw const ToolProblem("The title can't be empty.");
  return t;
}

/// A habit by id, exact name, or a name containing [value]. An id or exact
/// name wins; a partial match has to be the only one.
Habit _habit(Repo repo, Object? value) =>
    _pick(value, repo.habits, (h) => h.name, (h) => h.id, 'habit');

/// A task by id or title, the same way. Open tasks win over finished ones
/// with the same title.
TaskItem _task(Repo repo, Object? value) {
  final all = repo.tasks;
  final open = all.where((t) => !t.done).toList();
  final text = value is String ? value.trim().toLowerCase() : '';
  if (all.any((t) => t.id == value)) {
    return all.firstWhere((t) => t.id == value);
  }
  if (open.where((t) => t.title.toLowerCase() == text).length == 1) {
    return open.firstWhere((t) => t.title.toLowerCase() == text);
  }
  return _pick(value, all, (t) => t.title, (t) => t.id, 'task');
}

T _pick<T>(
  Object? value,
  List<T> items,
  String Function(T) name,
  String Function(T) id,
  String kind,
) {
  final text = value is String ? value.trim() : '';
  if (text.isEmpty) throw ToolProblem('Say which $kind, by id or name.');
  for (final i in items) {
    if (id(i) == text) return i;
  }
  final lower = text.toLowerCase();
  final exact = items.where((i) => name(i).toLowerCase() == lower).toList();
  if (exact.length == 1) return exact.single;
  final partial = exact.isNotEmpty
      ? exact
      : items.where((i) => name(i).toLowerCase().contains(lower)).toList();
  if (partial.length == 1) return partial.single;
  if (partial.isEmpty) throw ToolProblem('No $kind matches "$text".');
  throw ToolProblem(
    'More than one $kind matches "$text": '
    '${partial.map((i) => '${name(i)} (${id(i)})').join(', ')}. '
    'Use the id.',
  );
}

Map<String, Object?> _taskJson(Repo repo, TaskItem t) => {
  'id': t.id,
  'title': t.title,
  'due': t.due,
  'important': t.important,
  'urgent': t.urgent,
  'box': taskQuadrant(t).label,
  'list': taskGroup(t, repo.today).label,
  'done': t.done,
  'doneAt': t.doneAt?.toUtc().toIso8601String(),
};

/// The same words as the summary's recent days.
String _dayStatus(Repo repo, Habit h, DateTime day, DateTime today) {
  if (repo.isHabitOff(h.id, day)) return 'day off';
  if (repo.isHabitDone(h.id, day)) return h.isQuit ? 'stayed clear' : 'done';
  if (!h.isScheduled(day)) return 'not scheduled';
  return day == today ? 'today' : 'missed';
}
