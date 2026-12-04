/// The few things the app does differently on a computer (Windows, Linux)
/// and in a web browser. Everything else is shared.
///
/// - `openAppDatabase`, `openDatabaseFile`, `openMemoryDatabase`: SQLite
///   in a file on a computer; in a browser, SQLite compiled to WebAssembly
///   (web/sqlite3.wasm), kept in the browser's own storage (IndexedDB).
/// - `serverHttpClient`: on a computer it also trusts the server's own
///   remote-access certificate once its fingerprint is pinned. A browser
///   can't, and doesn't need to: the web app reaches the server through the
///   address it was opened from.
/// - `sameOriginServer`: in a browser, the server behind the web app
///   (`<this page>/api`); on a computer, null, so you type an address.
/// - `claimThisWindow`: in a browser, false if the app is already open in
///   another tab, since two tabs writing the same database would spoil it.
/// - `playTickSound`: the soft tick when you tick something off.
library;

export 'native.dart' if (dart.library.js_interop) 'web.dart';
