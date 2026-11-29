import 'dart:convert';
import 'dart:io';

import 'package:core/core.dart';
import 'package:core/repo.dart';
import 'package:test/test.dart';

/// Rows in memory, merged field by field like the apps' stores.
class MemoryStore implements FieldStore {
  final _tables = <String, Map<String, Fields>>{};
  var _next = 0;

  @override
  Map<String, Fields> table(String table) => _tables[table] ?? const {};

  @override
  Fields? row(String table, String id) => _tables[table]?[id];

  @override
  void write(String table, String rowId, Fields fields) =>
      (_tables[table] ??= {}).putIfAbsent(rowId, () => {}).addAll(fields);

  @override
  String newId() => 'id${_next++}';
}

void main() {
  // fixtures/summary.json: the apps print the same summary for the same
  // data, and so does the server's MCP get_summary, which uses this code.
  test('the shared summary matches the fixture', () {
    final f = jsonDecode(
      File('../../fixtures/summary.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final now = parseDateKey(f['today'] as String)
        .add(Duration(hours: f['hour'] as int));
    final store = MemoryStore();
    for (final row in (f['rows'] as List).cast<Map>()) {
      store.write(
        row['table'] as String,
        row['id'] as String,
        (storedTimes(row['fields']) as Map).cast<String, Object?>(),
      );
    }
    final got = jsonDecode(
      jsonEncode(summary(Repo(store, clock: () => now))),
    ) as Map<String, Object?>..remove('generatedAt');
    expect(got, storedTimes(f['summary']));
  });
}

/// summary.json writes times as local wall-clock times ("2026-11-28T15:00"
/// without a Z), so it means the same in every time zone. Stored times are
/// UTC, so this turns each one into UTC, keeping its fractional seconds as
/// written. Matches `storedTimes` in the apps' summary tests.
Object? storedTimes(Object? value) => switch (value) {
  final String s when _wallClock.hasMatch(s) => _toUtc(s),
  final Map m => {for (final e in m.entries) e.key: storedTimes(e.value)},
  final List l => [for (final v in l) storedTimes(v)],
  _ => value,
};

final _wallClock = RegExp(r'^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})(\.\d+)?$');

String _toUtc(String s) {
  final m = _wallClock.firstMatch(s)!;
  final utc = DateTime.parse(m[1]!).toUtc().toIso8601String();
  return '${utc.substring(0, 19)}${m[2] ?? ''}Z';
}
