import 'dates.dart';
import 'models.dart';
import 'repo.dart';

/// How well a habit is going over the last four weeks.
enum StrengthLevel {
  justStarted('Just started'),
  strong('Going strong'),
  gettingThere('Getting there'),
  struggling('Struggling');

  final String label;
  const StrengthLevel(this.label);
}

/// Days done (or clear) out of days due over the last four weeks, and what
/// that means. The thresholds match the size check-ins (80% is "most days").
/// A habit less than a week old has "just started": too soon to judge.
({int done, int scheduled, StrengthLevel level}) habitStrength(
  Repo repo,
  Habit h,
) {
  final today = dateOnly(repo.clock());
  final (:done, :scheduled) = repo.record(h, today, 28);
  final level =
      scheduled == 0 ||
          daysBetween(dateOnly(toPersonLocal(h.createdAt)), today) < 7
      ? StrengthLevel.justStarted
      : done >= Repo.growDaysNeeded(scheduled)
      ? StrengthLevel.strong
      : done * 2 >= scheduled
      ? StrengthLevel.gettingThere
      : StrengthLevel.struggling;
  return (done: done, scheduled: scheduled, level: level);
}
