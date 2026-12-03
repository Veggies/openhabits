import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'local_store.dart';

/// The version this copy was built as, like "v0.5.0". The Desktop workflow
/// sets it with `--dart-define` when it builds a release. Builds without it,
/// like `flutter run` and tests, never look for updates.
const builtVersion = String.fromEnvironment('OPENHABITS_VERSION');

/// Where the list of releases comes from.
final releasesUrl = Uri.parse(
  'https://api.github.com/repos/Veggies/openhabits/releases?per_page=30',
);

/// A version number like 0.5.0, or 1.0.0-beta.1 for a test version.
@immutable
class Version implements Comparable<Version> {
  final int major, minor, patch;

  /// What comes after a hyphen, for a test version.
  final String? pre;

  const Version(this.major, this.minor, this.patch, [this.pre]);

  static final _pattern = RegExp(
    r'^v?(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?$',
  );

  /// Reads "0.5.0" or a tag like "v0.5.0". Null for anything else.
  static Version? tryParse(String text) {
    final m = _pattern.firstMatch(text.trim());
    if (m == null) return null;
    return Version(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!), m[4]);
  }

  @override
  int compareTo(Version other) {
    for (final (a, b) in [
      (major, other.major),
      (minor, other.minor),
      (patch, other.patch),
    ]) {
      if (a != b) return a.compareTo(b);
    }
    if (pre == other.pre) return 0;
    // 1.0.0 comes after its test versions, like 1.0.0-beta.1.
    if (pre == null) return 1;
    if (other.pre == null) return -1;
    return pre!.compareTo(other.pre!);
  }

  bool operator >(Version other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) => other is Version && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(major, minor, patch, pre);

  @override
  String toString() => '$major.$minor.$patch${pre == null ? '' : '-$pre'}';
}

/// A newer version on GitHub, and the file that updates this copy to it.
@immutable
class Release {
  final Version version;

  /// The release's page, with what's new.
  final Uri page;
  final String fileName;
  final Uri download;

  /// The file's SHA-256 as GitHub lists it, to check the download against.
  final String sha256;

  const Release({
    required this.version,
    required this.page,
    required this.fileName,
    required this.download,
    required this.sha256,
  });
}

