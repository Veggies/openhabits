import Foundation

/// What a check-in means, said back to you right after you tick a habit off
/// today: a short line under the habit. Each one is a "vote" for the person
/// you want to be. (The Flutter app has the same lines in cheer.dart.)
public enum Cheer {
    /// Streaks that get a bigger celebration.
    public static func isMilestone(_ streak: Int) -> Bool { [7, 30, 100, 365].contains(streak) }

    /// Said once every habit due today is done.
    public static let dayComplete = "You did every habit due today. That's a really good day."

    /// The line under a habit just after you tick it off today. `streak`
    /// includes today; `missedBefore` is whether you'd missed it the time
    /// before (see `Habit.missedLastTime`), checked before ticking.
    public static func line(for h: Habit, streak: Int, missedBefore: Bool) -> String {
        let identity = tidyIdentity(h.plan.identity)
        if h.isQuit {
            if missedBefore { return "Yesterday wasn't clear, but today is. That's the part that counts." }
            if streak <= 1 { return "Your first clear day. Every streak starts with this one." }
            if isMilestone(streak) { return "\(streak) clear days in a row. That's who you are now." }
            return "\(streak) clear days in a row. Keep going."
        }
        if missedBefore {
            return "You missed last time, but you didn't miss twice in a row. That's the part that counts."
        }
        if streak <= 1 { return "Day one is done. Every streak starts with this one." }
        if streak == 7 {
            return identity.isEmpty
                ? "A whole week in a row. That's a real habit taking shape."
                : "A whole week in a row. You really are \(identity) now."
        }
        if isMilestone(streak) { return "\(streak) days in a row. That's who you are now." }
        return identity.isEmpty
            ? "\(streak) days in a row. Nice work."
            : "\(streak) days in a row. That's one more vote for being \(identity)."
    }

    /// The note under a habit you've just added.
    public static func welcome(for h: Habit) -> String {
        let identity = tidyIdentity(h.plan.identity)
        let small = h.isQuit ? "" : h.plan.twoMinute.trimmingCharacters(in: .whitespacesAndNewlines)
        var text = identity.isEmpty
            ? "Your new habit is ready."
            : "That's your first vote for being \(identity)."
        if !small.isEmpty {
            text += " Keep it tiny to start: \(lowerFirst(dropFullStop(small)))."
        } else if identity.isEmpty {
            text += " Tick it off today to start your streak."
        }
        return text
    }

    /// "I am a reader." → "a reader", so it reads well inside a sentence.
    static func tidyIdentity(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["I am ", "I'm ", "I’m "] where t.lowercased().hasPrefix(prefix.lowercased()) {
            t = String(t.dropFirst(prefix.count))
            break
        }
        return dropFullStop(t)
    }

    private static func dropFullStop(_ s: String) -> String {
        s.hasSuffix(".") ? String(s.dropLast()) : s
    }

    private static func lowerFirst(_ s: String) -> String {
        guard let first = s.first else { return s }
        // Leave words like "I" and names in capitals alone.
        let second = s.dropFirst().first
        if first == "I", second == nil || second == " " { return s }
        return first.lowercased() + s.dropFirst()
    }
}
