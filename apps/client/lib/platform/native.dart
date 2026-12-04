import 'dart:async';
import 'dart:ffi' hide Size;
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:sqlite3/common.dart';
import 'package:sqlite3/sqlite3.dart';

/// The app's database: the file at [path] (in the app's data folder).
Future<CommonDatabase> openAppDatabase(String? path) async =>
    sqlite3.open(path!);

CommonDatabase openDatabaseFile(String path) => sqlite3.open(path);

CommonDatabase openMemoryDatabase() => sqlite3.openInMemory();

/// Accepts normal, valid certificates as usual, plus a server's own
/// certificate when [trusts] accepts its SHA-256 fingerprint ([der] is the
/// certificate, for working the fingerprint out).
http.Client serverHttpClient(
  bool Function(String host, List<int> der) trusts,
) => IOClient(
  HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..badCertificateCallback = (cert, host, port) => trusts(host, cert.der),
);

String? sameOriginServer() => null;

Future<bool> claimThisWindow() async => true;

/// The soft tick, made by tool/make_tick_sound.py (the same file as the
/// Apple app). Played with what the system already has, so there's nothing
/// extra to install: Windows' own PlaySound, and on Linux whichever of
/// PipeWire, PulseAudio or ALSA's players is there. Elsewhere (and in tests)
/// it stays quiet.
void playTickSound() => _TickSound.play();

abstract final class _TickSound {
  static final String _path = [
    File(Platform.resolvedExecutable).parent.path,
    'data',
    'flutter_assets',
    'assets',
    'sounds',
    'tick.wav',
  ].join(Platform.pathSeparator);

  static String? _linuxPlayer;
  static bool _unavailable = false;

  static void play() {
    if (_unavailable) return;
    try {
      if (Platform.isWindows) {
        _playWindows();
      } else if (Platform.isLinux) {
        unawaited(_playLinux());
      }
    } catch (_) {
      _unavailable = true;
    }
  }

  static int Function(Pointer<Utf16>, int, int)? _playSound;

  static void _playWindows() {
    _playSound ??= DynamicLibrary.open('winmm.dll')
        .lookupFunction<
          Int32 Function(Pointer<Utf16>, IntPtr, Uint32),
          int Function(Pointer<Utf16>, int, int)
        >('PlaySoundW');
    const sndAsync = 0x0001, sndNoDefault = 0x0002, sndFilename = 0x00020000;
    final path = _path.toNativeUtf16();
    try {
      _playSound!(path, 0, sndAsync | sndNoDefault | sndFilename);
    } finally {
      // PlaySound has read the name by the time it returns.
      calloc.free(path);
    }
  }

  static Future<void> _playLinux() async {
    for (final player in [?_linuxPlayer, 'pw-play', 'paplay', 'aplay']) {
      try {
        final args = player == 'aplay' ? ['-q', _path] : [_path];
        final process = await Process.start(player, args);
        unawaited(process.stdout.drain<void>());
        unawaited(process.stderr.drain<void>());
        // Remembered only once it has actually played, so a player that's
        // installed but can't play (no sound server) gives way to the next.
        if (await process.exitCode == 0) {
          _linuxPlayer = player;
          return;
        }
      } on ProcessException {
        // Not installed: try the next one.
      }
      if (player == _linuxPlayer) _linuxPlayer = null;
    }
    _unavailable = true;
  }
}