/// The newest release in [releases] (GitHub's list) that's newer than
/// [current] and has a file ending in [suffix]. Drafts are skipped, and so
/// are test versions (like 1.0.0-beta.1) unless you're already on one.
Release? newestRelease(List<dynamic> releases, Version current, String suffix) {
  Release? best;
  for (final release in releases) {
    if (release is! Map || release['draft'] == true) continue;
    final version = Version.tryParse('${release['tag_name']}');
    if (version == null || !(version > current)) continue;
    if (version.pre != null && current.pre == null) continue;
    if (best != null && !(version > best.version)) continue;
    final page = Uri.tryParse('${release['html_url']}');
    final assets = release['assets'];
    if (page == null || assets is! List) continue;
    for (final asset in assets) {
      if (asset is! Map) continue;
      final name = '${asset['name']}';
      final digest = '${asset['digest']}';
      final url = Uri.tryParse('${asset['browser_download_url']}');
      // Only GitHub's own download links, and a plain file name, since it's
      // saved under that name.
      if (!name.endsWith(suffix) ||
          name.contains('/') ||
          name.contains(r'\') ||
          !digest.startsWith('sha256:') ||
          url == null ||
          !url.isScheme('https') ||
          url.host != 'github.com') {
        continue;
      }
      best = Release(
        version: version,
        page: page,
        fileName: name,
        download: url,
        sha256: digest.substring('sha256:'.length).toLowerCase(),
      );
      break;
    }
  }
  return best;
}

/// How this copy can put a new version in place.
enum InstallMethod {
  /// Installed with the Windows installer: the new installer runs quietly
  /// over it.
  windowsInstaller,

  /// The Linux download, in a folder you can change: the new files are
  /// swapped in.
  linuxFolder,

  /// Anything else, like the Windows zip or a folder you can't change.
  /// "Update" opens the download page instead.
  manual;

  /// How the copy in [app] (the folder the app runs from) can update.
  static InstallMethod detect(Directory app) {
    if (Platform.isWindows) {
      return File('${app.path}/unins000.exe').existsSync()
          ? windowsInstaller
          : manual;
    }
    if (Platform.isLinux) return _canWrite(app) ? linuxFolder : manual;
    return manual;
  }

  static bool _canWrite(Directory dir) {
    try {
      final probe = File('${dir.path}/.openhabits-write-check')
        ..writeAsStringSync('');
      probe.deleteSync();
      return true;
    } on FileSystemException {
      return false;
    }
  }
}

/// The end of the file name for this computer's download.
String? get platformSuffix => Platform.isWindows
    ? '-windows-x64-setup.exe'
    : Platform.isLinux
    ? '-linux-x64.tar.gz'
    : null;

enum UpdateStage { none, available, downloading, ready, installing, failed }

/// Looks for a new version on GitHub once a day, and puts it in place: right
/// away when you click "Update", or when you close the app if automatic
/// updates are on. The settings are kept per device. Nothing about you or
/// your habits is sent; GitHub only sees that a copy asked.
class Updater extends ChangeNotifier {
  final LocalStore store;
  final Version current;
  final InstallMethod method;
  final String suffix;

  /// The folder the app runs from.
  final Directory app;

  /// Where downloads wait until they're installed.
  final Directory downloads;
  final http.Client _http;

  /// Quits the app, once the update is on its way.
  final void Function() quit;

  Updater(
    this.store, {
    required this.current,
    required this.suffix,
    required this.app,
    required this.downloads,
    InstallMethod? method,
    http.Client? client,
    void Function()? quit,
  }) : method = method ?? InstallMethod.detect(app),
       _http = client ?? http.Client(),
       quit = quit ?? (() => exit(0));

  /// The updater for this copy, or null if it can't update: a build without
  /// a version (see [builtVersion]), or a computer there's no download for.
  static Updater? forThisCopy(LocalStore store) {
    final current = Version.tryParse(builtVersion);
    final suffix = platformSuffix;
    if (current == null || suffix == null) return null;
    return Updater(
      store,
      current: current,
      suffix: suffix,
      app: File(Platform.resolvedExecutable).parent,
      downloads: Directory('${Directory.systemTemp.path}/openhabits-update'),
    );
  }

  UpdateStage stage = UpdateStage.none;

  /// The newer version that's been found.
  Release? release;

  /// How much of the download is done, from 0 to 1, when that's known.
  double? progress;

  /// What went wrong, in words for the bar.
  String? error;

  /// Whether you clicked "Update", so the bar shows how it's going. A
  /// download that starts by itself happens quietly.
  bool _asked = false;
  File? _downloaded;
  Future<bool>? _downloading;
  Timer? _daily;

  /// Looks for a new version once a day, starting shortly after launch.
  void start() {
    _cleanUp();
    _daily = Timer.periodic(const Duration(days: 1), (_) => check());
    Timer(const Duration(seconds: 10), check);
  }

  @override
  void dispose() {
    _daily?.cancel();
    _http.close();
    super.dispose();
  }

  /// Looks for a new version once a day. On unless you turn it off.
  bool get checks => store.meta('updateCheck') != 'off';
  set checks(bool on) {
    store.setMeta('updateCheck', on ? null : 'off');
    notifyListeners();
    if (on) check();
  }

  /// Downloads new versions in the background and installs them when you
  /// close the app. Off unless you turn it on.
  bool get automatic => store.meta('updateAuto') == 'on';
  set automatic(bool on) {
    store.setMeta('updateAuto', on ? 'on' : null);
    notifyListeners();
    if (on && stage == UpdateStage.available) download();
  }

  /// Hides the bar for this version. A newer one still shows.
  void dismiss() {
    store.setMeta('updateDismissed', release?.version.toString());
    _asked = false;
    notifyListeners();
  }

  /// Shows the bar again for a version you dismissed, after "Check now".
  void undismiss() {
    if (!_dismissed) return;
    store.setMeta('updateDismissed', null);
    notifyListeners();
  }

  bool get _dismissed =>
      release != null &&
      store.meta('updateDismissed') == release!.version.toString();

  /// Whether the bar at the bottom of the app shows.
  bool get showsBar => switch (stage) {
    UpdateStage.none => false,
    UpdateStage.available || UpdateStage.ready => !_dismissed,
    UpdateStage.downloading || UpdateStage.failed => _asked,
    UpdateStage.installing => true,
  };

  /// Asks GitHub for the newest version. Returns it if it's newer than this
  /// copy. A daily check stays quiet if GitHub can't be reached, but with
  /// [now] (from "Check now") the error is passed on to show.
  Future<Release?> check({bool now = false}) async {
    if (!now && !checks) return null;
    try {
      final response = await _http
          .get(
            releasesUrl,
            headers: {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'OpenHabits/$current',
            },
          )
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        throw HttpException('GitHub answered ${response.statusCode}');
      }
      final found = newestRelease(
        jsonDecode(response.body) as List<dynamic>,
        current,
        suffix,
      );
      if (found?.version != release?.version) {
        release = found;
        _downloaded = null;
        stage = found == null ? UpdateStage.none : UpdateStage.available;
        notifyListeners();
      }
      if (found != null && automatic && method != InstallMethod.manual) {
        unawaited(download());
      }
      return found;
    } catch (_) {
      if (now) rethrow;
      return null;
    }
  }

  /// Downloads the new version and checks it matches the one on GitHub.
  /// True once it's ready to install.
  Future<bool> download() {
    if (stage == UpdateStage.ready) return Future.value(true);
    final release = this.release;
    if (release == null || method == InstallMethod.manual) {
      return Future.value(false);
    }
    return _downloading ??= _download(release)
        .whenComplete(() => _downloading = null);
  }

  Future<bool> _download(Release release) async {
    stage = UpdateStage.downloading;
    progress = null;
    error = null;
    notifyListeners();
    try {
      await downloads.create(recursive: true);
      final file = File(
        '${downloads.path}${Platform.pathSeparator}${release.fileName}',
      );
      // One already downloaded (say, before the app was closed) will do.
      if (!await _matches(file, release.sha256)) {
        await _fetch(release.download, file);
        if (!await _matches(file, release.sha256)) {
          await file.delete();
          throw const _UpdateFailed(
            "The download didn't match the one on GitHub, so it wasn't "
            'installed. You can try again in a little while.',
          );
        }
      }
      if (method == InstallMethod.linuxFolder) await _unpack(file);
      _downloaded = file;
      stage = UpdateStage.ready;
      notifyListeners();
      return true;
    } catch (e) {
      stage = UpdateStage.failed;
      error = e is _UpdateFailed
          ? e.message
          : "The update couldn't be downloaded. Check your internet "
                'connection and try again.';
      notifyListeners();
      return false;
    }
  }

  Future<void> _fetch(Uri url, File file) async {
    final request = http.Request('GET', url)
      ..headers['User-Agent'] = 'OpenHabits/$current';
    final response = await _http.send(request);
    if (response.statusCode != 200) {
      throw HttpException('GitHub answered ${response.statusCode}');
    }
    final total = response.contentLength;
    final sink = file.openWrite();
    var received = 0;
    try {
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total != null && total > 0) {
          final next = (received / total * 100).floor() / 100;
          if (next != progress) {
            progress = next;
            notifyListeners();
          }
        }
      }
    } finally {
      await sink.close();
    }
  }

  static Future<bool> _matches(File file, String expected) async {
    if (!await file.exists()) return false;
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString() == expected;
  }

  /// The Linux download, unpacked next to the app so the swap is just a few
  /// renames.
  Directory get _unpacked => Directory('${app.path}/.openhabits-update');

  Future<void> _unpack(File archive) async {
    final into = _unpacked;
    if (await into.exists()) await into.delete(recursive: true);
    await into.create();
    final result = await Process.run('tar', [
      '-xzf',
      archive.path,
      '-C',
      into.path,
    ]);
    if (result.exitCode != 0 ||
        !await File('${into.path}/openhabits').exists()) {
      throw const _UpdateFailed(
        "The update couldn't be unpacked. You can download it from GitHub "
        'instead.',
      );
    }
  }

  /// "Update" in the bar: downloads the new version if it isn't already,
  /// installs it, and opens it again. False if that couldn't be done here,
  /// so the download page should open instead.
  Future<bool> updateNow() async {
    if (method == InstallMethod.manual) return false;
    _asked = true;
    if (!await download()) return true;
    stage = UpdateStage.installing;
    notifyListeners();
    try {
      await install(reopen: true);
    } catch (_) {
      stage = UpdateStage.failed;
      error =
          "The update couldn't be installed. You can download it from GitHub "
          'instead.';
      notifyListeners();
      return true;
    }
    quit();
    return true;
  }

  /// When the app is closing: installs a downloaded update if automatic
  /// updates are on.
  Future<void> installOnExit() async {
    if (!automatic || stage != UpdateStage.ready) return;
    try {
      await install(reopen: false);
    } catch (_) {
      // It's downloaded again next time.
    }
  }

  /// Puts the downloaded version in place. With [reopen], the new version
  /// opens once it's in; either way, the app should quit straight after.
  @visibleForTesting
  Future<void> install({required bool reopen}) async {
    final file = _downloaded;
    if (file == null) return;
    switch (method) {
      case InstallMethod.windowsInstaller:
        // The installer closes this copy if it's still open. /RELAUNCH=1
        // opens the new one afterwards (see openhabits.iss).
        await Process.start(file.path, [
          '/VERYSILENT',
          '/SUPPRESSMSGBOXES',
          '/NORESTART',
          if (reopen) '/RELAUNCH=1',
        ], mode: ProcessStartMode.detached);
      case InstallMethod.linuxFolder:
        swapIn(_unpacked, app);
        await file.delete();
        if (reopen) {
          await Process.start(
            '${app.path}/openhabits',
            const [],
            mode: ProcessStartMode.detached,
          );
        }
      case InstallMethod.manual:
        break;
    }
  }

  /// Leftovers from an earlier update, if a swap was cut short.
  void _cleanUp() {
    for (final name in _oldNames()) {
      _remove('${app.path}/$name');
    }
  }

  Iterable<String> _oldNames() sync* {
    try {
      for (final entry in app.listSync()) {
        final name = entry.path.split(Platform.pathSeparator).last;
        if (name.startsWith('.openhabits-old-')) yield name;
      }
    } on FileSystemException {
      // Can't look in the folder: nothing to tidy.
    }
  }
}

