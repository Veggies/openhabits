import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// The SHA-256 of `sqlite3.wasm` from each release of the sqlite3 package,
/// as GitHub lists it on github.com/simolus3/sqlite3.dart/releases.
const _wasmChecksums = {
  '3.9.2': 'e7451780e78c56ff864fe9317a0fbcd6aeb2e8de3beba7f5efd963202f7ec3d9',
};

void main() {
  // The web app runs SQLite from web/sqlite3.wasm, which only works with
  // the sqlite3 package version it was built for. A mismatch builds fine
  // and then fails in the browser, so it's caught here instead.
  test('web/sqlite3.wasm matches the sqlite3 package', () {
    final lock = File('../../pubspec.lock').readAsStringSync();
    final version = RegExp(
      // \r?: Git on Windows may check the file out with CRLF endings.
      r'\n  sqlite3:\r?\n(?:    .*\r?\n)*?    version: "([^"]+)"',
    ).firstMatch(lock)![1]!;
    final actual = sha256
        .convert(File('web/sqlite3.wasm').readAsBytesSync())
        .toString();

    expect(
      _wasmChecksums[version],
      isNotNull,
      reason:
          'sqlite3 is now $version. Download sqlite3.wasm from '
          'https://github.com/simolus3/sqlite3.dart/releases/tag/sqlite3-$version '
          'into apps/client/web/, and add its SHA-256 (listed on that page) '
          'to _wasmChecksums in this test.',
    );
    expect(
      actual,
      _wasmChecksums[version],
      reason: "web/sqlite3.wasm isn't the one from sqlite3 $version's release.",
    );
  });
}
