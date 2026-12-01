import 'package:core/core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/focus_controller.dart';
import 'common.dart';

/// The focus timer, laid out like the Mac app: one centred column with the
/// timer, its settings, today's pomodoros, rewards and your totals.
class FocusPage extends StatelessWidget {
  const FocusPage({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return Scaffold(
      appBar: isWide(context) ? null : AppBar(title: const Text('Focus')),
      body: ListenableBuilder(
        listenable: Listenable.merge([scope.focus, scope.repo.store]),
        builder: (context, _) => CenteredListView(
          maxWidth: 640 + 32,
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
          children: [
            _TimerPanel(focus: scope.focus),
            const SizedBox(height: 28),
            const _Panel(child: TomatoRow()),
            const SizedBox(height: 28),
            const _Panel(child: RewardsCard()),
            const SizedBox(height: 28),
            const _Stats(),
          ],
        ),
      ),
    );
  }
}

/// A soft, rounded card, like the Mac's grouped backgrounds.
class _Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const _Panel({required this.child, this.padding = const EdgeInsets.all(16)});

  // A Material rather than a plain box, so rows inside still highlight.
  @override
  Widget build(BuildContext context) => Material(
    color: panelColor(Theme.of(context)),
    borderRadius: BorderRadius.circular(20),
    child: Padding(padding: padding, child: child),
  );
}

/// The fill for the Focus page's cards.
Color panelColor(ThemeData theme) => Color.alphaBlend(
  theme.colorScheme.onSurface.withValues(
    alpha: theme.brightness == Brightness.dark ? 0.06 : 0.04,
  ),
  theme.colorScheme.surface,
);

String _phaseName(FocusPhase p) => switch (p) {
  FocusPhase.focus => 'Focus',
  FocusPhase.rest => 'Break',
};

/// Each phase has its own color so focus and breaks are easy to tell apart.
Color _phaseColor(FocusPhase p, ColorScheme scheme) => switch (p) {
  FocusPhase.focus => scheme.primary,
  FocusPhase.rest => Colors.teal,
};

String _phaseHint(FocusPhase p) => switch (p) {
  FocusPhase.focus => 'Work on one thing until the timer ends.',
  FocusPhase.rest => 'Rest before the next focus session.',
};

String _hint(FocusController focus) {
  if (focus.shown != focus.phase) {
    final doing = focus.paused ? 'paused' : 'still going';
    return focus.phase == FocusPhase.focus
        ? 'Your focus session is $doing.'
        : 'Your break is $doing.';
  }
  if (focus.paused) return 'Paused';
  return switch (focus.ended) {
    FocusPhase.focus => "Time's up. Keep going, or take your break.",
    FocusPhase.rest => "Your break's over. Start when you're ready.",
    null => _phaseHint(focus.phase),
  };
}

class _TimerPanel extends StatelessWidget {
  final FocusController focus;
  const _TimerPanel({required this.focus});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final repo = AppScope.of(context).repo;
    // Looking at the other phase while the timer goes on.
    final away = focus.shown != focus.phase;
    final remaining = away
        ? Duration(minutes: focus.minutes[focus.shown]!)
        : focus.remaining;
    final mm = remaining.inMinutes.toString().padLeft(2, '0');
    final ss = (remaining.inSeconds % 60).toString().padLeft(2, '0');
    final habits = repo.habits.where((h) => !h.isQuit).toList();
    final color = _phaseColor(focus.shown, scheme);
    final active = (focus.running || focus.paused) && !away;
    final canReset = active || (focus.ended != null && !away);
    // Focus moves in fives, a break by the minute, as on the Mac.
    final step = focus.shown == FocusPhase.focus ? 5 : 1;
    final steps = step == 1 ? '1 minute' : '$step minutes';
    final length = focus.minutes[focus.shown]!;
    final round = IconButton.styleFrom(
      backgroundColor: scheme.onSurface.withValues(alpha: 0.1),
      fixedSize: const Size(44, 44),
    );

