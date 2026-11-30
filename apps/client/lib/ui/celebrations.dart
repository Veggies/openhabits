import 'dart:async';
import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:math' as math;

import 'package:core/core.dart';
import 'package:ffi/ffi.dart';
import 'package:material_ui/material_ui.dart';

import '../data/local_store.dart';
import '../data/repo.dart';

// The small rewards for ticking things off, as in the Apple app
// (Celebrations.swift): a squish and a burst of colour, a soft tick, a line
// about who you're becoming, and confetti for the big moments (a streak
// milestone, or every habit done for the day). Undoing is always quiet.
// With animations turned off you keep the fill, the words and the sound,
// but not the bounces, bursts or confetti.

/// The line under the habit you just ticked off.
typedef CheerNote = ({String habitId, String text, int id});

/// A shower of confetti across the window. The pieces are thrown once, here,
/// so redrawing doesn't throw them again.
class ConfettiBurst {
  final DateTime start = DateTime.now();

  /// The whole day done (more pieces, from higher up) rather than a streak
  /// milestone.
  final bool big;
  final List<ConfettiPiece> pieces;

  ConfettiBurst({required List<Color> colors, required this.big})
    : pieces = _throwPieces(colors, big ? 110 : 55);

  static List<ConfettiPiece> _throwPieces(List<Color> colors, int count) {
    final r = math.Random();
    double between(double a, double b) => a + r.nextDouble() * (b - a);
    return [
      for (var i = 0; i < count; i++)
        ConfettiPiece(
          dx: between(-40, 40),
          vx: between(-320, 320),
          vy: between(-620, -180),
          spin: between(0, 6),
          turn: between(-8, 8),
          w: between(5, 9),
          h: between(8, 13),
          round: r.nextDouble() < 0.3,
          color: colors[r.nextInt(colors.length)],
        ),
    ];
  }
}

class ConfettiPiece {
  final double dx, vx, vy, spin, turn, w, h;
  final bool round;
  final Color color;
  const ConfettiPiece({
    required this.dx,
    required this.vx,
    required this.vy,
    required this.spin,
    required this.turn,
    required this.w,
    required this.h,
    required this.round,
    required this.color,
  });
}

/// What the screens share about the moment you tick something off: the
/// line under a habit, a habit you've just added, tasks being crossed out,
/// and confetti. Owned by the app, which disposes it (and its timers).
class Celebrations extends ChangeNotifier {
  final LocalStore store;
  Celebrations(this.store);

  /// The line under the habit you just ticked off.
  CheerNote? cheer;

  /// A habit you've just added, welcomed until you first tick it.
  String? welcomeHabit;

  /// Confetti for a big moment, while it falls.
  ConfettiBurst? confetti;

  /// Tasks just ticked off, and the group and place they were in: they
  /// stay there, crossed out, for a moment before moving to Finished.
  final Map<String, ({TaskGroup group, int index})> crossing = {};

  final Map<String, int> _pops = {};
  final List<Timer> _timers = [];
  int _seq = 0;

  /// Goes up each time a habit is ticked off today, to play its pop.
  int pops(String habitId) => _pops[habitId] ?? 0;

  /// The line under a habit: what ticking it off just meant, or a welcome
  /// if you've just added it.
  String? noteFor(Habit habit) => cheer?.habitId == habit.id
      ? cheer!.text
      : welcomeHabit == habit.id
      ? Cheer.welcome(habit)
      : null;

  /// Settings → Tick sound. On unless you turn it off. Kept per device.
  bool get soundOn => store.meta('tickSound') != '0';
  set soundOn(bool on) {
    store.setMeta('tickSound', on ? '1' : '0');
    notifyListeners();
  }

