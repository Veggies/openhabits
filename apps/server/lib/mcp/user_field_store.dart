import 'dart:math';

import 'package:core/core.dart';
import 'package:core/repo.dart';

import '../sync_store.dart';

/// One person's synced data as a [FieldStore], so the shared [Repo] can read
/// and change it on the server. Writes are stamped by the server and go
/// through the same merge as a device's sync, so every device pulls them
/// like any other change.
class UserFieldStore implements FieldStore {
  final SyncStore sync;
  final String userId;

  /// Tables read so far, kept for the length of one request.
  final _tables = <String, Map<String, Fields>>{};

  static final _random = Random.secure();

  UserFieldStore(this.sync, this.userId);

  @override
  Map<String, Fields> table(String table) =>
      _tables[table] ??= sync.rows(userId, table);

  @override
  Fields? row(String table, String id) => this.table(table)[id];

  @override
  void write(String table, String rowId, Fields fields) {
    if (fields.isEmpty) return;
    final hlc = sync.stamp();
    sync.apply(userId, [
      for (final MapEntry(:key, :value) in fields.entries)
        Change(table: table, rowId: rowId, field: key, value: value, hlc: hlc),
    ]);
    this.table(table).putIfAbsent(rowId, () => {}).addAll(fields);
  }

  /// Twelve random bytes as hex, like the apps' row ids.
  @override
  String newId() => [
    for (var i = 0; i < 12; i++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}
