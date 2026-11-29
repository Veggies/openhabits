/// Typed reads and writes over a person's data, and the summary built from
/// them. Shared by the Flutter app and the server. Kept apart from
/// `core.dart` so the app can use its own [Repo] that knows its local store.
library;

export 'src/field_store.dart';
export 'src/repo.dart';
export 'src/strength.dart';
export 'src/summary.dart';
