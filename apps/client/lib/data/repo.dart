import 'package:core/repo.dart' as core;

import 'local_store.dart';

export 'package:core/repo.dart' hide Repo;

/// The shared [core.Repo], over this device's [LocalStore], so app code can
/// also reach the store's own settings and change notifications.
class Repo extends core.Repo {
  Repo(LocalStore super.store, {super.clock});

  @override
  LocalStore get store => super.store as LocalStore;

  static int growDaysNeeded(int scheduled) =>
      core.Repo.growDaysNeeded(scheduled);
}
