import 'package:core/core.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:material_ui/material_ui.dart';

import '../data/repo.dart';
import 'celebrations.dart';
import 'common.dart';
import 'habit_detail.dart';
import 'habit_editor.dart';
import 'settings_page.dart';
import 'tasks_page.dart';

/// Today's habits. On phones, opening a habit shows its page; on
/// computers it slides in over the list (see [HabitPreview]).
class HabitsPage extends StatelessWidget {
  const HabitsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    return DataBuilder(
      builder: (context, repo) {
        // Today's tasks still show when there are no habits yet.
        final Widget list = repo.habits.isEmpty && repo.tasksForToday.isEmpty
            ? const _Empty()
            : const _HabitList();
        return Scaffold(
          appBar: wide
              ? null
              : AppBar(
                  title: const Text('Habits'),
                  // The bottom bar fits five tabs, so Settings lives here.
                  actions: [
                    IconButton(
                      tooltip: 'Settings',
                      icon: const Icon(Icons.settings_outlined),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const SettingsPage()),
                      ),
                    ),
                  ],
                ),
          floatingActionButton: wide
              ? null
              : FloatingActionButton.extended(
                  // Every page lives in one IndexedStack, so FAB hero tags would clash.
                  heroTag: null,
                  icon: const Icon(Icons.add),
                  label: const Text('New habit'),
                  onPressed: () => editHabit(context),
                ),
          body: wide ? HabitPreview(child: list) : list,
        );
      },
    );
  }
}

/// Opens a habit's page: over the list on computers, as its own page on
/// phones.
void openHabit(BuildContext context, Habit habit) {
  if (isWide(context)) {
    AppScope.read(context).nav.openPreview(habit.id);
  } else {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => HabitDetailPage(habitId: habit.id)),
    );
  }
}

/// Edit, Focus on this, Archive and Delete for a habit, shown on a long
/// press or right-click.
Future<void> showHabitMenu(
  BuildContext context,
  Habit habit,
  Offset position,
) async {
  final scope = AppScope.read(context);
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  final choice = await showMenu<String>(
    context: context,
    position: RelativeRect.fromRect(
      position & const Size(1, 1),
      Offset.zero & overlay.size,
    ),
    items: [
      const PopupMenuItem(value: 'edit', child: Text('Edit')),
      if (!habit.isQuit)
        const PopupMenuItem(value: 'focus', child: Text('Focus on this')),
      const PopupMenuItem(value: 'archive', child: Text('Archive')),
      const PopupMenuItem(value: 'delete', child: Text('Delete…')),
    ],
  );
  if (!context.mounted) return;
  switch (choice) {
    case 'edit':
      await editHabit(context, existing: habit);
    case 'focus':
      scope.nav.focusOn(habit, scope.focus);
    case 'archive':
      scope.repo.updateHabit(habit.id, {'archived': true});
    case 'delete':
      if (await confirmDeleteHabit(context, habit)) {
        scope.repo.deleteHabit(habit.id);
      }
  }
}

/// Asks before deleting, since it removes the habit everywhere.
Future<bool> confirmDeleteHabit(BuildContext context, Habit habit) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${habit.name}?'),
        content: const Text('This removes it from all your devices.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete habit'),
          ),
        ],
      ),
    ) ??
    false;

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.local_fire_department_outlined,
            size: 56,
            color: theme.colorScheme.outlineVariant,
          ),
          const SizedBox(height: 12),
          Text('No habits yet', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Start one you want to build, or one you want to break.',
            style: TextStyle(color: theme.colorScheme.outline),
          ),
          if (isWide(context)) ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('New habit'),
              onPressed: () => editHabit(context),
            ),
          ],
        ],
      ),
    );
  }
}

class _HabitList extends StatelessWidget {
  const _HabitList();

