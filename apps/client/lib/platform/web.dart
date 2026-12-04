import 'dart:async';
import 'dart:js_interop';

import 'package:http/http.dart' as http;
import 'package:sqlite3/wasm.dart';
import 'package:web/web.dart' as web;

/// The app's database, kept in this browser's storage (IndexedDB) for this
/// site. [path] is only used on a computer.
Future<CommonDatabase> openAppDatabase(String? path) async {
  // web/sqlite3.wasm, which must match the sqlite3 package's version
  // (test/web_files_test.dart checks).
  final sqlite = await WasmSqlite3.loadFromUrl(
    Uri.base.resolve('sqlite3.wasm'),
  );
  sqlite.registerVirtualFileSystem(
    await IndexedDbFileSystem.open(dbName: 'openhabits'),
    makeDefault: true,
  );
  return sqlite.open('/data.sqlite');
}

CommonDatabase openDatabaseFile(String path) =>
    throw UnsupportedError("A browser can't open database files.");

CommonDatabase openMemoryDatabase() =>
    throw UnsupportedError('Use openAppDatabase in a browser.');

/// The browser's own connection. It only ever talks to the server behind
/// this web app, which has a normal certificate if it has one at all.
http.Client serverHttpClient(
  bool Function(String host, List<int> der) trusts,
) => http.Client();

/// The server behind this web app: the `openhabits-web` service forwards
/// everything under `/api/` to it, and so does `flutter run -d chrome`
/// (web_dev_config.yaml).
String? sameOriginServer() =>
    Uri.base.removeFragment().resolve('api').toString();

/// Holds a lock for as long as this tab is open, so a second tab knows to
/// step aside. Two tabs writing the same database would overwrite each
/// other's changes.
Future<bool> claimThisWindow() {
  final claimed = Completer<bool>();
  web.window.navigator.locks.request(
    'openhabits',
    web.LockOptions(ifAvailable: true),
    ((web.Lock? lock) {
      claimed.complete(lock != null);
      // Never finishes, so the lock is held until the tab closes.
      return lock == null ? null : Completer<JSAny?>().future.toJS;
    }).toJS,
  );
  return claimed.future;
}

/// The soft tick, the same file as the other apps
/// (assets/sounds/tick.wav, which Flutter serves under assets/).
void playTickSound() {
  final audio = web.HTMLAudioElement()..src = 'assets/assets/sounds/tick.wav';
  audio.play().toDart.ignore();
}
