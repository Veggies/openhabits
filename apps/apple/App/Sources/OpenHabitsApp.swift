import HabitsCore
import SwiftUI

/// Starts the app, or on the Mac answers a command such as
/// `openhabits summary` and quits without opening a window (see
/// CommandLineTool.swift).
@main
enum Launcher {
    static func main() {
        #if os(macOS)
        if let status = CommandLineTool.run(Array(CommandLine.arguments.dropFirst())) {
            exit(status)
        }
        #endif
        OpenHabitsApp.main()
    }
}

struct OpenHabitsApp: App {
    @State private var app = AppModel()
    /// Started with the app, so the daily check for a new version runs
    /// even before a window opens.
    @State private var updates = AppUpdates()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .environment(updates)
                .tint(app.accentName == "system" ? nil : app.accent)
                .onOpenURL { app.open($0) }
        }
        #if os(macOS)
        .defaultSize(width: 1080, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Habit") { app.newHabitRequested = true }
                    .keyboardShortcut("n")
            }
            #if canImport(Sparkle)
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updates.checkNow() }
            }
            #endif
        }
        #endif

        #if os(macOS)
        MenuBarExtra {
            FocusMenu()
                .environment(app)
                .tint(app.accentName == "system" ? nil : app.accent)
        } label: {
            MenuBarFocusLabel().environment(app)
        }
        .menuBarExtraStyle(.window)

        Settings {
            NavigationStack { SettingsView() }
                .frame(width: 560, height: 680)
                .environment(app)
                .environment(updates)
                .tint(app.accentName == "system" ? nil : app.accent)
        }
        #endif
    }
}

/// The screens in the main navigation.
enum AppTab: Hashable {
    case habits, tasks, progress, reflect, focus, settings
}

/// Everything the screens share: the data, sync, the focus timer, and a few
/// bits of navigation state that menus and links can change.
@MainActor
@Observable
final class AppModel {
    let store: LocalStore
    let repo: Repo
    let sync: SyncEngine
    let focus: FocusTimer
    let reminders: Reminders

    var tab: AppTab = .habits
    /// The task you just ticked off, while its "completed" message shows.
    var finishedNotice: FinishedNotice?
    /// The line under the habit you just ticked off (see Celebrations.swift).
    var cheer: CheerNote?
    /// Confetti for a big moment, while it falls.
    var confetti: ConfettiBurst?
    /// A habit you've just added, welcomed until you first tick it.
    var welcomeHabit: String?
    /// Whether the last tick was a big moment, for a stronger haptic.
    var lastTickWasBig = false
    /// Tasks just ticked off, crossed out for a moment before they move to
    /// Finished.
    var crossingTasks: Set<String> = []
    #if os(macOS)
    /// The Mac window's tab, and the habit shown in Today's preview panel.
    var macTab: MacTab = .today
    var previewHabit: String?
    /// Whether the menu bar panel is open (see MenuBarFocusLabel).
    var menuBarPanelOpen = false
    /// The habit and day under the pointer, so a right-click menu can offer
    /// that day off. A row's own menu wins over one on a single circle, so
    /// the row's menu does it instead.
    var pointedDay: (habitId: String, day: Date)?
    #endif

    /// The app's accent colour: "system" follows the device (your accent
    /// colour on a Mac, blue on iPhone). Kept per device.
    var accentName = UserDefaults.standard.string(forKey: "accent") ?? "system" {
        didSet { UserDefaults.standard.set(accentName, forKey: "accent") }
    }

    var accent: Color { accentChoices.first { $0.name == accentName }?.color ?? .accentColor }

    /// Light, dark, or "system" to follow the device. Kept per device.
    /// (`-appearance light` at launch also works, handy for screenshots.)
    var appearance = UserDefaults.standard.string(forKey: "appearance") ?? "system" {
        didSet {
            UserDefaults.standard.set(appearance, forKey: "appearance")
            applyAppearance()
        }
    }

    /// Set on the windows rather than with SwiftUI's preferredColorScheme,
    /// which doesn't always switch back when "System" is chosen again.
    func applyAppearance() {
        #if os(macOS)
        NSApp?.appearance = switch appearance {
        case "light": NSAppearance(named: .aqua)
        case "dark": NSAppearance(named: .darkAqua)
        default: nil
        }
        #else
        let style: UIUserInterfaceStyle = switch appearance {
        case "light": .light
        case "dark": .dark
        default: .unspecified
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.overrideUserInterfaceStyle = style }
        }
        #endif
    }
    /// Set by the New Habit menu command (⌘N).
    var newHabitRequested = false
    /// Shows the setup wizard again, from Settings.
    var replayingSetup = false
    /// A pairing link opened from a QR code, waiting to be used.
    var pendingPairing: Pairing?

    var onboarded: Bool {
        get { store.meta("onboarded") != nil }
        set { store.setMeta("onboarded", newValue ? "1" : nil) }
    }

    /// The app's own database. On the Mac it's inside the app's sandbox
    /// folder, which `openhabits` commands share since they're the same app.
    static var dataPath: String { URL.applicationSupportDirectory.appending(path: "data.sqlite").path }

    init() {
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var path = Self.dataPath
        #if DEBUG
        // -sampleData uses its own database, made fresh each launch, so
        // sample habits never mix with real ones (e.g. for screenshots).
        if UserDefaults.standard.bool(forKey: "sampleData") {
            path = folder.appending(path: "sample.sqlite").path
            try? FileManager.default.removeItem(atPath: path)
        }
        #endif
        let store: LocalStore
        do {
            store = try LocalStore(path: path)
        } catch {
            // Never expected; keep the app usable rather than crashing.
            store = try! LocalStore()
        }
        self.store = store
        repo = Repo(store: store)
        sync = SyncEngine(store: store, deviceName: Self.deviceName)
        focus = FocusTimer(repo: repo)
        reminders = Reminders(repo: repo)
        store.onChange = { [weak reminders] in reminders?.refreshSoon() }
        // Picks up changes an `openhabits` command made to the database, so
        // they show here and sync, and moves "Today" on when a new day
        // starts.
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak store, weak repo] _ in
            MainActor.assumeIsolated {
                _ = store?.reloadIfChangedElsewhere()
                repo?.checkNewDay()
            }
        }
        reminders.refreshSoon()
        #if DEBUG
        applyDebugLaunchOptions()
        #endif
        sync.start()
    }

    private static var deviceName: String {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #else
        Host.current().localizedName ?? "Mac"
        #endif
    }

    /// Starts a pomodoro for a habit and shows the timer.
    func focus(on habit: Habit) {
        if focus.running || focus.paused {
            focus.habitId = habit.id
            focus.show(focus.phase)
        } else {
            focus.select(.focus)
            focus.habitId = habit.id
            focus.start()
        }
        #if os(macOS)
        macTab = .focus
        #else
        tab = .focus
        #endif
    }

    /// Handles `openhabits://pair?…` links, e.g. from scanning a pairing QR code
    /// with the Camera app.
    func open(_ url: URL) {
        if let pairing = Pairing(payload: url.absoluteString) { pendingPairing = pairing }
    }
}
