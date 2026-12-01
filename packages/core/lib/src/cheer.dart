import 'models.dart';

/// What a check-in means, said back to you right after you tick a habit off
/// today: a short line under the habit. Each one is a "vote" for the person
/// you want to be. (The Apple app has the same lines in Cheer.swift.)
abstract final class Cheer {
  /// Streaks that get a bigger celebration.
  static bool isMilestone(int streak) =>
      const {7, 30, 100, 365}.contains(streak);

  /// Said once every habit due today is done.
  static const dayComplete =
      "You did every habit due today. That's a really good day.";

  /// The line under a habit just after you tick it off today. [streak]
  /// includes today; [missedBefore] is whether you'd missed it the time
  /// before (see [Habit.missedLastTime]), checked before ticking.
  static String line(
    Habit h, {
    required int streak,
    required bool missedBefore,
  }) {
    final identity = tidyIdentity(h.plan.identity);
    if (h.isQuit) {
      if (missedBefore) {
        return "Yesterday wasn't clear, but today is. That's the part that counts.";
      }
      if (streak <= 1) {
        return 'Your first clear day. Every streak starts with this one.';
      }
      if (isMilestone(streak)) {
        return "$streak clear days in a row. That's who you are now.";
      }
      return '$streak clear days in a row. Keep going.';
    }
    if (missedBefore) {
      return "You missed last time, but you didn't miss twice in a row. That's the part that counts.";
    }
    if (streak <= 1)
      return 'Day one is done. Every streak starts with this one.';
    if (streak == 7) {
      return identity.isEmpty
          ? "A whole week in a row. That's a real habit taking shape."
          : 'A whole week in a row. You really are $identity now.';
    }
    if (isMilestone(streak)) {
      return "$streak days in a row. That's who you are now.";
    }
    return identity.isEmpty
        ? '$streak days in a row. Nice work.'
        : "$streak days in a row. That's one more vote for being $identity.";
  }

  /// The note under a habit you've just added.
  static String welcome(Habit h) {
    final identity = tidyIdentity(h.plan.identity);
    final small = h.isQuit ? '' : h.plan.twoMinute.trim();
    var text = identity.isEmpty
        ? 'Your new habit is ready.'
        : "That's your first vote for being $identity.";
    if (small.isNotEmpty) {
      text += ' Keep it tiny to start: ${_lowerFirst(_dropFullStop(small))}.';
    } else if (identity.isEmpty) {
      text += ' Tick it off today to start your streak.';
    }
    return text;
  }

  /// "I am a reader." → "a reader", so it reads well inside a sentence.
  static String tidyIdentity(String s) {
    var t = s.trim();
    for (final prefix in const ['I am ', "I'm ", 'I’m ']) {
      if (t.toLowerCase().startsWith(prefix.toLowerCase())) {
        t = t.substring(prefix.length);
        break;
      }
    }
    return _dropFullStop(t);
  }

  static String _dropFullStop(String s) =>
      s.endsWith('.') ? s.substring(0, s.length - 1) : s;

  static String _lowerFirst(String s) {
    if (s.isEmpty) return s;
    // Leave "I" alone.
    if (s == 'I' || s.startsWith('I ')) return s;
    return s[0].toLowerCase() + s.substring(1);
  }
}