  // Rebuilds on every data change; a const instance would otherwise
  // never refresh.
  @override
  Widget build(BuildContext context) =>
      DataBuilder(builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final repo = AppScope.of(context).repo;
    final habits = repo.habits;
    // Habits due today come first. The rest wait underneath, so you can
    // still see their week.
    final today = dateOnly(repo.clock());
    final build = habits
        .where((h) => !h.isQuit && h.isScheduled(today))
        .toList();
    final quit = habits.where((h) => h.isQuit).toList();
    final notToday = habits
        .where((h) => !h.isQuit && !h.isScheduled(today))
        .toList();
    final theme = Theme.of(context);
    final both = build.isNotEmpty && quit.isNotEmpty;
    final due = [
      for (final h in habits)
        if (repo.sizeSuggestion(h) != null) h,
    ];
    final progress = repo.todayProgress();

    // Fills the window, like the Mac app: names take the spare room and
    // the week sits on the right.
    return CenteredListView(
      maxWidth: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
      children: [
        // On computers there's no title bar, so the page names itself and
        // holds the New habit button.
        if (isWide(context))
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Today',
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        fullDate(repo.clock()),
                        style: TextStyle(color: theme.colorScheme.outline),
                      ),
                    ],
                  ),
                ),
                if (progress.total > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: TodayRing(
                      done: progress.done,
                      total: progress.total,
                    ),
                  ),
                FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('New habit'),
                  onPressed: () => editHabit(context),
                ),
              ],
            ),
          )
        else if (progress.total > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Row(
              children: [
                TodayRing(
                  done: progress.done,
                  total: progress.total,
                  size: 18,
                  showsCount: false,
                ),
                const SizedBox(width: 8),
                RollingText(
                  '${progress.done} of ${progress.total} done today',
                  value: progress.done,
                  style: TextStyle(color: theme.colorScheme.outline),
                ),
              ],
            ),
          ),
        AnimatedSize(
          duration: reduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 300),
          curve: Curves.easeOut,
          child: progress.total > 0 && progress.done == progress.total
              ? Container(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    // A soft green, in light and dark.
                    color: theme.brightness == Brightness.dark
                        ? const Color(0xFF1F3A26)
                        : const Color(0xFFE3F3DE),
                  ),
                  child: const ListTile(
                    leading: Icon(Icons.wb_sunny, color: Colors.amber),
                    title: Text(Cheer.dayComplete),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        if (repo.rewardsReady.isNotEmpty)
          Card(
            color: theme.colorScheme.secondaryContainer,
            child: ListTile(
              leading: const Icon(Icons.card_giftcard),
              title: const Text("You've earned a reward"),
              subtitle: Text(
                rewardsReadyMessage(repo.rewardsReady, repo.tomatoesLeftToday),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => AppScope.read(context).nav.go(AppTab.focus),
            ),
          ),
        if (repo.lastWeekReviewDue)
          Card(
            color: theme.colorScheme.tertiaryContainer,
            child: ListTile(
              leading: const Icon(Icons.rate_review_outlined),
              title: const Text('Time for your weekly review'),
              subtitle: const Text(
                'Take a minute to look back on last week and see how your habits went.',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                AppScope.read(context).nav
                  ..showScorecard(false)
                  ..go(AppTab.reflect);
              },
            ),
          ),
        if (due.isNotEmpty)
          Card(
            color: theme.colorScheme.primaryContainer,
            child: ListTile(
              leading: const Icon(Icons.tune),
              title: const Text('Time for a check-in'),
              subtitle: Text(
                due.length == 1
                    ? 'See whether ${due.single.name} still feels like the right size.'
                    : 'See whether ${_names(due)} still feel like the right size.',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                // One check-in after another, skipping any that no
                // longer need one.
                // Closing one without choosing stops there.
                for (final (i, h) in due.indexed) {
                  if (!context.mounted) return;
                  final current = repo.habit(h.id);
                  final s = current == null
                      ? null
                      : repo.sizeSuggestion(current);
                  if (s == null) continue;
                  final answered = await sizeCheckIn(
                    context,
                    current!,
                    s,
                    step: (i + 1, due.length),
                  );
                  if (!answered) return;
                }
              },
            ),
          ),
        if (build.isNotEmpty)
          _Section(
            title: both || notToday.isNotEmpty ? 'BUILDING' : null,
            habits: build,
          ),
        if (quit.isNotEmpty)
          _Section(
            title: both || notToday.isNotEmpty ? 'BREAKING' : null,
            habits: quit,
          ),
        // Tasks due today or overdue, and the ones ticked off today, so the
        // whole day is in one place.
        if (repo.tasksForToday case final tasks when tasks.isNotEmpty)
          TaskSection(title: 'Tasks', tasks: tasks, inToday: true),
        if (notToday.isNotEmpty) _Section(title: 'NOT TODAY', habits: notToday),
        // A nudge toward the scorecard while there's little to track yet.
        if (habits.length < 3 && repo.scorecard.isEmpty) ...[
          const SizedBox(height: 16),
          ListTile(
            leading: const Icon(Icons.fact_check_outlined),
            title: const Text('Not sure what to work on?'),
            subtitle: const Text(
              'Try the Scorecard. You list what you already do each day and see which habits help you and which hold you back.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              AppScope.read(context).nav
                ..showScorecard(true)
                ..go(AppTab.reflect);
            },
          ),
        ],
      ],
    );
  }
}