  /// Ticks a habit off for today and celebrates it.
  void tickHabit(Repo repo, Habit habit) {
    final today = repo.today;
    final missedBefore = repo.missedLastTime(habit);
    repo.setHabitDone(habit.id, today, true);
    final h = repo.habit(habit.id) ?? habit;
    final streak = h.isQuit ? repo.daysClean(h) : repo.streak(h);
    final progress = repo.todayProgress();
    final dayDone = progress.total > 0 && progress.done == progress.total;
    final milestone = Cheer.isMilestone(streak);
    if (welcomeHabit == h.id) welcomeHabit = null;
    _pops[h.id] = pops(h.id) + 1;
    _playTick();
    final id = ++_seq;
    cheer = (
      habitId: h.id,
      text: Cheer.line(h, streak: streak, missedBefore: missedBefore),
      id: id,
    );
    _after(const Duration(milliseconds: 4500), () {
      if (cheer?.id == id) cheer = null;
    });
    if (dayDone) {
      _throw(
        ConfettiBurst(
          colors: [for (final x in repo.habits) Color(x.color), Colors.amber],
          big: true,
        ),
      );
    } else if (milestone) {
      _throw(
        ConfettiBurst(
          colors: [Color(h.color), Colors.amber, Color(h.color)],
          big: false,
        ),
      );
    }
    notifyListeners();
  }

  /// Unticks today, quietly.
  void untickHabit(Repo repo, Habit habit) {
    repo.setHabitDone(habit.id, repo.today, false);
    if (cheer?.habitId == habit.id) {
      cheer = null;
      notifyListeners();
    }
  }

  /// Ticks a task off. It's saved as done straight away, and stays crossed
  /// out where it was for a moment before moving to Finished.
  void finishTask(Repo repo, TaskItem task) {
    final group = [
      TaskGroup.today,
      TaskGroup.upcoming,
      TaskGroup.someday,
    ].where((g) => repo.tasksIn(g).any((t) => t.id == task.id)).firstOrNull;
    final open = repo.tasksIn(TaskGroup.today);
    final lastOfToday = open.length == 1 && open.single.id == task.id;
    if (group != null) {
      // Its place in the list as shown, counting tasks still being crossed
      // out above it, so quick ticks keep their order.
      var index = repo.tasksIn(group).indexWhere((t) => t.id == task.id);
      final earlier = [
        for (final c in crossing.values)
          if (c.group == group) c.index,
      ]..sort();
      for (final at in earlier) {
        if (at <= index) index++;
      }
      crossing[task.id] = (group: group, index: index);
    }
    repo.setTaskDone(task.id, true);
    _after(const Duration(milliseconds: 700), () => crossing.remove(task.id));
    if (lastOfToday) {
      _throw(
        ConfettiBurst(
          colors: const [Colors.green, Colors.amber, Colors.blue, Colors.pink],
          big: false,
        ),
      );
    }
    _playTick();
    notifyListeners();
  }

  /// A habit you've just added: its icon pops in, a note welcomes you, and
  /// today's circle breathes until you tick it.
  void welcome(String habitId) {
    welcomeHabit = habitId;
    notifyListeners();
  }

  void _throw(ConfettiBurst burst) {
    confetti = burst;
    _after(const Duration(milliseconds: 2600), () {
      if (confetti == burst) confetti = null;
    });
  }

  /// Runs [then] after [delay], then redraws. Cancelled if the app closes.
  void _after(Duration delay, VoidCallback then) {
    late final Timer timer;
    timer = Timer(delay, () {
      _timers.remove(timer);
      then();
      notifyListeners();
    });
    _timers.add(timer);
  }

  /// Never lets a problem with the sound (or reading its setting) get in
  /// the way of ticking something off.
  void _playTick() {
    try {
      if (soundOn) TickSound.play();
    } catch (_) {}
  }

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    super.dispose();
  }
}

/// The soft tick, made by tool/make_tick_sound.py (the same file as the
/// Apple app). Played with what the system already has, so there's nothing
/// extra to install: Windows' own PlaySound, and on Linux whichever of
/// PipeWire, PulseAudio or ALSA's players is there. Elsewhere (and in tests)
/// it stays quiet.
abstract final class TickSound {
  static final String _path = [
    File(Platform.resolvedExecutable).parent.path,
    'data',
    'flutter_assets',
    'assets',
    'sounds',
    'tick.wav',
  ].join(Platform.pathSeparator);