/// Moves everything in [unpacked] into [app], replacing what's there with
/// the same name, then removes [unpacked]. Anything else in [app] is left
/// alone, in case the download was unpacked in a folder with other things
/// in it. On Linux a running app keeps the files it opened, so it can be
/// swapped while it runs.
@visibleForTesting
void swapIn(Directory unpacked, Directory app) {
  for (final entry in unpacked.listSync()) {
    final name = entry.path.split(Platform.pathSeparator).last;
    final target = '${app.path}/$name';
    final old = '${app.path}/.openhabits-old-$name';
    _remove(old);
    if (FileSystemEntity.typeSync(target) != FileSystemEntityType.notFound) {
      _rename(target, old);
    }
    entry.renameSync(target);
    _remove(old);
  }
  unpacked.deleteSync(recursive: true);
}

void _rename(String from, String to) {
  if (FileSystemEntity.isDirectorySync(from)) {
    Directory(from).renameSync(to);
  } else {
    File(from).renameSync(to);
  }
}

void _remove(String path) {
  switch (FileSystemEntity.typeSync(path)) {
    case FileSystemEntityType.notFound:
      return;
    case FileSystemEntityType.directory:
      Directory(path).deleteSync(recursive: true);
    default:
      File(path).deleteSync();
  }
}

class _UpdateFailed implements Exception {
  final String message;
  const _UpdateFailed(this.message);
}
