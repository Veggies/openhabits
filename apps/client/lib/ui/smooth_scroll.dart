import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

/// How long the list takes to glide to where a mouse-wheel notch points.
const wheelGlideDuration = Duration(milliseconds: 320);

/// A scroll controller that glides on each mouse-wheel notch instead of
/// jumping the whole distance in one frame, which is what Flutter does on
/// Windows and Linux. Quick notches add up into one movement. Trackpads,
/// dragging and the scrollbar are unchanged, and the list jumps as before
/// when the system asks for less motion.
class SmoothScrollController extends ScrollController {
  SmoothScrollController({super.initialScrollOffset, super.debugLabel});

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _GlidingScrollPosition(
    physics: physics,
    context: context,
    initialPixels: initialScrollOffset,
    keepScrollOffset: keepScrollOffset,
    oldPosition: oldPosition,
    debugLabel: debugLabel,
  );
}

class _GlidingScrollPosition extends ScrollPositionWithSingleContext {
  _GlidingScrollPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
  });

  /// Where the current glide is heading, so the next notch carries on from
  /// there rather than from wherever the list has got to so far.
  double? _target;

  /// The glide heading for [_target].
  _WheelGlide? _glide;

  @override
  void pointerScroll(double delta) {
    final reduceMotion =
        MediaQuery.maybeDisableAnimationsOf(context.notificationContext!) ??
        false;
    if (delta == 0.0 || reduceMotion) {
      _target = null;
      super.pointerScroll(delta);
      return;
    }
    final gliding = _target != null && activity is _WheelGlide;
    final from = gliding ? _target! : pixels;
    final to = (from + delta).clamp(minScrollExtent, maxScrollExtent);
    if (to == from) return;
    _target = to;
    final glide = _WheelGlide(
      this,
      from: pixels,
      to: to,
      duration: wheelGlideDuration,
      curve: Curves.easeOutCubic,
      vsync: context.vsync,
    );
    _glide = glide;
    beginActivity(glide);
    // Only the latest glide clears the target. One that a newer notch has
    // replaced finishes later, and mustn't forget where that one's going.
    glide.done.whenComplete(() {
      if (identical(_glide, glide)) {
        _glide = null;
        _target = null;
      }
    });
    updateUserScrollDirection(
      delta > 0 ? ScrollDirection.reverse : ScrollDirection.forward,
    );
  }
}

/// A wheel glide. Unlike Flutter's own scroll animation, it lets clicks and
/// wheel notches through to what's in the list while it moves, so you can
/// click a row or scroll a list inside the page straight after a notch.
/// Dragging still stops it, as before.
class _WheelGlide extends DrivenScrollActivity {
  _WheelGlide(
    super.delegate, {
    required super.from,
    required super.to,
    required super.duration,
    required super.curve,
    required super.vsync,
  });

  @override
  bool get shouldIgnorePointer => false;
}

/// Gives [builder] a [SmoothScrollController] for its scroll view, and
/// disposes of it when the view goes away.
class SmoothScroll extends StatefulWidget {
  final Widget Function(BuildContext context, ScrollController controller)
  builder;
  const SmoothScroll({super.key, required this.builder});

  @override
  State<SmoothScroll> createState() => _SmoothScrollState();
}

class _SmoothScrollState extends State<SmoothScroll> {
  final _controller = SmoothScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _controller);
}