  static String? _linuxPlayer;
  static bool _unavailable = false;

  static void play() {
    if (_unavailable) return;
    try {
      if (Platform.isWindows) {
        _playWindows();
      } else if (Platform.isLinux) {
        unawaited(_playLinux());
      }
    } catch (_) {
      _unavailable = true;
    }
  }

  static int Function(Pointer<Utf16>, int, int)? _playSound;

  static void _playWindows() {
    _playSound ??= DynamicLibrary.open('winmm.dll')
        .lookupFunction<
          Int32 Function(Pointer<Utf16>, IntPtr, Uint32),
          int Function(Pointer<Utf16>, int, int)
        >('PlaySoundW');
    const sndAsync = 0x0001, sndNoDefault = 0x0002, sndFilename = 0x00020000;
    final path = _path.toNativeUtf16();
    try {
      _playSound!(path, 0, sndAsync | sndNoDefault | sndFilename);
    } finally {
      // PlaySound has read the name by the time it returns.
      calloc.free(path);
    }
  }

  static Future<void> _playLinux() async {
    for (final player in [?_linuxPlayer, 'pw-play', 'paplay', 'aplay']) {
      try {
        final args = player == 'aplay' ? ['-q', _path] : [_path];
        final process = await Process.start(player, args);
        unawaited(process.stdout.drain<void>());
        unawaited(process.stderr.drain<void>());
        // Remembered only once it has actually played, so a player that's
        // installed but can't play (no sound server) gives way to the next.
        if (await process.exitCode == 0) {
          _linuxPlayer = player;
          return;
        }
      } on ProcessException {
        // Not installed: try the next one.
      }
      if (player == _linuxPlayer) _linuxPlayer = null;
    }
    _unavailable = true;
  }
}

/// Whether to keep motion to a minimum (the system's "reduce animations").
bool reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Squishes and springs back a little too far, with a ring of colour and a
/// few dots flying out, each time [trigger] goes up. [playOnMount] plays it
/// once when it first appears (a habit you've just added).
class PopBurst extends StatefulWidget {
  final int trigger;
  final Color color;

  /// The size of the circle it comes out of.
  final double size;
  final bool big;
  final bool playOnMount;
  final Widget child;
  const PopBurst({
    super.key,
    required this.trigger,
    required this.color,
    required this.size,
    this.big = false,
    this.playOnMount = false,
    required this.child,
  });

  @override
  State<PopBurst> createState() => _PopBurstState();
}

class _PopBurstState extends State<PopBurst>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );

  static final _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 0.8,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 18,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 0.8,
        end: 1.22,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 27,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.22,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.elasticOut)),
      weight: 55,
    ),
  ]);

  @override
  void initState() {
    super.initState();
    if (widget.playOnMount) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _play());
    }
  }

  @override
  void didUpdateWidget(PopBurst old) {
    super.didUpdateWidget(old);
    if (widget.trigger > old.trigger) _play();
  }

  void _play() {
    if (!mounted || reduceMotion(context)) return;
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    child: widget.child,
    builder: (context, child) => CustomPaint(
      foregroundPainter: _BurstPainter(
        progress: _c.value,
        color: widget.color,
        size: widget.size,
        big: widget.big,
      ),
      child: Transform.scale(
        scale: _c.isAnimating ? _scale.transform(_c.value) : 1,
        child: child,
      ),
    ),
  );
}

class _BurstPainter extends CustomPainter {
  final double progress;
  final Color color;
  final double size;
  final bool big;
  const _BurstPainter({
    required this.progress,
    required this.color,
    required this.size,
    required this.big,
  });

