import 'models.dart';

/// Where [Repo] reads and writes rows: the app's local database, or one
/// person's synced data on the server. Writing merges [fields] into the row.
abstract interface class FieldStore {
  /// Every row of [table], by id, including deleted ones.
  Map<String, Fields> table(String table);

  Fields? row(String table, String id);

  void write(String table, String rowId, Fields fields);

  /// A new random row id.
  String newId();
}
