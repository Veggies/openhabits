#if os(macOS)
import Foundation
import HabitsCore

/// `openhabits` commands, for scripts and AI agents on this Mac. The
/// command is the app's own program, so it uses the same data the app
/// does, from inside the app's sandbox folder. What each command does is
/// in HabitsCore's Commands.swift, shared with the tests.
enum CommandLineTool {
    /// Runs the command in `args` and returns the exit status, or nil if
    /// the app was started normally and should open its window. macOS
    /// passes its own options starting with "-" when it opens the app, so
    /// only a plain word counts as a command.
    static func run(_ args: [String]) -> Int32? {
        guard let command = args.first, !command.hasPrefix("-") || command == "--help" else { return nil }
        if command == "help" || command == "--help" {
            print(Commands.help, terminator: "")
            return 0
        }
        guard Commands.names.contains(command) else {
            fail("“\(command)” isn't an OpenHabits command.\n\n\(Commands.help)")
            return 2
        }
        return MainActor.assumeIsolated { runOnData(args) }
    }

    @MainActor
    private static func runOnData(_ args: [String]) -> Int32 {
        let path = AppModel.dataPath
        guard FileManager.default.fileExists(atPath: path) else {
            fail("OpenHabits hasn't been opened on this Mac yet, so there's no data to use. Open the app once to set it up.")
            return 1
        }
        do {
            // Its own device id, so its edits never tie with the app's. The
            // app picks the changes up within a couple of seconds and syncs
            // them.
            let repo = Repo(store: try LocalStore(path: path, separateDevice: true))
            let outcome = Commands.run(args, repo: repo)
            if !outcome.output.isEmpty { print(outcome.output, terminator: "") }
            if !outcome.error.isEmpty { fail(outcome.error) }
            return outcome.status
        } catch {
            fail("Couldn't open your OpenHabits data: \(error.localizedDescription). If the app is busy syncing, try again in a moment.")
            return 1
        }
    }

    private static func fail(_ message: String) {
        FileHandle.standardError.write(Data((message.hasSuffix("\n") ? message : message + "\n").utf8))
    }
}
#endif
