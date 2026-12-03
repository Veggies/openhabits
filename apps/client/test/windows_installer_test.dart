import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:client/data/reminders.dart';

/// The Windows installer gives the Start Menu shortcut the same IDs that
/// reminders use. If they drift apart, Windows can't link reminders to the
/// installed app, and they show up with the wrong name or not at all.
void main() {
  final script = File('windows/installer/openhabits.iss').readAsStringSync();

  String define(String name) {
    final match = RegExp(
      '^#define $name "([^"]*)"',
      multiLine: true,
    ).firstMatch(script);
    expect(match, isNotNull, reason: 'openhabits.iss should define $name');
    return match!.group(1)!;
  }

  test('the installer uses the same notification ID as reminders', () {
    expect(define('AppUserModelId'), Reminders.windowsAppUserModelId);
  });

  test('the installer uses the same notification COM ID as reminders', () {
    expect(define('ToastGuid'), Reminders.windowsToastGuid);
  });

  test('the Start Menu shortcut carries both IDs', () {
    final shortcut = script
        .split('\n')
        .firstWhere((line) => line.startsWith(r'Name: "{autoprograms}'));
    expect(shortcut, contains('AppUserModelID: "{#AppUserModelId}"'));
    expect(
      shortcut,
      contains('AppUserModelToastActivatorCLSID: "{#ToastGuid}"'),
    );
  });

  test('the installer opens the app again after an update from the app', () {
    final relaunch = script
        .split('\n')
        .firstWhere((line) => line.contains('Check: Relaunching'));
    expect(relaunch, contains(r'Filename: "{app}\openhabits.exe"'));
    expect(relaunch, isNot(contains('skipifsilent')));
    expect(script, contains("ExpandConstant('{param:relaunch|0}') = '1'"));
    // The updater asks for it the same way.
    expect(
      File('lib/data/updater.dart').readAsStringSync(),
      contains("'/RELAUNCH=1'"),
    );
  });
}
