import 'package:material_ui/material_ui.dart';

/// A switch between a few options, drawn like the Mac's: the options sit in
/// a soft rounded track, and the chosen one rides on a raised pill that
/// slides across when you pick another. Every option is as wide as the
/// widest, unless [expand] stretches the control to fill its space.
class MacSegmented<T> extends StatelessWidget {
  /// Each option's value and label.
  final List<(T, String)> segments;

  /// The chosen option, or null for none (such as no tab while Settings is
  /// open).
  final T? selected;
  final ValueChanged<T> onChanged;
  final bool expand;

  const MacSegmented({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.expand = false,
  });

  static const _height = 30.0;
  static const _inset = 3.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final track = Color.alphaBlend(
      scheme.onSurface.withValues(alpha: dark ? 0.1 : 0.07),
      scheme.surface,
    );
    final pill = dark
        ? Color.alphaBlend(
            scheme.onSurface.withValues(alpha: 0.22),
            scheme.surface,
          )
        : Colors.white;
    final index = segments.indexWhere((s) => s.$1 == selected);
    final n = segments.length;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    Widget row = Stack(
      // The options fill the track's height, so the whole pill is clickable.
      fit: StackFit.expand,
      children: [
        if (index >= 0)
          Positioned.fill(
            child: AnimatedAlign(
              alignment: Alignment(n == 1 ? 0 : -1 + 2 * index / (n - 1), 0),
              duration: still
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: FractionallySizedBox(
                widthFactor: 1 / n,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: pill,
                    borderRadius: BorderRadius.circular(_height),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: dark ? 0.3 : 0.15,
                        ),
                        blurRadius: 3,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        Row(
          children: [
            for (final (i, (value, label)) in segments.indexed)
              Expanded(
                child: _Segment(
                  label: label,
                  on: i == index,
                  onTap: () => onChanged(value),
                ),
              ),
          ],
        ),
      ],
    );
    if (!expand) row = IntrinsicWidth(child: row);

    // At least 30 high, and taller when bigger text needs the room.
    return IntrinsicHeight(
      child: Container(
        constraints: const BoxConstraints(minHeight: _height),
        padding: const EdgeInsets.all(_inset),
        decoration: BoxDecoration(
          color: track,
          borderRadius: BorderRadius.circular(_height),
        ),
        child: row,
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback onTap;
  const _Segment({required this.label, required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(MacSegmented._height),
          hoverColor: on ? Colors.transparent : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: on ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
