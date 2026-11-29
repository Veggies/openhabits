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
        (row['fields'] as Map).cast<String, Object?>(),
      );
    }
    final got = jsonDecode(
      jsonEncode(summary(Repo(store, clock: () => now))),
    ) as Map<String, Object?>..remove('generatedAt');
    expect(got, f['summary']);
  });
}