/// "Read, Walk and Journal".
String _names(List<Habit> habits) {
  final names = [for (final h in habits) h.name];
  return names.length == 1
      ? names.single
      : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
}

/// Room for each day's circle, so the day labels line up above them.
const double _daySlot = 38;

/// The gap after the week on wide screens. The week lines up on the right,
/// as on the Mac, so every habit's circles sit under the day labels.
const double _rowEnd = 8;

/// The avatar plus the gap after it.
const double _avatarSlot = 12 + 32 + 10;

/// A group of habits (building or breaking) in one card, with the days
/// labelled once along the top.
class _Section extends StatelessWidget {
  final String? title;
  final List<Habit> habits;
  const _Section({required this.title, required this.habits});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final repo = AppScope.of(context).repo;
    final today = dateOnly(repo.clock());
    // This calendar week, starting on the day chosen in Settings. Days
    // still to come show faintly until they arrive.
    final weekStart = startOfWeek(today, repo.weekStart);
    final days = [for (var i = 0; i < 7; i++) addDays(weekStart, i)];
    final heading = Text(
      title ?? '',
      style: theme.textTheme.labelLarge?.copyWith(
        color: theme.colorScheme.outline,
      ),
    );

    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 700;
        final labels = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final day in days)
              SizedBox(
                width: _daySlot,
                // With a wider font, "Today" can be wider than its column.
                // It spills a little to each side, staying centred over
                // its circle, rather than wrapping onto a second line.
                child: OverflowBox(
                  maxWidth: double.infinity,
                  fit: OverflowBoxFit.deferToChild,
                  child: Text(
                    day == today ? 'Today' : weekdayShort(day.weekday),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    softWrap: false,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: day == today
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outline,
                      fontWeight: day == today ? FontWeight.w700 : null,
                    ),
                  ),
                ),
              ),
          ],
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 16, 0, 6),
              child: wide
                  ? Row(
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: heading,
                          ),
                        ),
                        labels,
                        const SizedBox(width: _rowEnd),
                      ],
                    )
                  // Narrow: each row labels its own days, so the header is
                  // just the group's name.
                  : Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: heading,
                    ),
            ),
            Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final (i, h) in habits.indexed)
                    _HabitRow(
                      habit: h,
                      days: days,
                      wide: wide,
                      shaded: i.isEven,
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HabitRow extends StatelessWidget {
  final Habit habit;
  final List<DateTime> days;
  final bool wide;
  final bool shaded;
  const _HabitRow({
    required this.habit,
    required this.days,
    required this.wide,
    required this.shaded,
  });

  // Redraws when a habit is ticked or added, for its pop and its note.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppScope.of(context).celebrations,
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final repo = AppScope.of(context).repo;
    final celebrations = AppScope.of(context).celebrations;
    final note = celebrations.noteFor(habit);
    final welcomed = celebrations.welcomeHabit == habit.id;
    final theme = Theme.of(context);
    final today = dateOnly(repo.clock());
    final color = Color(habit.color);
    final checkedToday = repo.isHabitDone(habit.id, today);
    final plan = habit.plan;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.outline,
    );

    // One short line under the name: the version for now and the cue
    // ("Read one page · After I pour coffee · 7:00 AM"). Once today is
    // checked off, the reward takes its place.
    final details = !habit.isQuit && checkedToday && plan.reward.isNotEmpty
        ? 'Reward: ${plan.reward}'
        : [
            if (plan.twoMinute.isNotEmpty && !habit.isQuit) plan.twoMinute,
            if (plan.stackAfter.isNotEmpty) 'After I ${plan.stackAfter}',
            if (plan.time.isNotEmpty && wide) timeLabel(context, plan.time),
            if (plan.location.isNotEmpty) plan.location,
          ].join(' · ');

    final Widget stat;
    if (habit.isQuit) {
      final clean = repo.daysClean(habit);
      stat = _Stat(
        icon: Icons.shield_outlined,
        color: clean > 0 ? Colors.green : theme.colorScheme.outline,
        text: '$clean',
        value: clean,
        tooltip: '$clean day${clean == 1 ? '' : 's'} clean',
      );
    } else {
      final streak = repo.streak(habit);
      stat = _Stat(
        icon: Icons.local_fire_department,
        color: streak > 0 ? Colors.deepOrange : theme.colorScheme.outline,
        text: '$streak',
        value: streak,
        tooltip: 'A streak of $streak day${streak == 1 ? '' : 's'}',
      );
    }

    // If you missed it last time, a note in amber goes under the plan
    // (not in its place, so the small version and the cue still show).
    // Like the Mac app, nothing pops up on hover; screen readers get the
    // full "never miss twice" message.
    final missed = !checkedToday && repo.missedLastTime(habit);
    final missedLine = habit.isQuit
        ? "Yesterday wasn't a clear day"
        : 'You missed this last time';
    final missedHover = habit.isQuit
        ? "Yesterday wasn't marked as a clear day. Try to stay clear today, so it doesn't happen two days in a row."
        : plan.twoMinute.isNotEmpty
        ? 'You missed this last time, so try not to miss it two days in a row. Even the small version counts: "${plan.twoMinute}".'
        : 'You missed this last time, so try not to miss it two days in a row. Even doing a tiny bit counts.';

    final nameColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                habit.name,
                style: theme.textTheme.titleSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (!wide && plan.time.isNotEmpty) ...[
              const SizedBox(width: 8),
              Icon(Icons.schedule, size: 13, color: theme.colorScheme.outline),
              const SizedBox(width: 3),
              Text(timeLabel(context, plan.time), style: small),
            ],
          ],
        ),
        if (details.isNotEmpty)
          Text(
            details,
            style: small,
            maxLines: wide ? 1 : 2,
            overflow: TextOverflow.ellipsis,
          ),
        if (missed)
          Tooltip(
            message: missedHover,
            child: Text(
              missedLine,
              style: small?.copyWith(color: Colors.amber.shade800),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );

    Widget weekRow({required bool spread}) => Row(
      mainAxisSize: spread ? MainAxisSize.max : MainAxisSize.min,
      children: [
        for (final day in days)
          _spreadIf(
            spread,
            _DayToggle(
              key: day == today ? ValueKey('today-${habit.id}') : null,
              tooltip: day == today
                  ? (habit.isQuit ? 'Stayed clear today' : 'Done today')
                  : weekdayShort(day.weekday),
              dayName: day == today ? 'Today' : weekdayShort(day.weekday),
              shortName: weekdayShort(day.weekday),
              doneWord: habit.isQuit ? 'Stayed clear' : 'Done',
              labelled: !wide,
              isToday: day == today,
              checked: repo.isHabitDone(habit.id, day),
              off: repo.isHabitOff(habit.id, day),
              scheduled: habit.isScheduled(day),
              upcoming: day.isAfter(today),
              color: color,
              // A day the habit isn't scheduled on can't be ticked, but a
              // tick already there can be undone.
              onTap: habit.isScheduled(day) || repo.isHabitDone(habit.id, day)
                  ? () {
                      final done = repo.isHabitDone(habit.id, day);
                      if (day != today) {
                        repo.setHabitDone(habit.id, day, !done);
                      } else if (done) {
                        celebrations.untickHabit(repo, habit);
                      } else {
                        celebrations.tickHabit(repo, habit);
                      }
                    }
                  : null,
              pops: day == today ? celebrations.pops(habit.id) : 0,
              welcomed: day == today && welcomed,
              onMenu: (at) => showDayOffMenu(context, habit, day, at),
            ),
          ),
      ],
    );
    final week = weekRow(spread: false);

    final avatar = Padding(
      padding: const EdgeInsets.only(left: 12, right: 10),
      // A habit you've just added pops in.
      child: PopBurst(
        trigger: welcomed ? 1 : 0,
        playOnMount: welcomed,
        color: color,
        size: 32,
        big: true,
        child: HabitAvatar(icon: habit.icon, color: habit.color, size: 32),
      ),
    );

    return Material(
      // Every other row is shaded a little, so your eye can follow a
      // habit across to its days.
      color: shaded
          ? theme.colorScheme.onSurface.withValues(alpha: 0.05)
          : Colors.transparent,
      child: InkWell(
        onTap: () => openHabit(context, habit),
        onLongPress: () {
          final box = context.findRenderObject() as RenderBox;
          showHabitMenu(
            context,
            habit,
            box.localToGlobal(box.size.center(Offset.zero)),
          );
        },
        onSecondaryTapDown: (d) =>
            showHabitMenu(context, habit, d.globalPosition),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              wide
                  ? Row(
                      children: [
                        avatar,
                        Expanded(child: nameColumn),
                        const SizedBox(width: 8),
                        stat,
                        const SizedBox(width: 12),
                        week,
                        const SizedBox(width: _rowEnd),
                      ],
                    )
                  : Column(
                      children: [
                        Row(
                          children: [
                            avatar,
                            Expanded(child: nameColumn),
                            stat,
                            const SizedBox(width: 12),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: weekRow(spread: true),
                        ),
                      ],
                    ),
              // What ticking it off just meant, or a welcome for a habit
              // you've just added.
              AnimatedSize(
                duration: reduceMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 300),
                curve: Curves.easeOut,
                alignment: Alignment.topCenter,
                child: note == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(
                          _avatarSlot,
                          8,
                          12,
                          2,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.13),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(note, style: theme.textTheme.bodySmall),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  /// The number shown, so it can roll up to a new one.
  final int value;
  final String tooltip;
  const _Stat({
    required this.icon,
    required this.color,
    required this.text,
    required this.value,
    required this.tooltip,
  });

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 44),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 2),
          RollingText(
            text,
            value: value,
            style: Theme.of(context).textTheme.labelLarge,
          ),
        ],
      ),
    ),
  );
}

