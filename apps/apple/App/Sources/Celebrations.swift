import AVFoundation
import HabitsCore
import SwiftUI

// The small rewards for ticking things off: a squish and a burst of colour,
// a soft tick, a line about who you're becoming, and confetti for the big
// moments (a streak milestone, or every habit done for the day). Undoing is
// always quiet. With Reduce Motion on you keep the fill, the words, the
// sound and the haptics, but not the bounces, bursts or confetti.

/// The soft tick you hear when you tick off a habit or finish a task. It's
/// made by tool/make_tick_sound.py. On iPhone it follows the silent switch
/// and mixes with whatever else is playing.
@MainActor
enum TickSound {
    /// Settings → Sound. On unless you turn it off.
    static let settingKey = "tickSound"

    private static let player: AVAudioPlayer? = {
        guard let url = Bundle.main.url(forResource: "tick", withExtension: "wav") else { return nil }
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        #endif
        let player = try? AVAudioPlayer(contentsOf: url)
        player?.volume = 0.6
        player?.prepareToPlay()
        return player
    }()

    static func play() {
        guard UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true, let player else { return }
        player.currentTime = 0
        player.play()
    }
}

extension SensoryFeedback {
    /// An ordinary tick: a medium tap for a habit, a light one for a task.
    /// On a Mac, only a Force Touch trackpad can tap back.
    static func tick(light: Bool = false) -> SensoryFeedback {
        #if os(macOS)
        .alignment
        #else
        .impact(weight: light ? .light : .medium)
        #endif
    }

    /// A streak milestone, the last habit of the day, a cleared task list,
    /// or a new habit.
    static var bigMoment: SensoryFeedback {
        #if os(macOS)
        .levelChange
        #else
        .success
        #endif
    }
}

/// The line under a habit just after you tick it off.
struct CheerNote: Equatable {
    let id = UUID()
    let habitId: String
    let text: String
}

/// A shower of confetti across the window. The pieces are thrown once,
/// here, so redrawing the screen doesn't throw them again.
struct ConfettiBurst: Equatable {
    let id = UUID()
    let start = Date()
    /// The whole day done (more pieces, from higher up) rather than a
    /// streak milestone.
    let big: Bool
    let pieces: [Piece]

    struct Piece {
        let dx: Double, vx: Double, vy: Double, spin: Double, turn: Double
        let w: Double, h: Double, round: Bool, color: Color
    }

    init(colors: [Color], big: Bool) {
        self.big = big
        pieces = (0..<(big ? 110 : 55)).map { _ in
            Piece(
                dx: .random(in: -40...40), vx: .random(in: -320...320), vy: .random(in: -620 ... -180),
                spin: .random(in: 0...6), turn: .random(in: -8...8),
                w: .random(in: 5...9), h: .random(in: 8...13), round: .random(in: 0...1) < 0.3,
                color: colors.randomElement() ?? .yellow)
        }
    }

    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

extension AppModel {
    /// Call right after ticking a habit off for today. `missedBefore` is
    /// whether you'd missed it last time, checked before the tick.
    func celebrateHabit(_ habit: Habit, missedBefore: Bool) {
        let streak = habit.isQuit ? repo.daysClean(habit) : repo.streak(habit)
        let progress = repo.todayProgress()
        let dayDone = progress.total > 0 && progress.done == progress.total
        let milestone = Cheer.isMilestone(streak)
        lastTickWasBig = dayDone || milestone
        if welcomeHabit == habit.id { welcomeHabit = nil }
        TickSound.play()
        let note = CheerNote(habitId: habit.id, text: Cheer.line(for: habit, streak: streak, missedBefore: missedBefore))
        withAnimation(.smooth) { cheer = note }
        if dayDone {
            confetti = ConfettiBurst(colors: repo.habits.map(\.tint) + [.yellow], big: true)
        } else if milestone {
            confetti = ConfettiBurst(colors: [habit.tint, .yellow, habit.tint], big: false)
        }
        Task {
            try? await Task.sleep(for: .seconds(4.5))
            if cheer?.id == note.id { withAnimation(.smooth) { cheer = nil } }
        }
    }

    /// The line under a habit: what ticking it off just meant, or a
    /// welcome if you've just added it.
    func note(for habit: Habit) -> String? {
        if let cheer, cheer.habitId == habit.id { return cheer.text }
        if welcomeHabit == habit.id { return Cheer.welcome(for: habit) }
        return nil
    }

    /// Unticking today takes the habit's note away, quietly.
    func uncelebrate(_ habitId: String) {
        if cheer?.habitId == habitId { withAnimation(.smooth) { cheer = nil } }
    }

    /// Ticks a task off: the circle fills and a line crosses out the title,
    /// then, after a moment to see it, the task moves to Finished.
    func finishTask(_ task: TaskItem, reduceMotion: Bool) {
        guard !task.done, !crossingTasks.contains(task.id) else { return }
        // Tasks already being crossed out count as finished, so ticking
        // two quickly still makes the second one the last of the day.
        let open = repo.tasks(in: .today).filter { !crossingTasks.contains($0.id) }
        let wasToday = open.contains { $0.id == task.id }
        lastTickWasBig = wasToday && open.count == 1
        TickSound.play()
        withAnimation(.easeOut(duration: 0.35)) { _ = crossingTasks.insert(task.id) }
        Task {
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 150 : 700))
            // Deleted, or ticked off elsewhere, in the meantime: just stop
            // crossing it out.
            guard let current = repo.tasks.first(where: { $0.id == task.id }), !current.done else {
                withAnimation { _ = crossingTasks.remove(task.id) }
                return
            }
            withAnimation {
                repo.setTaskDone(task.id, true)
                crossingTasks.remove(task.id)
                finishedNotice = FinishedNotice(task: current)
            }
            // Only when this task was one of today's and nothing is left.
            // (A Today task still being crossed out isn't done yet, so it
            // keeps Today from looking empty until it's saved too.)
            if wasToday && repo.tasks(in: .today).isEmpty {
                confetti = ConfettiBurst(colors: [.green, .yellow, .blue, .pink], big: false)
            }
        }
    }
}

