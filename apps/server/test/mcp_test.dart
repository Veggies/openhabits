import 'package:core/core.dart';
import 'package:core/repo.dart';
import 'package:server/api.dart';
import 'package:server/auth/auth_store.dart';
import 'package:server/mcp/user_field_store.dart';
import 'package:server/settings_store.dart';
import 'package:server/sync_store.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import 'package:timezone/data/latest.dart' as tz;

import 'support/requests.dart';

void main() {
  late SyncStore store;
  late AuthStore auth;
  late SettingsStore settings;
  late Handler handler;
  late String owner;
  late String ownerId;
  var now = DateTime.utc(2026, 11, 29, 9);

  Future<String> login(String username, String password) async {
    final (status, b) = await send(
      handler,
      'POST',
      '/auth/login',
      body: {'username': username, 'password': password, 'device': 'test'},
    );
    expect(status, 200, reason: '$b');
    return b['token'] as String;
  }

  /// Makes an API key through the app's API and returns it.
  Future<String> makeKey(
    String access, {
    int? days,
    String? token,
    String? timeZone,
  }) async {
    final (status, b) = await send(
      handler,
      'POST',
      '/api-keys',
      token: token ?? owner,
      body: {
        'name': 'Gemini CLI',
        'access': access,
        'expiresInDays': days,
        'timeZone': timeZone,
      },
    );
    expect(status, 200, reason: '$b');
    return b['key'] as String;
  }

  var nextId = 1;

  /// One JSON-RPC call to /mcp with [key]; returns the status and answer.
  Future<(int, Map<String, Object?>)> mcp(
    String? key,
    String method, [
    Map<String, Object?> params = const {},
  ]) => send(
    handler,
    'POST',
    '/mcp',
    token: key,
    body: {
      'jsonrpc': '2.0',
      'id': nextId++,
      'method': method,
      'params': params,
    },
  );

  Future<Map<String, Object?>> call(
    String key,
    String tool, [
    Map<String, Object?> args = const {},
  ]) async {
    final (status, b) = await mcp(key, 'tools/call', {
      'name': tool,
      'arguments': args,
    });
    expect(status, 200, reason: '$b');
    return b;
  }

  Repo repoFor(String userId) =>
      Repo(UserFieldStore(store, userId), clock: () => now.toLocal());

  setUpAll(tz.initializeTimeZones);

  setUp(() async {
    now = DateTime.utc(2026, 11, 29, 9);
    store = SyncStore.inMemory();
    auth = AuthStore(store, clock: () => now);
    settings = SettingsStore(store.db);
    auth.createOwner('ryan', password: 'correct horse');
    ownerId = auth.userByName('ryan')!.id;
    handler = buildHandler(store, auth, settings: settings, now: () => now);
    owner = await login('ryan', 'correct horse');
  });

  tearDown(() => store.close());

  test('the MCP server is off until the owner turns it on', () async {
    final key = await makeKey('read');
    expect((await mcp(key, 'ping')).$1, 404);
    expect((await send(handler, 'GET', '/mcp-settings', token: owner)).$2, {
      'enabled': false,
      'canChange': true,
      'remoteUrl': null,
    });

    auth.createUser('sam', password: 'battery staple');
    final sam = await login('sam', 'battery staple');
    final (forbidden, _) = await send(
      handler,
      'PUT',
      '/admin/mcp',
      token: sam,
      body: {'enabled': true},
    );
    expect(forbidden, 403);
    expect(
      (await send(handler, 'GET', '/mcp-settings', token: sam)).$2['canChange'],
      false,
    );

    final (ok, on) = await send(
      handler,
      'PUT',
      '/admin/mcp',
      token: owner,
      body: {'enabled': true},
    );
    expect(ok, 200);
    expect(on['enabled'], true);
    expect((await mcp(key, 'ping')).$1, 200);
  });

  group('turned on', () {
    setUp(() => settings.mcpEnabled = true);

    test(
      'an API key only works for MCP, and a session only for the app',
      () async {
        final key = await makeKey('write');
        expect((await mcp(null, 'ping')).$1, 401);
        expect((await mcp(owner, 'ping')).$1, 401); // a device's session
        expect(
          (await send(handler, 'POST', '/sync', token: key, body: {})).$1,
          401,
        );

        final (status, b) = await mcp(key, 'initialize', {
          'protocolVersion': '2025-06-18',
          'capabilities': {},
          'clientInfo': {'name': 'test', 'version': '1'},
        });
        expect(status, 200);
        final result = b['result'] as Map;
        expect(result['protocolVersion'], '2025-06-18');
        expect((result['serverInfo'] as Map)['name'], 'openhabits');

        // A notification gets no answer.
        final r = await handler(
          Request(
            'POST',
            Uri.parse('http://localhost/mcp'),
            headers: {
              'authorization': 'Bearer $key',
              'content-type': 'application/json',
            },
            body: '{"jsonrpc":"2.0","method":"notifications/initialized"}',
          ),
        );
        expect(r.statusCode, 202);
      },
    );

    test('a web page on another site is turned away', () async {
      final key = await makeKey('read');
      final (status, _) = await send(
        handler,
        'POST',
        '/mcp',
        token: key,
        headers: {'origin': 'https://evil.example'},
        body: {'jsonrpc': '2.0', 'id': 1, 'method': 'ping'},
      );
      expect(status, 403);
    });

    test('a read-only key never sees the write tools', () async {
      final key = await makeKey('read');
      final (_, list) = await mcp(key, 'tools/list');
      final names = [
        for (final t in (list['result'] as Map)['tools'] as List) t['name'],
      ];
      expect(names, [
        'get_summary',
        'list_habits',
        'get_habit_history',
        'list_tasks',
        'get_weekly_review',
      ]);
      final (_, refused) = await mcp(key, 'tools/call', {
        'name': 'add_task',
        'arguments': {'title': 'Sneaky'},
      });
      expect((refused['error'] as Map)['code'], -32602);
      expect(repoFor(ownerId).tasks, isEmpty);
    });

    test('a write key checks in, and the change syncs to devices', () async {
      final repo = repoFor(ownerId);
      final read = repo.createHabit({'name': 'Read'});
      final key = await makeKey('write');
      final (_, list) = await mcp(key, 'tools/list');
      expect(((list['result'] as Map)['tools'] as List).length, 9);

      final before = store.cursor;
      final checked = await call(key, 'check_in', {
        'habit': 'read',
        'status': 'done',
      });
      final out = (checked['result'] as Map)['structuredContent'] as Map;
      expect(out['status'], 'done');
      expect(out['day'], dateKey(now.toLocal()));

      // A device pulling since before sees the check-in.
      final (_, pulled) = await send(
        handler,
        'POST',
        '/sync',
        token: owner,
        body: {'since': before, 'changes': []},
      );
      final fields = {
        for (final c in pulled['changes'] as List)
          if (c['table'] == Tables.habitChecks) c['field']: c['value'],
      };
      expect(fields['done'], true);
      expect(fields['habitId'], read);

      // A day off can't replace a check-in, and the future is off limits.
      final off = await call(key, 'check_in', {
        'habit': read,
        'status': 'day_off',
      });
      expect((off['result'] as Map)['isError'], true);
      final future = await call(key, 'check_in', {
        'habit': read,
        'status': 'done',
        'date': dateKey(addDays(now.toLocal(), 1)),
      });
      expect((future['result'] as Map)['isError'], true);
    });

    test("today is the key's person's today, not the server's", () async {
      final read = repoFor(ownerId).createHabit({'name': 'Read'});
      // 1pm UTC on the 29th is 2am on the 30th in New Zealand...
      now = DateTime.utc(2026, 11, 29, 13);
      final nz = await makeKey('write', timeZone: 'Pacific/Auckland');
      final there = await call(nz, 'check_in', {
        'habit': read,
        'status': 'done',
      });
      expect(
        ((there['result'] as Map)['structuredContent'] as Map)['day'],
        '2026-11-30',
      );
      // ...and 3am UTC on the 30th is still the 29th in California.
      now = DateTime.utc(2026, 11, 30, 3);
      final la = await makeKey('write', timeZone: 'America/Los_Angeles');
      final here = await call(la, 'check_in', {
        'habit': read,
        'status': 'done',
      });
      expect(
        ((here['result'] as Map)['structuredContent'] as Map)['day'],
        '2026-11-29',
      );
      // A zone the server doesn't know is ignored rather than refused.
      await makeKey('read', timeZone: 'Mars/Olympus_Mons');
      expect([
        for (final k in auth.apiKeysFor(ownerId)) k['timeZone'],
      ], unorderedEquals(['Pacific/Auckland', 'America/Los_Angeles', null]));
    });

    test("stored times are read in the key's time zone too", () async {
      // Made at 12:30 UTC on the 29th: already the 30th in New Zealand.
      now = DateTime.utc(2026, 11, 29, 12, 30);
      repoFor(ownerId).createHabit({'name': 'Read'});
      now = DateTime.utc(2026, 11, 30, 0);
      final nz = await makeKey('read', timeZone: 'Pacific/Auckland');
      final out = await call(nz, 'get_summary');
      final summary = (out['result'] as Map)['structuredContent'] as Map;
      final habit = (summary['habits'] as List).single as Map;
      expect(habit['startedOn'], '2026-11-30');
      expect(summary['today'], '2026-11-30');
    });

    test('a date that does not exist is refused, not rolled over', () async {
      final key = await makeKey('write');
      final out = await call(key, 'add_task', {
        'title': 'Pay the rent',
        'due': '2026-02-31',
      });
      expect((out['result'] as Map)['isError'], true);
      expect(repoFor(ownerId).tasks, isEmpty);
    });

    test(
      'a write that loses to a device with its clock ahead says so',
      () async {
        final repo = repoFor(ownerId);
        final read = repo.createHabit({'name': 'Read'});
        final day = now.toLocal();
        // A phone with its clock three days ahead checked in today.
        store.apply(ownerId, [
          Change(
            table: Tables.habitChecks,
            rowId: Habit.checkId(read, day),
            field: 'done',
            value: true,
            hlc: Hlc(
              DateTime.now()
                  .add(const Duration(days: 3))
                  .millisecondsSinceEpoch,
              0,
              'phone',
            ),
          ),
        ]);
        final key = await makeKey('write');
        final out = await call(key, 'check_in', {
          'habit': read,
          'status': 'not_done',
        });
        expect((out['result'] as Map)['isError'], true);
        expect(repoFor(ownerId).isHabitDone(read, day), true);
      },
    );

    test(
      'arguments are checked against the schema before anything is written',
      () async {
        final key = await makeKey('write');
        for (final args in <Map<String, Object?>>[
          {
            'title': 'Pay the bill',
            'urgent': 'true',
          }, // a string, not a boolean
          {'title': 'Pay the bill', 'colour': 'red'}, // not an argument
          {'urgent': true}, // no title
        ]) {
          final out = await call(key, 'add_task', args);
          expect((out['result'] as Map)['isError'], true, reason: '$args');
        }
        final wrongStatus = await call(key, 'check_in', {
          'habit': 'Read',
          'status': 'skipped',
        });
        expect((wrongStatus['result'] as Map)['isError'], true);
        expect(repoFor(ownerId).tasks, isEmpty);
      },
    );

    test('a write that would only half save saves nothing', () async {
      final repo = repoFor(ownerId);
      final id = repo.addTask('Pay the bill');
      // A phone with its clock three days ahead changed "urgent".
      store.apply(ownerId, [
        Change(
          table: Tables.tasks,
          rowId: id,
          field: 'urgent',
          value: true,
          hlc: Hlc(
            DateTime.now().add(const Duration(days: 3)).millisecondsSinceEpoch,
            0,
            'phone',
          ),
        ),
      ]);
      final key = await makeKey('write');
      final out = await call(key, 'update_task', {
        'task': id,
        'title': 'Pay the phone bill',
      });
      expect((out['result'] as Map)['isError'], true);
      expect(repoFor(ownerId).tasks.single.title, 'Pay the bill');
    });

    test('tasks can be added, changed and finished, but not deleted', () async {
      final key = await makeKey('write');
      final added = await call(key, 'add_task', {
        'title': '  Renew the passport ',
        'due': '2026-12-04',
        'important': true,
      });
      final task = (added['result'] as Map)['structuredContent'] as Map;
      expect(task['title'], 'Renew the passport');
      expect(task['box'], 'Plan it');

      final done = await call(key, 'update_task', {
        'task': 'passport',
        'due': null,
        'done': true,
      });
      final after = (done['result'] as Map)['structuredContent'] as Map;
      expect(after['done'], true);
      expect(after['due'], isNull);
      expect(after['important'], true); // untouched

      final (_, list) = await mcp(key, 'tools/list');
      expect([
        for (final t in (list['result'] as Map)['tools'] as List) t['name'],
      ], isNot(contains(contains('delete'))));
    });

    test('the summary is the same one the apps print', () async {
      repoFor(ownerId).createHabit({'name': 'Read'});
      final key = await makeKey('read');
      final out = await call(key, 'get_summary');
      final summary = (out['result'] as Map)['structuredContent'] as Map;
      expect([for (final h in summary['habits'] as List) h['name']], ['Read']);
    });

    test('a key only reaches its own person', () async {
      auth.createUser('sam', password: 'battery staple');
      final sam = await login('sam', 'battery staple');
      repoFor(ownerId).addTask('Ryan only');
      final samKey = await makeKey('read', token: sam);
      final out = await call(samKey, 'list_tasks');
      expect(((out['result'] as Map)['structuredContent'] as Map)['tasks'], []);
      // Nor can Sam see or revoke Ryan's keys.
      final ryanKey = await makeKey('read');
      final id = auth.apiKeysFor(ownerId).first['id'] as String;
      expect(
        (await send(handler, 'DELETE', '/api-keys/$id', token: sam)).$1,
        404,
      );
      expect((await mcp(ryanKey, 'ping')).$1, 200);
    });

    test('revoked and expired keys stop working', () async {
      final key = await makeKey('read', days: 30);
      final (_, listed) = await send(handler, 'GET', '/api-keys', token: owner);
      final info = (listed['keys'] as List).single as Map;
      expect(info['lastFour'], key.substring(key.length - 4));
      expect(info.containsKey('key'), false);
      expect((await mcp(key, 'ping')).$1, 200);
      expect(
        (await send(handler, 'GET', '/api-keys', token: owner)).$2['keys'],
        [containsPair('lastUsed', isNotNull)],
      );

      now = now.add(const Duration(days: 31));
      expect((await mcp(key, 'ping')).$1, 401);

      now = DateTime.utc(2026, 11, 29, 9);
      final other = await makeKey('write');
      final id = auth
          .apiKeysFor(ownerId)
          .firstWhere((k) => other.endsWith(k['lastFour'] as String))['id'];
      expect(
        (await send(handler, 'DELETE', '/api-keys/$id', token: owner)).$1,
        200,
      );
      expect((await mcp(other, 'ping')).$1, 401);
    });
  });
}