/// What a long press (or a right-click) on a day offers: giving the habit
/// that day off, or taking it back. Only for days it's scheduled, from when
/// it started. Habits you're breaking don't take days off.
Future<void> showDayOffMenu(
  BuildContext context,
  Habit habit,
  DateTime day,
  Offset position,
) async {
  final repo = AppScope.read(context).repo;
  final start = dateOnly(habit.createdAt.toLocal());
  if (habit.isQuit || !habit.isScheduled(day) || day.isBefore(start)) return;
  final off = repo.isHabitOff(habit.id, day);
  if (!off && repo.isHabitDone(habit.id, day)) return;
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  final choice = await showMenu<bool>(
    context: context,
    position: RelativeRect.fromRect(
      position & const Size(1, 1),
      Offset.zero & overlay.size,
    ),
    items: [
      PopupMenuItem(
        value: !off,
        child: Text(off ? 'Undo the day off' : 'Take the day off'),
      ),
    ],
  );
  if (choice != null) repo.setHabitOff(habit.id, day, choice);
}

/// In a spread-out week each day takes an equal share of the row.
Widget _spreadIf(bool spread, Widget child) =>
    spread ? Expanded(child: Center(child: child)) : child;

class _DayToggle extends StatelessWidget {
  final String tooltip;

  /// For screen readers: "Today" or "Mon", and what a check-in means.
  final String dayName;
  final String doneWord;

