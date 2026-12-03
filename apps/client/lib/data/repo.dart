import 'package:core/core.dart' show dateKey;
import 'package:core/repo.dart' as core;

import 'local_store.dart';

export 'package:core/repo.dart' hide Repo;

/// The shared [core.Repo], over this device's [LocalStore], so app code can
/// also reach the store's own settings and change notifications.
class Repo extends core.Repo {
  Repo(LocalStore super.store, {super.clock}) {
    _day = dateKey(clock());
  }

  @override
  LocalStore get store => super.store as LocalStore;

  late String _day;

  /// If the date has changed since this last looked, has the screens move
  /// on to the new day, since nothing else would tell them. Returns
  /// whether it had. The app calls this every few seconds and whenever it
  /// comes back to the front. Matches `Repo.checkNewDay` in Swift.
  bool checkNewDay() {
    final day = dateKey(clock());
    if (day == _day) return false;
    _day = day;
    store.refreshViews();
    return true;
  }

  static int growDaysNeeded(int scheduled) =>
      core.Repo.growDaysNeeded(scheduled);
}
