import 'dart:convert';
import 'dart:io';

import 'package:client/cli.dart';
import 'package:client/data/local_store.dart';
import 'package:client/data/repo.dart';
import 'package:client/data/summary.dart';
import 'package:core/core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // fixtures/summary.json: both apps print the same summary for the same
  // data.
  test('the summary matches the shared fixture', () {
    final f = jsonDecode(
      File('../../fixtures/summary.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final now = parseDateKey(f['today'] as String)
        .add(Duration(hours: f['hour'] as int));
    final store = LocalStore.inMemory();
    for (final row in (f['rows'] as List).cast<Map>()) {
      store.write(
        row['table'] as String,
        row['id'] as String,
        (row['fields'] as Map).cast<String, Object?>(),
      );
    }
    // Through JSON and back, as `openhabits summary` prints it.
    final got = jsonDecode(
      jsonEncode(summary(Repo(store, clock: () => now))),
    ) as Map<String, Object?>..remove('generatedAt');
    expect(got, f['summary']);
  });

  test('only a plain word is a command', () async {
    expect(await runCommand([]), isNull);
    // Options a desktop passes when it opens the app.
    expect(await runCommand(['--some-desktop-option']), isNull);
    expect(await runCommand(['help']), 0);
    expect(await runCommand(['--help']), 0);
    expect(await runCommand(['nope']), 2);
  });

  test('keys print in alphabetical order, as on the Mac', () {
    expect(
      jsonEncode(
        sortKeys({
          'b': 1,
          'a': [
            {'d': 1, 'c': 2},
          ],
        }),
      ),
      '{"a":[{"c":2,"d":1}],"b":1}',
    );
  });
}