  /// Shown under the circle when [labelled]: "Mon", today in bold.
  final String shortName;

  /// Shows the day's name under the circle (narrow screens).
  final bool labelled;
  final bool isToday;
  final bool checked;

  /// The habit has the day off, so it isn't missed.
  final bool off;
  final bool scheduled;

  /// Later this week: shown faintly, and can't be ticked yet.
  final bool upcoming;
  final Color color;

  /// Null on a day that can't be ticked.
  final VoidCallback? onTap;

  /// A long press, or a right-click: the day off menu, at that point.
  final void Function(Offset at) onMenu;

  /// Goes up each time today is ticked off, to play the pop and burst.
  final int pops;

  /// The habit was just added, so today's circle breathes until ticked.
  final bool welcomed;
  const _DayToggle({
    super.key,
    required this.tooltip,
    required this.dayName,
    required this.doneWord,
    required this.shortName,
    this.labelled = false,
    required this.isToday,
    required this.checked,
    this.off = false,
    required this.scheduled,
    this.upcoming = false,
    required this.color,
    required this.onTap,
    required this.onMenu,
    this.pops = 0,
    this.welcomed = false,
  });

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outlineVariant;
    // A check-in is always good news: done, or for a habit being broken,
    // a day you stayed clear. Today's circle is a little bigger and ringed
    // in the habit's colour, so it's easy to find down the list, but only
    // on a habit that's due today. A day that isn't one of the habit's days
    // is a small dot rather than a circle, unless it was ticked before.
    final due = isToday && scheduled;
    final dot = !scheduled && !checked;
    final size = due ? 32.0 : 26.0;
    final theme = Theme.of(context);
    final circle = SizedBox(
      width: _daySlot,
      height: 38,
      child: Center(
        child: dot
            ? Container(
                key: const ValueKey('not-scheduled'),
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: outline,
                ),
              )
            : off
            ? DashedCircle(
                size: size,
                color: color.withValues(alpha: 0.7),
                width: 2,
              )
            : Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  if (welcomed && due && !checked)
                    InviteRing(color: color, size: size),
                  PopBurst(
                    trigger: pops,
                    color: color,
                    size: size,
                    child: Container(
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: checked ? color : null,
                        border: Border.all(
                          color: checked || due
                              ? color
                              : (scheduled && !upcoming
                                    ? outline
                                    : outline.withValues(alpha: 0.3)),
                          width: 2,
                        ),
                      ),
                      child: checked
                          ? Icon(
                              Icons.check,
                              size: due ? 20 : 16,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  ),
                ],
              ),
      ),
    );
    // A later day, or one that can't be ticked, takes the tap without doing
    // anything, so it doesn't fall through and open the habit.
    final inert = upcoming || onTap == null;
    return Semantics(
      button: true,
      label: dayName,
      value: off
          ? 'Day off'
          : upcoming
          ? 'Upcoming'
          : checked
          ? doneWord
          : scheduled
          ? 'Not done'
          : 'Not scheduled',
      excludeSemantics: true,
      child: Tooltip(
        message: off
            ? "A day off, so it won't count as missed"
            : !scheduled && !checked
            ? "Not one of this habit's days"
            : tooltip,
        child: GestureDetector(
          onLongPressStart: (d) => onMenu(d.globalPosition),
          onSecondaryTapDown: (d) => onMenu(d.globalPosition),
          child: InkResponse(
            onTap: inert ? () {} : onTap,
            splashColor: inert ? Colors.transparent : null,
            highlightColor: inert ? Colors.transparent : null,
            enableFeedback: !inert,
            radius: 20,
            child: labelled
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      circle,
                      Text(
                        shortName,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: isToday
                              ? theme.colorScheme.primary
                              : theme.colorScheme.outline.withValues(
                                  alpha: upcoming ? 0.5 : 1,
                                ),
                          fontWeight: isToday ? FontWeight.w700 : null,
                        ),
                      ),
                    ],
                  )
                : circle,
          ),
        ),
      ),
    );
  }
}

