import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'commands.dart';
import 'data/local_store.dart';
import 'data/repo.dart';

export 'commands.dart' show commandHelp, sortKeys;

/// `openhabits` commands, for scripts and AI agents on this computer. The
/// command is the app itself, so it uses the same data the app does. What
/// each command does is in commands.dart. Matches CommandLineTool.swift.

/// Runs the command in [args] and returns the exit status, or null if the
/// app was started normally and should open its window. Only a plain word
/// counts as a command, since desktops can pass their own options starting
/// with "-".
Future<int?> runCommand(List<String> args) async {
  if (args.isEmpty) return null;
  final command = args.first;
  if (command.startsWith('-') && command != '--help') return null;
  if (command == 'help' || command == '--help') {
    stdout.write(commandHelp);
    return 0;
  }
  if (!_commands.contains(command)) {
    stderr.write("“$command” isn't an OpenHabits command.\n\n$commandHelp");
    return 2;
  }
  try {
    final path = '${(await getApplicationSupportDirectory()).path}/data.sqlite';
    if (!File(path).existsSync()) {
      stderr.writeln(
        "OpenHabits hasn't been opened on this computer yet, so there's no "
        'data to use. Open the app once to set it up.',
      );
      return 1;
    }
    // Its own device id, so its edits never tie with the app's. The app
    // picks the changes up within a couple of seconds and syncs them.
    final repo = Repo(LocalStore.open(path, separateDevice: true));
    final outcome = runCommandOn(args, repo);
    stdout.write(outcome.output);
    stderr.write(outcome.error);
    return outcome.status;
  } catch (e) {
    stderr.writeln(
      "Couldn't open your OpenHabits data: $e. If the app is busy syncing, "
      'try again in a moment.',
    );
    return 1;
  }
}

const _commands = {
  'summary',
  'check',
  'uncheck',
  'day-off',
  'add-habit',
  'edit-habit',
  'archive-habit',
  'add-task',
  'edit-task',
  'done-task',
  'reopen-task',
  'delete-task',
  'add-scorecard',
  'review',
};