  @override
  void paint(Canvas canvas, Size box) {
    final p = progress;
    if (p <= 0 || p >= 1) return;
    final centre = box.center(Offset.zero);
    canvas.drawCircle(
      centre,
      size / 2 * (0.8 + 1.4 * p),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color.withValues(alpha: 0.9 * (1 - p)),
    );
    final count = big ? 14 : 10;
    final dot = Paint()..color = color.withValues(alpha: 1 - p * p);
    for (var i = 0; i < count; i++) {
      final angle = i / count * 2 * math.pi + (i.isEven ? 0.12 : -0.1);
      final reach = size * (big ? 1.5 : 1.1) * (i.isEven ? 1 : 0.8) * p;
      final r = (i.isEven ? 3.0 : 2.0) * (1 - 0.7 * p);
      canvas.drawCircle(
        centre + Offset(math.cos(angle) * reach, math.sin(angle) * reach),
        r,
        dot,
      );
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) =>
      old.progress != progress || old.color != color;
}

/// A soft ring that breathes around today's circle on a habit you've just
/// added, until you tick it for the first time.
class InviteRing extends StatefulWidget {
  final Color color;
  final double size;
  const InviteRing({super.key, required this.color, required this.size});

  @override
  State<InviteRing> createState() => _InviteRingState();
}

class _InviteRingState extends State<InviteRing>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _c.value = 0.6;
    } else if (!_c.isAnimating && _c.value == 0) {
      // A few slow breaths, then it rests as a soft ring.
      _c
          .repeat(reverse: true, count: 6)
          .whenComplete(() => mounted ? _c.animateTo(0.6) : null);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = Curves.easeInOut.transform(_c.value);
        return Transform.scale(
          scale: 0.86 + 0.2 * t,
          child: Container(
            width: widget.size + 10,
            height: widget.size + 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: widget.color.withValues(alpha: 0.75 * t),
                width: 2,
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// How many of today's habits are done, as a ring that fills up.
class TodayRing extends StatelessWidget {
  final int done;
  final int total;
  final double size;
  final bool showsCount;
  const TodayRing({
    super.key,
    required this.done,
    required this.total,
    this.size = 44,
    this.showsCount = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fraction = total == 0 ? 0.0 : done / total;
    return Semantics(
      label: '$done of $total habits done today',
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: fraction),
        duration: reduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 700),
        curve: Curves.easeOutBack,
        builder: (context, value, _) => SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _RingPainter(
              fraction: value.clamp(0, 1),
              track: theme.colorScheme.surfaceContainerHighest,
              fill: Colors.green,
              width: size * 0.12,
            ),
            child: showsCount
                ? Center(
                    child: RollingText(
                      '$done/$total',
                      value: done,
                      style: TextStyle(
                        fontSize: size * 0.28,
                        fontWeight: FontWeight.bold,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double fraction;
  final Color track, fill;
  final double width;
  const _RingPainter({
    required this.fraction,
    required this.track,
    required this.fill,
    required this.width,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(width / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, 2 * math.pi, false, paint..color = track);
    if (fraction > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * fraction,
        false,
        paint..color = fill,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction || old.track != track;
}

/// Text that rolls up to its new value (or down, when it goes down).
class RollingText extends StatelessWidget {
  final String text;

  /// The number it shows, to tell up from down.
  final int value;
  final TextStyle? style;
  const RollingText(this.text, {super.key, required this.value, this.style});

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: reduceMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 380),
    switchInCurve: Curves.easeOutBack,
    switchOutCurve: Curves.easeIn,
    transitionBuilder: (child, animation) {
      final incoming = child.key == ValueKey(text);
      final from = incoming ? const Offset(0, 0.8) : const Offset(0, -0.8);
      return ClipRect(
        child: SlideTransition(
          position: Tween(begin: from, end: Offset.zero).animate(animation),
          child: FadeTransition(opacity: animation, child: child),
        ),
      );
    },
    child: Text(text, key: ValueKey(text), style: style),
  );
}

/// A task's title being crossed out: the line draws across from the left.
class StrikingText extends StatelessWidget {
  final String text;
  final int? maxLines;
  const StrikingText(this.text, {super.key, this.maxLines});

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outline;
    final style = DefaultTextStyle.of(context).style.copyWith(color: outline);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: reduceMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 380),
      curve: Curves.easeOut,
      builder: (context, t, _) => CustomPaint(
        foregroundPainter: _StrikePainter(
          text: text,
          style: style,
          maxLines: maxLines,
          amount: t,
          textScaler: MediaQuery.textScalerOf(context),
          direction: Directionality.of(context),
        ),
        child: Text(text, maxLines: maxLines, style: style),
      ),
    );
  }
}

/// Draws a line through each line of [text], [amount] of the way across.
class _StrikePainter extends CustomPainter {
  final String text;
  final TextStyle style;
  final int? maxLines;
  final double amount;
  final TextScaler textScaler;
  final TextDirection direction;
  const _StrikePainter({
    required this.text,
    required this.style,
    required this.maxLines,
    required this.amount,
    required this.textScaler,
    required this.direction,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (amount <= 0) return;
    final layout = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: maxLines,
      textDirection: direction,
      textScaler: textScaler,
    )..layout(maxWidth: size.width);
    final paint = Paint()
      ..color = style.color ?? const Color(0xFF888888)
      ..strokeWidth = 1.5;
    for (final line in layout.computeLineMetrics()) {
      final y = line.baseline - line.ascent * 0.32;
      canvas.drawLine(
        Offset(line.left, y),
        Offset(line.left + line.width * amount, y),
        paint,
      );
    }
    layout.dispose();
  }

  @override
  bool shouldRepaint(_StrikePainter old) =>
      old.amount != amount || old.text != text || old.style != style;
}

/// Confetti over the whole window when a burst is set. Doesn't take taps.
class ConfettiLayer extends StatefulWidget {
  final Celebrations celebrations;
  const ConfettiLayer({super.key, required this.celebrations});

  @override
  State<ConfettiLayer> createState() => _ConfettiLayerState();
}

class _ConfettiLayerState extends State<ConfettiLayer>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  ConfettiBurst? _showing;

  /// The last burst started, so an unrelated redraw never replays it.
  ConfettiBurst? _handled;

  @override
  void initState() {
    super.initState();
    widget.celebrations.addListener(_changed);
  }

  void _changed() {
    final burst = widget.celebrations.confetti;
    if (burst == null || burst == _handled) return;
    _handled = burst;
    if (reduceMotion(context)) return;
    setState(() => _showing = burst);
    _c.forward(from: 0).whenComplete(() {
      if (mounted && _showing == burst) setState(() => _showing = null);
    });
  }

  @override
  void dispose() {
    widget.celebrations.removeListener(_changed);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final burst = _showing;
    if (burst == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => CustomPaint(
            size: Size.infinite,
            painter: _ConfettiPainter(burst, _c.value * 2.4),
          ),
        ),
      ),
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  final ConfettiBurst burst;

  /// Seconds since it was thrown.
  final double t;
  const _ConfettiPainter(this.burst, this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final fade = math.max(0.0, 1 - math.pow(t / 2.4, 2)).toDouble();
    final origin = Offset(
      size.width / 2,
      size.height * (burst.big ? 0.2 : 0.3),
    );
    // Thrown up and out, slowed by the air, then pulled down.
    final drag = (1 - math.exp(-1.6 * t)) / 1.6;
    for (final p in burst.pieces) {
      final x = origin.dx + p.dx + p.vx * drag;
      final y = origin.dy + p.vy * drag + 250 * t * t;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(p.spin + p.turn * t);
      final h = math.max(1.0, p.h * math.cos(p.turn * t * 2).abs());
      final rect = Rect.fromCenter(center: Offset.zero, width: p.w, height: h);
      final paint = Paint()..color = p.color.withValues(alpha: fade);
      if (p.round) {
        canvas.drawOval(rect, paint);
      } else {
        canvas.drawRect(rect, paint);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.t != t;
}