    // The label shortens with "…" before the control does; a control that
    // can shrink (the habit menu) shares the row instead.
    Widget row(String label, Widget trailing, {bool shrinks = false}) =>
        SizedBox(
          height: 40,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 12),
              shrinks ? Flexible(child: trailing) : trailing,
            ],
          ),
        );

    return Column(
      children: [
        SizedBox(
          width: 240,
          child: MacSegmented<FocusPhase>(
            expand: true,
            segments: [for (final p in FocusPhase.values) (p, _phaseName(p))],
            selected: focus.shown,
            onChanged: focus.show,
          ),
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: 270,
          height: 270,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CircularProgressIndicator(
                value: away ? 0 : focus.progress,
                strokeWidth: 14,
                color: color,
                backgroundColor: color.withValues(alpha: 0.15),
                strokeCap: StrokeCap.round,
              ),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$mm:$ss',
                      style: theme.textTheme.displayLarge?.copyWith(
                        fontSize: 64,
                        fontWeight: FontWeight.w300,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 4),
                    // Narrow enough to stay inside the ring.
                    SizedBox(
                      width: 180,
                      child: Text(
                        _hint(focus),
                        textAlign: TextAlign.center,
                        maxLines: 3,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Visibility.maintain(
              visible: canReset,
              child: IconButton(
                style: round,
                tooltip: active ? 'Reset' : 'Dismiss',
                icon: Icon(active ? Icons.restart_alt : Icons.close),
                onPressed: focus.reset,
              ),
            ),
            const SizedBox(width: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: color,
                foregroundColor: color == Colors.teal
                    ? Colors.white
                    : scheme.onPrimary,
                minimumSize: const Size(150, 48),
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
                elevation: 2,
              ),
              icon: Icon(
                away
                    ? Icons.undo
                    : focus.running
                    ? Icons.pause
                    : Icons.play_arrow,
              ),
              label: Text(
                away
                    ? 'Back to Timer'
                    : focus.running
                    ? 'Pause'
                    : (focus.paused ? 'Resume' : 'Start'),
              ),
              onPressed: away
                  ? () => focus.show(focus.phase)
                  : focus.running
                  ? focus.pause
                  : focus.start,
            ),
            const SizedBox(width: 20),
            // Hidden until a session starts, but keeping its place. It
            // can't be clicked while hidden.
            Visibility(
              visible: active,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: IconButton(
                style: round,
                tooltip: 'Skip',
                icon: const Icon(Icons.skip_next),
                onPressed: focus.skip,
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: _Panel(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              children: [
                // The length can't change mid-session, by mouse or keyboard.
                ExcludeFocus(
                  excluding: active,
                  child: IgnorePointer(
                    ignoring: active,
                    child: Opacity(
                      opacity: active ? 0.5 : 1,
                      child: row(
                        '${_phaseName(focus.shown)} length',
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _MinutesField(focus: focus),
                            const SizedBox(width: 8),
                            Text(
                              'min',
                              style: TextStyle(color: scheme.onSurfaceVariant),
                            ),
                            const SizedBox(width: 8),
                            _Stepper(
                              less: '$steps less',
                              more: '$steps more',
                              onLess: () =>
                                  focus.setMinutes(focus.shown, length - step),
                              onMore: () =>
                                  focus.setMinutes(focus.shown, length + step),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const Divider(height: 12),
                // One control for screen readers: the label names the switch.
                MergeSemantics(
                  child: row(
                    "Play a sound when time's up",
                    Switch(
                      value: focus.playsSound,
                      onChanged: (on) => focus.playsSound = on,
                    ),
                  ),
                ),
                if (focus.shown == FocusPhase.focus) ...[
                  const Divider(height: 12),
                  row(
                    'Focusing on',
                    DropdownButton<String?>(
                      value: habits.any((h) => h.id == focus.habitId)
                          ? focus.habitId
                          : null,
                      isExpanded: true,
                      alignment: AlignmentDirectional.centerEnd,
                      underline: const SizedBox(),
                      borderRadius: BorderRadius.circular(10),
                      items: [
                        const DropdownMenuItem(
                          value: null,
                          alignment: AlignmentDirectional.centerEnd,
                          child: Text(
                            'Nothing in particular',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        for (final h in habits)
                          DropdownMenuItem(
                            value: h.id,
                            alignment: AlignmentDirectional.centerEnd,
                            child: Text(
                              h.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: focus.selectHabit,
                    ),
                    shrinks: true,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A small − and + pair, like the Mac's stepper.
class _Stepper extends StatelessWidget {
  final String less, more;
  final VoidCallback onLess, onMore;
  const _Stepper({
    required this.less,
    required this.more,
    required this.onLess,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget half(String tip, IconData icon, VoidCallback onTap) => Tooltip(
      message: tip,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(width: 28, height: 26, child: Icon(icon, size: 16)),
      ),
    );
    return Material(
      color: scheme.onSurface.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(7),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          half(less, Icons.remove, onLess),
          Container(width: 1, height: 16, color: scheme.outlineVariant),
          half(more, Icons.add, onMore),
        ],
      ),
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats();

  // Rebuilds on every data change; a const instance would otherwise
  // never refresh.
  @override
  Widget build(BuildContext context) =>
      DataBuilder(builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final repo = AppScope.of(context).repo;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final today = dateOnly(DateTime.now());
    final sessions = repo.focusSessions;
    final todays = sessions.where((s) => dateOnly(s.start) == today).toList();
    final weekStart = addDays(today, -6);
    final week = sessions.where((s) => !s.start.isBefore(weekStart)).toList();
    final recent = sessions.take(20).toList();

    String minutesLabel(int m) => m >= 60 ? '${m ~/ 60}h ${m % 60}m' : '${m}m';

    Widget tile(String value, String label, IconData icon, Color color) =>
        Expanded(
          child: _Panel(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
            child: Column(
              children: [
                Icon(icon, color: color, size: 20),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            tile(
              '${todays.length}',
              todays.length == 1 ? 'session today' : 'sessions today',
              Icons.timer_outlined,
              scheme.primary,
            ),
            const SizedBox(width: 10),
            tile(
              minutesLabel(todays.fold(0, (a, s) => a + s.minutes)),
              'focused today',
              Icons.wb_sunny_outlined,
              Colors.orange,
            ),
            const SizedBox(width: 10),
            tile(
              minutesLabel(week.fold(0, (a, s) => a + s.minutes)),
              'in the last 7 days',
              Icons.calendar_month_outlined,
              Colors.purple.shade300,
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          'Recent sessions',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        if (sessions.isEmpty)
          Text(
            'Your finished focus sessions will show up here.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          )
        else
          _Panel(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                for (final (i, s) in recent.indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.habitId == null
                                    ? 'Focus'
                                    : (repo.habit(s.habitId!)?.name ?? 'Focus'),
                              ),
                              Text(
                                '${relativeDate(s.start, DateTime.now())} · ${clockLabel(context, s.start)}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '${s.minutes} min',
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// The current phase's length. Type a number, or use the − and + beside it.
class _MinutesField extends StatefulWidget {
  final FocusController focus;
  const _MinutesField({required this.focus});

  @override
  State<_MinutesField> createState() => _MinutesFieldState();
}

class _MinutesFieldState extends State<_MinutesField> {
  late final _controller = TextEditingController(text: '$_minutes');
  final _focusNode = FocusNode();

  /// The phase whose length is showing.
  late FocusPhase _phase;

  int get _minutes => widget.focus.minutes[widget.focus.shown]!;

  @override
  void initState() {
    super.initState();
    _phase = widget.focus.shown;
    _focusNode.addListener(() {
      if (!_focusNode.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(_MinutesField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Follow the −/+ buttons, unless the person is typing. Another phase
    // always shows its own length.
    final switched = _phase != widget.focus.shown;
    _phase = widget.focus.shown;
    if ((switched || !_focusNode.hasFocus) && _controller.text != '$_minutes') {
      _controller.text = '$_minutes';
    }
  }

  /// Shows the length as it was understood. It's already been set, as it
  /// was typed; setting it again here could reach the other phase, if that's
  /// the one on screen by now.
  void _commit() => _controller.text = '$_minutes';

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 60,
    child: TextField(
      controller: _controller,
      focusNode: _focusNode,
      textAlign: TextAlign.end,
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(3),
      ],
      style: const TextStyle(
        fontSize: 14,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
      ),
      // Counts straight away, since clicking Start doesn't always end editing.
      onChanged: (typed) {
        final value = int.tryParse(typed);
        if (value != null) widget.focus.setMinutes(widget.focus.shown, value);
      },
      onSubmitted: (_) => _commit(),
    ),
  );
}

/// Today's earned pomodoros against the daily goal: a tomato for each
/// focus session finished, and an empty slot for each one still to go.
class TomatoRow extends StatelessWidget {
  const TomatoRow({super.key});

  @override
  Widget build(BuildContext context) => DataBuilder(
    builder: (context, repo) {
      final theme = Theme.of(context);
      final earned = repo.pomodorosToday;
      final goal = repo.focusGoal;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  "Today's pomodoros",
                  style: theme.textTheme.titleMedium,
                ),
              ),
              PopupMenuButton<int>(
                tooltip: 'Change your daily goal',
                initialValue: goal,
                onSelected: (g) => repo.setPrefs({'focusGoal': g}),
                itemBuilder: (_) => [
                  for (var g = 1; g <= 12; g++)
                    PopupMenuItem(value: g, child: Text('$g a day')),
                ],
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    earned >= goal
                        ? "You reached today's goal"
                        : '$earned of $goal',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: earned >= goal
                          ? Colors.green
                          : theme.colorScheme.outline,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < (earned > goal ? earned : goal); i++)
                i < earned
                    ? const Text('🍅', style: TextStyle(fontSize: 24))
                    : Container(
                        width: 28,
                        height: 28,
                        margin: const EdgeInsets.all(1),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: theme.colorScheme.outlineVariant,
                            width: 1.5,
                          ),
                        ),
                      ),
            ],
          ),
        ],
      );
    },
  );
}

/// Rewards bought with today's tomatoes: something you enjoy, once the work
/// is done. Tomatoes only count on the day they're earned.
class RewardsCard extends StatelessWidget {
  const RewardsCard({super.key});

  @override
  Widget build(BuildContext context) => DataBuilder(
    builder: (context, repo) {
      final theme = Theme.of(context);
      final left = repo.tomatoesLeftToday;
      final rewards = repo.rewards;
      final today = dateKey(repo.clock());
      final spentToday = [
        for (final s in repo.rewardSpends)
          if (s.day == today) s,
      ];
      final small = theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.outline,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Rewards', style: theme.textTheme.titleMedium),
              ),
              Text(
                left == 1 ? '🍅 1 to spend today' : '🍅 $left to spend today',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            rewards.isEmpty
                ? "Pick something you enjoy, like an episode of a show, and "
                      "how many tomatoes it costs. You'll earn them with "
                      "today's focus sessions."
                : "Spend today's tomatoes on something you enjoy. Whatever "
                      "you don't spend resets at midnight.",
            style: small,
          ),
          for (final r in rewards)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(r.name),
              subtitle: Text('${r.cost} 🍅'),
              onLongPress: () => editReward(context, existing: r),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (left >= r.cost)
                    FilledButton(
                      onPressed: () => repo.spendOn(r),
                      child: const Text('Enjoy'),
                    )
                  else
                    Text(
                      r.cost - left == 1
                          ? '1 more to go'
                          : '${r.cost - left} more to go',
                      style: small,
                    ),
                  PopupMenuButton<String>(
                    tooltip: 'More',
                    onSelected: (v) => v == 'edit'
                        ? editReward(context, existing: r)
                        : repo.deleteReward(r.id),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Edit')),
                      PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ],
                  ),
                ],
              ),
            ),
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Add a reward'),
            onPressed: () => editReward(context),
          ),
          if (spentToday.isNotEmpty) ...[
            const Divider(),
            Text('Enjoyed today', style: theme.textTheme.titleSmall),
            for (final s in spentToday)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(s.name),
                subtitle: Text('${s.cost} 🍅'),
                trailing: TextButton(
                  onPressed: () => repo.takeBack(s),
                  child: const Text('Take back'),
                ),
              ),
          ],
        ],
      );
    },
  );
}

/// Adds a reward, or changes [existing].
Future<void> editReward(BuildContext context, {Reward? existing}) => showDialog(
  context: context,
  builder: (_) => _RewardDialog(existing: existing),
);

class _RewardDialog extends StatefulWidget {
  final Reward? existing;
  const _RewardDialog({this.existing});

  @override
  State<_RewardDialog> createState() => _RewardDialogState();
}

class _RewardDialogState extends State<_RewardDialog> {
  late final _name = TextEditingController(text: widget.existing?.name);
  late int _cost = widget.existing?.cost ?? 4;
  late final _price = TextEditingController(text: '$_cost');

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    super.dispose();
  }

  void _pick(int n) => setState(() {
    _cost = n;
    _price.text = '$n';
  });

  void _save() {
    final repo = AppScope.read(context).repo;
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final existing = widget.existing;
    if (existing == null) {
      repo.addReward(name, _cost);
    } else {
      repo.updateReward(existing.id, name, _cost);
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    // Scrolls in a short window, or with large text.
    scrollable: true,
    title: Text(widget.existing == null ? 'New reward' : 'Edit reward'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _name,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: "What you'll enjoy",
            hintText: 'An episode of a show',
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            const Expanded(child: Text('Price')),
            SizedBox(
              width: 64,
              child: TextField(
                controller: _price,
                textAlign: TextAlign.end,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(2),
                ],
                decoration: const InputDecoration(isDense: true),
                // Counts straight away, as it's typed.
                onChanged: (typed) {
                  final n = int.tryParse(typed);
                  if (n != null && n >= 1) {
                    setState(() => _cost = n.clamp(1, Reward.maxCost));
                  }
                },
                onSubmitted: (_) => _save(),
              ),
            ),
            const SizedBox(width: 8),
            Text(_cost == 1 ? 'tomato' : 'tomatoes'),
          ],
        ),
        const SizedBox(height: 12),
        // The price as tomatoes to tap, like stars: tapping the fourth
        // makes it 4.
        SizedBox(
          width: 340,
          child: Wrap(
            children: [
              for (var n = 1; n <= Reward.maxCost; n++)
                Semantics(
                  button: true,
                  selected: n == _cost,
                  label: n == 1 ? '1 tomato' : '$n tomatoes',
                  // Screen readers tap here, since the child's own action
                  // is hidden along with its semantics.
                  onTap: () => _pick(n),
                  excludeSemantics: true,
                  child: InkResponse(
                    radius: 18,
                    onTap: () => _pick(n),
                    child: SizedBox(
                      width: 34,
                      height: 36,
                      child: Center(
                        child: Opacity(
                          opacity: n <= _cost ? 1 : 0.25,
                          child: Text(
                            '🍅',
                            style: TextStyle(fontSize: n == _cost ? 24 : 20),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Tap a tomato to set the price, or type it. Each focus session '
          'you finish earns a tomato, so a price you can reach on a good day '
          'works best.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _name.text.trim().isEmpty ? null : _save,
        child: const Text('Save'),
      ),
    ],
  );
}