/// A ring of colour and a few dots that fly out from a circle you've just
/// filled. Put it in an overlay; it draws nothing at rest.
struct Burst: View {
    /// Changes each time it should play.
    let trigger: Int
    let color: Color
    /// The size of the circle it comes out of.
    let size: CGFloat
    var big = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !reduceMotion {
            let count = big ? 14 : 10
            Color.clear
                .keyframeAnimator(initialValue: 0.0, trigger: trigger) { _, p in
                    // Hidden before it starts and once it's finished.
                    let showing = p > 0 && p < 1
                    ZStack {
                        Circle()
                            .stroke(color, lineWidth: 2)
                            .frame(width: size, height: size)
                            .scaleEffect(0.8 + 1.4 * p)
                            .opacity(showing ? 0.9 * (1 - p) : 0)
                        ForEach(0..<count, id: \.self) { i in
                            let angle = Double(i) / Double(count) * 2 * .pi + (i.isMultiple(of: 2) ? 0.12 : -0.1)
                            let reach = size * (big ? 1.5 : 1.1) * (i.isMultiple(of: 2) ? 1 : 0.8)
                            let dot: CGFloat = i.isMultiple(of: 2) ? 6 : 4
                            Circle()
                                .fill(color)
                                .frame(width: dot, height: dot)
                                .scaleEffect(1 - 0.7 * p)
                                .offset(x: cos(angle) * reach * p, y: sin(angle) * reach * p)
                                .opacity(showing ? 1 - p * p : 0)
                        }
                    }
                } keyframes: { _ in
                    // Back to the start first: the animator keeps the value
                    // the last burst ended on.
                    MoveKeyframe(0)
                    CubicKeyframe(1, duration: 0.6)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

extension View {
    /// Squishes as you press and springs back a little too far as it
    /// fills, each time `trigger` changes.
    func pop(_ trigger: Int) -> some View { modifier(Pop(trigger: trigger)) }
}

private struct Pop: ViewModifier {
    let trigger: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.keyframeAnimator(initialValue: 1.0, trigger: trigger) { view, scale in
                view.scaleEffect(scale)
            } keyframes: { _ in
                CubicKeyframe(0.8, duration: 0.1)
                SpringKeyframe(1.22, duration: 0.16, spring: .snappy)
                SpringKeyframe(1.0, duration: 0.3, spring: .bouncy)
            }
        }
    }
}

/// A soft ring that breathes around today's circle on a habit you've just
/// added, until you tick it for the first time.
struct InviteRing: View {
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            Circle().stroke(color.opacity(0.5), lineWidth: 2).padding(-5)
        } else {
            Circle()
                .stroke(color, lineWidth: 2)
                .padding(-5)
                .phaseAnimator([false, true]) { ring, on in
                    ring.scaleEffect(on ? 1.06 : 0.86).opacity(on ? 0.75 : 0)
                } animation: { _ in .easeInOut(duration: 0.85) }
                .allowsHitTesting(false)
        }
    }
}

/// How many of today's habits are done, as a ring that fills up.
struct TodayRing: View {
    let done: Int
    let total: Int
    var size: CGFloat = 44
    var showsCount = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let fraction = total == 0 ? 0 : Double(done) / Double(total)
        let line = size * 0.12
        ZStack {
            Circle().stroke(.quaternary, lineWidth: line)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(.green, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if showsCount {
                Text("\(done)/\(total)")
                    .font(.system(size: size * 0.28, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(done)))
            }
        }
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : .spring(response: 0.6, dampingFraction: 0.6), value: done)
        .accessibilityElement()
        .accessibilityLabel("\(done) of \(total) habits done today")
    }
}

/// Confetti over the whole window, when a burst is set. Doesn't block taps.
struct ConfettiOverlay: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let burst = app.confetti, !reduceMotion {
                ConfettiCanvas(burst: burst)
                    .id(burst.id)
                    .task(id: burst.id) {
                        try? await Task.sleep(for: .seconds(2.6))
                        if app.confetti?.id == burst.id { app.confetti = nil }
                    }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct ConfettiCanvas: View {
    let burst: ConfettiBurst

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { ctx, size in
                let t = timeline.date.timeIntervalSince(burst.start)
                let fade = max(0, 1 - pow(t / 2.4, 2))
                let origin = CGPoint(x: size.width / 2, y: size.height * (burst.big ? 0.2 : 0.3))
                // Thrown up and out, slowed by the air, then pulled down.
                let drag = (1 - exp(-1.6 * t)) / 1.6
                for p in burst.pieces {
                    let x = origin.x + p.dx + p.vx * drag
                    let y = origin.y + p.vy * drag + 250 * t * t
                    var piece = ctx
                    piece.opacity = fade
                    piece.translateBy(x: x, y: y)
                    piece.rotate(by: .radians(p.spin + p.turn * t))
                    let rect = CGRect(x: -p.w / 2, y: -p.h / 2, width: p.w, height: max(1, p.h * abs(cos(p.turn * t * 2))))
                    piece.fill(p.round ? Path(ellipseIn: rect) : Path(rect), with: .color(p.color))
                }
            }
        }
    }
}