/// "Read one page → Read 5 pages → Read 10 pages": how the habit has grown,
/// ending with the version for now (the last three, to keep it short).
String versionLine(HabitPlan plan) {
  final versions = [for (final v in plan.sizeHistory) v.text];
  if (versions.length < 2) return 'Your version for now: ${plan.twoMinute}';
  final shown = versions.length > 3
      ? ['…', ...versions.sublist(versions.length - 3)]
      : versions;
  return 'Grown from: ${shown.join('  →  ')}';
}

/// The two-weekly size check-in (the Goldilocks rule): grow it, shrink it,
/// keep it as it is, or say the size feels right and stop asking.
/// Returns false if it was closed without choosing, so a run of check-ins
/// can stop there. [step] is "1 of 2" style progress through that run.
Future<bool> sizeCheckIn(
  BuildContext context,
  Habit habit,
  SizeSuggestion suggestion, {
  (int, int)? step,
}) async {
  final repo = AppScope.of(context).repo;
  final plan = habit.plan;
  final (:done, :scheduled) = repo.record(habit, repo.clock(), 14);
  final grow = suggestion == SizeSuggestion.grow;
  final controller = TextEditingController(text: plan.twoMinute);
  final choice = await showDialog<_SizeChoice>(
    context: context,
    builder: (context) => AlertDialog(
      // The habit comes first, big and with its icon, so it's clear
      // straight away which one this is about.
      title: Row(
        children: [
          HabitAvatar(icon: habit.icon, color: habit.color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(habit.name),
                Text(
                  grow
                      ? 'Is it starting to feel too easy?'
                      : 'Make it a little smaller?',
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (step case (final n, final total) when total > 1)
            Text(
              '$n of $total',
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: Theme.of(context).colorScheme.outline),
            ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              grow
                  ? "Over the last two weeks, you did this on $done of the $scheduled days it was scheduled, "
                        "so it's sticking. Nice going.\n\n"
                        "If it's starting to feel too easy, you could make it a little bigger. "
                        'If it still takes some effort, keeping it as it is works just as well.'
                  : "Over the last two weeks, you did this on $done of the $scheduled days it was scheduled. "
                        "That's completely normal. A smaller version that you actually do beats a bigger one you skip.",
            ),
            const SizedBox(height: 12),
            Text('Your version for now: ${plan.twoMinute}'),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Your new version',
                helperText: grow
                    ? 'Just a little bigger. For example, one page could become five.'
                    : 'Something easy enough to do even on a busy day.',
                helperMaxLines: 2,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) => Navigator.pop(context, _SizeChoice.change),
            ),
            const SizedBox(height: 12),
            Text(
              "If you keep it as it is, we'll check in again in two weeks.",
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, _SizeChoice.settle),
          child: const Text('This feels right, stop asking'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _SizeChoice.keep),
          child: const Text('Keep it as it is'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _SizeChoice.change),
          child: Text(grow ? 'Make it bigger' : 'Make it smaller'),
        ),
      ],
    ),
  );
  switch (choice) {
    case _SizeChoice.change
        when controller.text.trim().isNotEmpty &&
            controller.text.trim() != plan.twoMinute:
      repo.resize(habit, controller.text);
    case _SizeChoice.settle:
      repo.settleSize(habit);
    case _SizeChoice.keep || _SizeChoice.change:
      repo.keepSize(habit);
    case null:
      return false; // closed without choosing: ask again next time
  }
  return true;
}

enum _SizeChoice { change, keep, settle }

/// "You can enjoy An episode of a show. You have 4 tomatoes to spend
/// today."
String rewardsReadyMessage(List<Reward> ready, int left) {
  final shown = [for (final r in ready.take(3)) r.name];
  final list = shown.length <= 1
      ? shown.join()
      : '${shown.sublist(0, shown.length - 1).join(', ')} or ${shown.last}';
  final more = ready.length > 3 ? ', or something else' : '';
  return 'You can enjoy $list$more. '
      'You have $left tomato${left == 1 ? '' : 'es'} to spend today.';
}
