import SwiftUI
#if canImport(Sparkle)
import Sparkle
#endif

/// Updates for the Mac app downloaded from GitHub or installed with
/// Homebrew, using Sparkle (https://sparkle-project.org). Once a day it
/// looks at deploy/macos/appcast.xml for a newer version and, instead of
/// Sparkle's own window, shows a bar at the bottom of the app (see
/// [UpdateBar]). With "Install Updates Automatically" on, Sparkle downloads
/// new versions in the background and installs them when you quit.
///
/// Sparkle is only added by project-direct.yml, which tool/release_mac.sh
/// builds with. The App Store updates every other copy (iPhone, iPad and
/// the Mac App Store), so those builds don't include any of this: there
/// `supported` is false and the rest does nothing.
@MainActor
@Observable
final class AppUpdates: NSObject {
    /// The newer version that's been found, until it's installed or Sparkle
    /// is done with it.
    private(set) var available: String?

    /// The version you said "Not Now" to, so the bar doesn't come back for
    /// it. A newer one still shows.
    private(set) var dismissed = UserDefaults.standard.string(forKey: "updateDismissed") {
        didSet { UserDefaults.standard.set(dismissed, forKey: "updateDismissed") }
    }

    /// The version to offer in the bar, if there's one you haven't
    /// dismissed.
    var offered: String? { available == dismissed ? nil : available }

    /// True once an automatic download has finished: the update installs
    /// when you quit, or right away with "Restart Now".
    private(set) var ready = false

    /// This copy's version, e.g. "0.4.0".
    let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    func dismiss() { dismissed = available }

    #if canImport(Sparkle)
    static let supported = true

    @ObservationIgnored private var controller: SPUStandardUpdaterController!
    private var updater: SPUUpdater { controller.updater }
    /// Installs a downloaded update and reopens the app, once [ready].
    @ObservationIgnored private var installNow: (() -> Void)?

    /// Looks for a new version once a day. On unless you turn it off.
    var checks = true {
        didSet { updater.automaticallyChecksForUpdates = checks }
    }

    /// Downloads new versions in the background and installs them when
    /// you quit. Off unless you turn it on.
    var installsAutomatically = false {
        didSet { updater.automaticallyDownloadsUpdates = installsAutomatically }
    }

    override init() {
        super.init()
        controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
        checks = updater.automaticallyChecksForUpdates
        installsAutomatically = updater.automaticallyDownloadsUpdates
        // Sparkle's update window has its own "Automatically download and
        // install updates" checkbox, so Settings follows Sparkle's stored
        // values. They're only copied when they differ, so a change made
        // here doesn't come back around.
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.followSparkle() }
        }
    }

    @ObservationIgnored private var defaultsObserver: (any NSObjectProtocol)?

    private func followSparkle() {
        if checks != updater.automaticallyChecksForUpdates { checks = updater.automaticallyChecksForUpdates }
        if installsAutomatically != updater.automaticallyDownloadsUpdates {
            installsAutomatically = updater.automaticallyDownloadsUpdates
        }
    }

    /// Installs a downloaded update and reopens the app. Otherwise opens
    /// Sparkle's window for the update in the bar, which downloads and
    /// installs it, then reopens the app.
    func install() {
        if let installNow { installNow() } else { controller.checkForUpdates(nil) }
    }

    /// Looks now, and says so if you're up to date.
    func checkNow() { controller.checkForUpdates(nil) }
    #else
    static let supported = false
    var checks = false
    var installsAutomatically = false
    func install() {}
    func checkNow() {}
    #endif
}

#if canImport(Sparkle)
// "Gentle reminders": when a daily check finds a new version, Sparkle lets
// the app say so in its own way (the bar) rather than opening a window over
// whatever you're doing.
extension AppUpdates: @preconcurrency SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool { false }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        if !handleShowingUpdate { available = update.displayVersionString }
    }

    // Installed, skipped or put off in Sparkle's window: the bar's job is
    // done, unless a downloaded update is waiting for you to quit.
    func standardUserDriverWillFinishUpdateSession() {
        if !ready { available = nil }
    }
}

// With automatic installs on, Sparkle downloads the update quietly and
// installs it when you quit. Taking it over here lets the bar say it's ready
// and offer "Restart Now", instead of Sparkle asking in a window.
extension AppUpdates: @preconcurrency SPUUpdaterDelegate {
    func updater(
        _ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
        immediateInstallationBlock immediateInstallHandler: @escaping () -> Void
    ) -> Bool {
        available = item.displayVersionString
        installNow = immediateInstallHandler
        ready = true
        return true
    }
}
#endif

/// A small bar floating at the bottom of the window when a new version is
/// out, with "Not Now" and "Update".
struct UpdateBar: View {
    @Environment(AppUpdates.self) private var updates

    var body: some View {
        Group {
            if let version = updates.offered {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.tint)
                    Text(updates.ready
                         ? "OpenHabits \(version) is ready. It'll install the next time you quit OpenHabits."
                         : "OpenHabits \(version) is out. Update whenever you're ready.")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Not Now") { updates.dismiss() }
                    Button(updates.ready ? "Restart Now" : "Update") { updates.install() }
                        .buttonStyle(.glassProminent)
                }
                .padding(.leading, 16)
                .padding(.trailing, 10)
                .padding(.vertical, 10)
                .frame(maxWidth: 560)
                .glassEffect(in: .capsule)
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.smooth, value: updates.offered)
    }
}

/// The Updates section of Settings, only in copies that update themselves.
struct UpdatesSection: View {
    @Environment(AppUpdates.self) private var updates

    var body: some View {
        @Bindable var updates = updates
        if AppUpdates.supported {
            Section {
                Toggle("Check for Updates", systemImage: "arrow.triangle.2.circlepath", isOn: $updates.checks)
                Toggle("Install Updates Automatically", systemImage: "arrow.down.circle", isOn: $updates.installsAutomatically)
                    .disabled(!updates.checks)
                Button("Check Now", systemImage: "magnifyingglass") { updates.checkNow() }
            } header: {
                Text("Updates")
            } footer: {
                Text("You're on version \(updates.currentVersion). Once a day, OpenHabits asks GitHub whether there's a newer version. Nothing about you or your habits is sent. If you turn on automatic installs, new versions download in the background and install the next time you quit OpenHabits.")
            }
        }
    }
}
