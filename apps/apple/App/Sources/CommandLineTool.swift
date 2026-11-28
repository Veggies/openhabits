#if os(macOS)
import Foundation
import HabitsCore

/// `openhabits` commands, for scripts and AI agents on this Mac. The
/// command is the app's own program, so it reads the same data the app
/// does, from inside the app's sandbox folder. Nothing here changes your
/// data.
enum CommandLineTool {
    static let help = """
        OpenHabits, from the command line. Everything is read from this Mac's \
        copy of your data, which stays in sync with your server, and nothing \
        is changed.

        Commands:
          openhabits summary   Everything worth looking over, as JSON: each habit with \
        its plan, streak, recent days and how it's going, plus the scorecard, weekly \
        reviews, focus sessions, rewards and tasks.
          openhabits help      This help.

        """

    /// Runs the command in `args` and returns the exit status, or nil if
    /// the app was started normally and should open its window. macOS
    /// passes its own options starting with "-" when it opens the app, so
    /// only a plain word counts as a command.
    static func run(_ args: [String]) -> Int32? {
        guard let command = args.first, !command.hasPrefix("-") || command == "--help" else { return nil }
        switch command {
        case "help", "--help":
            print(help, terminator: "")
            return 0
        case "summary":
            return MainActor.assumeIsolated { summary() }
        default:
            FileHandle.standardError.write(Data("“\(command)” isn't an OpenHabits command.\n\n\(help)".utf8))
            return 2
        }
    }

    @MainActor
    private static func summary() -> Int32 {
        let path = AppModel.dataPath
        guard FileManager.default.fileExists(atPath: path) else {
            fail("There's nothing to show yet, because OpenHabits hasn't been opened on this Mac. Open the app once to set it up.")
            return 1
        }
        do {
            let repo = Repo(store: try LocalStore(path: path))
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            print(String(decoding: try encoder.encode(repo.summary), as: UTF8.self))
            return 0
        } catch {
            fail("Couldn't read your OpenHabits data: \(error.localizedDescription). If the app is busy syncing, try again in a moment.")
            return 1
        }
    }

    private static func fail(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }
}
#endif
