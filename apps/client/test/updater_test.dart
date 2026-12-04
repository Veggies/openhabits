import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:client/data/local_store.dart';
import 'package:client/data/updater.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

const suffix = '-windows-x64-setup.exe';
final current = Version.tryParse('0.4.0')!;

Map<String, Object?> asset(
  String name, {
  String? digest,
  String host = 'github.com',
}) => {
  'name': name,
  'digest': digest ?? 'sha256:${'a' * 64}',
  'browser_download_url':
      'https://$host/Veggies/openhabits/releases/download/x/$name',
};

Map<String, Object?> release(
  String tag, {
  bool draft = false,
  List<Map<String, Object?>>? assets,
}) => {
  'tag_name': tag,
  'draft': draft,
  'prerelease': true,
  'html_url': 'https://github.com/Veggies/openhabits/releases/tag/$tag',
  'assets': assets ?? [asset('OpenHabits-$tag$suffix')],
};

String? newest(List<Map<String, Object?>> releases, {Version? from}) =>
    newestRelease(releases, from ?? current, suffix)?.version.toString();

void main() {
  group('Version', () {
    test('reads tags with or without a v', () {
      expect(Version.tryParse('v0.5.0'), const Version(0, 5, 0));
      expect(Version.tryParse('0.5.0'), const Version(0, 5, 0));
      expect(
        Version.tryParse('v1.0.0-beta.1'),
        const Version(1, 0, 0, 'beta.1'),
      );
      expect(Version.tryParse('dev'), isNull);
      expect(Version.tryParse('1.2'), isNull);
      expect(Version.tryParse(''), isNull);
    });

    test('puts versions in order', () {
      expect(Version.tryParse('0.10.0')! > Version.tryParse('0.9.0')!, isTrue);
      expect(Version.tryParse('0.4.1')! > current, isTrue);
      expect(current > current, isFalse);
      expect(
        Version.tryParse('1.0.0')! > Version.tryParse('1.0.0-beta.1')!,
        isTrue,
      );
      expect(Version.tryParse('1.0.0-beta.1')! > current, isTrue);
    });

    test('puts test versions in order part by part', () {
      Version v(String text) => Version.tryParse(text)!;
      expect(v('1.0.0-beta.10') > v('1.0.0-beta.2'), isTrue);
      expect(v('1.0.0-beta') > v('1.0.0-alpha.5'), isTrue);
      expect(v('1.0.0-beta.1') > v('1.0.0-beta'), isTrue);
      expect(v('1.0.0-rc') > v('1.0.0-2'), isTrue, reason: 'numbers first');
      expect(v('1.0.0-0x2') > v('1.0.0-10'), isTrue, reason: '0x2 is a word');
      expect(
        newest([release('v0.5.0-beta.10')], from: v('0.5.0-beta.2')),
        '0.5.0-beta.10',
      );
    });
  });

  group('the newest release', () {
    test('is the newest one newer than this copy', () {
      expect(
        newest([release('v0.3.0'), release('v0.5.0'), release('v0.4.1')]),
        '0.5.0',
      );
      expect(newest([release('v0.4.0'), release('v0.3.0')]), isNull);
    });

    test('skips drafts', () {
      expect(newest([release('v0.5.0', draft: true)]), isNull);
    });

    test('skips test versions unless you are on one', () {
      expect(newest([release('v0.5.0-beta.1')]), isNull);
      expect(
        newest([
          release('v0.5.0-beta.1'),
        ], from: Version.tryParse('0.5.0-alpha.1')),
        '0.5.0-beta.1',
      );
    });

    test("needs this computer's file, with GitHub's checksum", () {
      expect(
        newest([
          release(
            'v0.5.0',
            assets: [asset('OpenHabits-v0.5.0-linux-x64.tar.gz')],
          ),
        ]),
        isNull,
      );
      expect(
        newest([
          release(
            'v0.5.0',
            assets: [asset('OpenHabits-v0.5.0$suffix', digest: 'null')],
          ),
        ]),
        isNull,
      );
    });

    test('only downloads from GitHub, under a plain file name', () {
      expect(
        newest([
          release(
            'v0.5.0',
            assets: [asset('OpenHabits-v0.5.0$suffix', host: 'evil.example')],
          ),
        ]),
        isNull,
      );
      expect(
        newest([
          release('v0.5.0', assets: [asset('../OpenHabits-v0.5.0$suffix')]),
        ]),
        isNull,
      );
    });

    test('falls back to an older release that has the file', () {
      expect(
        newest([
          release(
            'v0.6.0',
            assets: [asset('OpenHabits-v0.6.0-linux-x64.tar.gz')],
          ),
          release('v0.5.0'),
        ]),
        '0.5.0',
      );
    });
  });

  group('Updater', () {
    late LocalStore store;
    late Directory temp;
    late List<Map<String, Object?>> releases;
    late List<int> download;
    late int listRequests;
    late Completer<void>? holdDownload;
    late int quits;

    setUp(() {
      store = LocalStore(sqlite3.openInMemory());
      temp = Directory.systemTemp.createTempSync('updater_test');
      download = utf8.encode('the new installer');
      releases = [
        release('v0.5.0', assets: [installerFor('v0.5.0', download)]),
      ];
      listRequests = 0;
      holdDownload = null;
      quits = 0;
    });
    tearDown(() => temp.deleteSync(recursive: true));

    Updater updater({
      InstallMethod method = InstallMethod.windowsInstaller,
      bool gitHubDown = false,
    }) => Updater(
      store,
      current: current,
      suffix: suffix,
      app: Directory('${temp.path}/app')..createSync(),
      downloads: Directory('${temp.path}/downloads'),
      method: method,
      quit: () => quits++,
      client: MockClient((request) async {
        if (gitHubDown) return http.Response('', 500);
        if (request.url == releasesUrl) {
          listRequests++;
          return http.Response(jsonEncode(releases), 200);
        }
        await holdDownload?.future;
        return http.Response.bytes(download, 200);
      }),
    );

    test('shows the bar for a new version until you say "Not now"', () async {
      final u = updater();
      expect(u.showsBar, isFalse);
      expect((await u.check())?.version, const Version(0, 5, 0));
      expect(u.stage, UpdateStage.available);
      expect(u.showsBar, isTrue);

      u.dismiss();
      expect(u.showsBar, isFalse);
      await u.check();
      expect(u.showsBar, isFalse, reason: 'the same version stays dismissed');

      releases = [
        release('v0.6.0', assets: [installerFor('v0.6.0', download)]),
      ];
      await u.check();
      expect(u.showsBar, isTrue, reason: 'a newer one shows again');
    });

    test('"Check now" brings back a version you dismissed', () async {
      final u = updater();
      await u.check();
      u.dismiss();
      u.undismiss();
      expect(u.showsBar, isTrue);
    });

    test('with checks off, only "Check now" asks GitHub', () async {
      final u = updater();
      u.checks = false;
      expect(await u.check(), isNull);
      expect(listRequests, 0);
      expect(await u.check(now: true), isNotNull);
      expect(store.meta('updateCheck'), 'off', reason: 'kept on this device');
    });

    test(
      'a daily check stays quiet when GitHub is down; "Check now" says so',
      () async {
        final u = updater(gitHubDown: true);
        expect(await u.check(), isNull);
        await expectLater(u.check(now: true), throwsA(isA<HttpException>()));
      },
    );

    test('a download is checked against GitHub\'s checksum', () async {
      final u = updater();
      await u.check();
      expect(await u.download(), isTrue);
      expect(u.stage, UpdateStage.ready);
      expect(
        File('${temp.path}/downloads/OpenHabits-v0.5.0$suffix')
            .readAsBytesSync(),
        download,
      );
    });

    test("a download that doesn't match is thrown away", () async {
      final u = updater();
      await u.check();
      download = utf8.encode('something else');
      expect(await u.download(), isFalse);
      expect(u.stage, UpdateStage.failed);
      expect(u.error, contains("didn't match"));
      expect(
        File('${temp.path}/downloads/OpenHabits-v0.5.0$suffix').existsSync(),
        isFalse,
      );
    });

    test(
      'automatic updates download quietly, then say they\'re ready',
      () async {
        final u = updater();
        u.automatic = true;
        holdDownload = Completer();
        await u.check();
        expect(u.stage, UpdateStage.downloading);
        expect(u.showsBar, isFalse, reason: "you didn't ask for it");
        holdDownload!.complete();
        expect(await u.download(), isTrue);
        expect(u.stage, UpdateStage.ready);
        expect(u.showsBar, isTrue);
        expect(store.meta('updateAuto'), 'on', reason: 'kept on this device');
      },
    );

    test(
      'a newer version found mid-download wins over the older one',
      () async {
        final u = updater();
        await u.check();
        holdDownload = Completer();
        final older = u.download();
        await pumpEventQueue();

        releases = [
          release('v0.6.0', assets: [installerFor('v0.6.0', download)]),
        ];
        await u.check();
        holdDownload!.complete();
        expect(await older, isFalse, reason: "0.5.0 isn't the one to install");
        expect(u.stage, UpdateStage.available);

        expect(await u.download(), isTrue);
        expect(u.stage, UpdateStage.ready);
        expect(
          File('${temp.path}/downloads/OpenHabits-v0.6.0$suffix').existsSync(),
          isTrue,
        );
      },
    );

    test('each Linux update unpacks on its own, in a private folder', () async {
      // A small download for each version, with just the app in it.
      List<int> tarball(String text) {
        final from = Directory('${temp.path}/pack-$text')..createSync();
        File('${from.path}/openhabits').writeAsStringSync(text);
        final out = '${temp.path}/$text.tar.gz';
        final made = Process.runSync('tar', [
          '-czf',
          out,
          '-C',
          from.path,
          'openhabits',
        ]);
        expect(made.exitCode, 0, reason: '${made.stderr}');
        return File(out).readAsBytesSync();
      }

      final u = updater(method: InstallMethod.linuxFolder);
      File('${u.app.path}/openhabits').writeAsStringSync('0.4.0');
      String unpacked(String version) =>
          File('${u.app.path}/.openhabits-update-$version/openhabits')
              .readAsStringSync();

      download = tarball('0.5.0');
      releases = [
        release('v0.5.0', assets: [installerFor('v0.5.0', download)]),
      ];
      await u.check();
      expect(await u.download(), isTrue);
      expect(unpacked('0.5.0'), '0.5.0');
      if (!Platform.isWindows) {
        expect(
          (await u.downloads.stat()).mode & 0x3f,
          0,
          reason: 'only you can get into the downloads folder',
        );
      }

      download = tarball('0.6.0');
      releases = [
        release('v0.6.0', assets: [installerFor('v0.6.0', download)]),
      ];
      await u.check();
      expect(await u.download(), isTrue);
      expect(unpacked('0.5.0'), '0.5.0', reason: "0.6.0 didn't touch it");
      expect(unpacked('0.6.0'), '0.6.0');

      await u.install(reopen: false);
      expect(File('${u.app.path}/openhabits').readAsStringSync(), '0.6.0');
      u
        ..start()
        ..dispose();
      expect(
        u.app.listSync().map((e) => e.path.split(Platform.pathSeparator).last),
        ['openhabits'],
        reason: 'the 0.5.0 leftovers are cleared away',
      );
    });

    test('a download that stalls gives up, so you can try again', () async {
      final before = Updater.stallTimeout;
      Updater.stallTimeout = const Duration(milliseconds: 50);
      addTearDown(() => Updater.stallTimeout = before);
      final u = updater();
      await u.check();
      holdDownload = Completer();
      expect(await u.download(), isFalse);
      expect(u.stage, UpdateStage.failed);

      holdDownload = null;
      expect(await u.download(), isTrue);
    });

    test('a swap cut short is put right when the app next opens', () {
      final u = updater();
      final app = u.app;
      File('${app.path}/.openhabits-old-openhabits').writeAsStringSync('old');
      File('${app.path}/.openhabits-old-lib').writeAsStringSync('older');
      File('${app.path}/lib').writeAsStringSync('new');
      u
        ..start()
        ..dispose();
      expect(File('${app.path}/openhabits').readAsStringSync(), 'old');
      expect(File('${app.path}/lib').readAsStringSync(), 'new');
      expect(
        app.listSync().map((e) => e.path.split(Platform.pathSeparator).last),
        unorderedEquals(['openhabits', 'lib']),
      );
    });

    test("a copy that can't replace itself sends you to GitHub", () async {
      final u = updater(method: InstallMethod.manual);
      u.automatic = true;
      await u.check();
      expect(u.stage, UpdateStage.available);
      expect(await u.download(), isFalse);
      expect(await u.updateNow(), isFalse);
      expect(quits, 0);
    });
  });

  test('swapping in a Linux update replaces only its own files', () {
    final temp = Directory.systemTemp.createTempSync('swap_test');
    addTearDown(() => temp.deleteSync(recursive: true));
    void write(String path, String text) => File('${temp.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);

    write('app/openhabits', 'old app');
    write('app/lib/libapp.so', 'old lib');
    write('app/data/old.dat', 'old data');
    write('app/notes.txt', 'yours');
    write('app/.openhabits-update/openhabits', 'new app');
    write('app/.openhabits-update/lib/libapp.so', 'new lib');
    write('app/.openhabits-update/data/new.dat', 'new data');

    final app = Directory('${temp.path}/app');
    swapIn(Directory('${app.path}/.openhabits-update'), app);

    String read(String path) => File('${app.path}/$path').readAsStringSync();
    expect(read('openhabits'), 'new app');
    expect(read('lib/libapp.so'), 'new lib');
    expect(read('data/new.dat'), 'new data');
    expect(File('${app.path}/data/old.dat').existsSync(), isFalse);
    expect(read('notes.txt'), 'yours');
    expect(
      app.listSync().map((e) => e.path.split(Platform.pathSeparator).last),
      unorderedEquals(['openhabits', 'lib', 'data', 'notes.txt']),
    );
  });

  test('a Linux update that fails partway leaves the old copy working', () {
    final temp = Directory.systemTemp.createTempSync('swap_test');
    addTearDown(() => temp.deleteSync(recursive: true));
    void write(String path, String text) => File('${temp.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);

    write('app/openhabits', 'old app');
    write('app/lib/libapp.so', 'old lib');
    write('app/.openhabits-update/openhabits', 'new app');
    write('app/.openhabits-update/lib/libapp.so', 'new lib');

    final app = Directory('${temp.path}/app');
    final unpacked = Directory('${app.path}/.openhabits-update');
    // Moving in whichever comes second fails, after the first is swapped.
    var moves = 0;
    expect(
      () => swapIn(
        unpacked,
        app,
        rename: (from, to) {
          if (from.startsWith(unpacked.path) && ++moves == 2) {
            throw const FileSystemException('disk full');
          }
          FileSystemEntity.isDirectorySync(from)
              ? Directory(from).renameSync(to)
              : File(from).renameSync(to);
        },
      ),
      throwsA(isA<FileSystemException>()),
    );

    String read(String path) => File('${app.path}/$path').readAsStringSync();
    expect(read('openhabits'), 'old app');
    expect(read('lib/libapp.so'), 'old lib');
    expect(
      app.listSync().map((e) => e.path.split(Platform.pathSeparator).last),
      unorderedEquals(['openhabits', 'lib', '.openhabits-update']),
    );
  });
}

/// The installer in a release, with the checksum GitHub would list for
/// [bytes].
Map<String, Object?> installerFor(String tag, List<int> bytes) =>
    asset('OpenHabits-$tag$suffix', digest: 'sha256:${sha256.convert(bytes)}');
