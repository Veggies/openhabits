import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'data/local_store.dart';
import 'data/repo.dart';
import 'data/summary.dart';

/// `openhabits` commands, for scripts and AI agents on this computer. The
/// command is the app itself, so it reads the same data the app does.
/// Nothing here changes your data. Matches CommandLineTool.swift.
const commandHelp =
    "OpenHabits, from the command line. Everything is read from this "
    "computer's copy of your data, which stays in sync with your server, and "
    'nothing is changed.\n'
    '\n'
    'Commands:\n'
    '  openhabits summary   Everything worth looking over, as JSON: each habit '
    "with its plan, streak, recent days and how it's going, plus the "
    'scorecard, weekly reviews, focus sessions, rewards and tasks.\n'
    '  openhabits help      This help.\n';

/// Runs the command in [args] and returns the exit status, or null if the
/// app was started normally and should open its window. Only a plain word
/// counts as a command, since desktops can pass their own options starting
/// with "-".
Future<int?> runCommand(List<String> args) async {
  if (args.isEmpty) return null;
  final command = args.first;
  if (command.startsWith('-') && command != '--help') return null;
  switch (command) {
    case 'help' || '--help':
      stdout.write(commandHelp);
      return 0;
    case 'summary':
      final path =
          '${(await getApplicationSupportDirectory()).path}/data.sqlite';
      if (!File(path).existsSync()) {
        stderr.writeln(
          "There's nothing to show yet, because OpenHabits hasn't been opened "
          'on this computer. Open the app once to set it up.',
        );
        return 1;
      }
      try {
        final repo = Repo(LocalStore.open(path));
        stdout.writeln(
          const JsonEncoder.withIndent('  ').convert(sortKeys(summary(repo))),
        );
        return 0;
      } catch (e) {
        stderr.writeln(
          "Couldn't read your OpenHabits data: $e. If the app is busy "
          'syncing, try again in a moment.',
        );
        return 1;
      }
    default:
      stderr.write("“$command” isn't an OpenHabits command.\n\n$commandHelp");
      return 2;
  }
}

/// Keys in alphabetical order at every level, as the Mac app prints them,
/// so both print the same text.
Object? sortKeys(Object? v) => switch (v) {
  Map() => {
    for (final k in (v.keys.cast<String>().toList()..sort())) k: sortKeys(v[k]),
  },
  List() => [for (final e in v) sortKeys(e)],
  _ => v,
};
