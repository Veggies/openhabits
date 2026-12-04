import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/updater.dart';

/// A small bar floating at the bottom of the window when a new version is
/// out, with "Not now" and "Update". It also shows the download and install
/// you started from it.
class UpdateBar extends StatelessWidget {
  final Updater updater;
  const UpdateBar({super.key, required this.updater});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updater,
    builder: (context, _) {
      final release = updater.release;
      final shown = updater.showsBar && release != null;
      // The page above grows and shrinks smoothly as the bar comes and goes.
      return AnimatedSize(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 0.4),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: shown
              ? _Bar(updater: updater, release: release)
              : const SizedBox.shrink(),
        ),
      );
    },
  );
}

class _Bar extends StatelessWidget {
  final Updater updater;
  final Release release;
  const _Bar({required this.updater, required this.release});

  Future<void> _update() async {
    if (!await updater.updateNow()) {
      // This copy can't replace itself (say, it was unzipped rather than
      // installed), so get the new version from GitHub instead.
      await launchUrl(release.page);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final version = release.version;
    final notNow = TextButton(
      onPressed: updater.dismiss,
      child: const Text('Not now'),
    );
    final (String text, List<Widget> actions) = switch (updater.stage) {
      UpdateStage.downloading => ('Downloading OpenHabits $version…', []),
      UpdateStage.installing => (
        'Installing OpenHabits $version. It will open again in a moment.',
        [],
      ),
      UpdateStage.failed => (
        updater.error ?? "The update didn't work. You can try again.",
        [
          notNow,
          // In case it keeps failing, the download page always works.
          TextButton(
            onPressed: () => launchUrl(release.page),
            child: const Text('Open GitHub'),
          ),
          FilledButton(onPressed: _update, child: const Text('Try again')),
        ],
      ),
      UpdateStage.ready when updater.automatic => (
        "OpenHabits $version is ready. It'll install the next time you close the app.",
        [
          notNow,
          FilledButton(onPressed: _update, child: const Text('Restart now')),
        ],
      ),
      _ => (
        "OpenHabits $version is out. Update whenever you're ready.",
        [notNow, FilledButton(onPressed: _update, child: const Text('Update'))],
      ),
    };
    final busy =
        updater.stage == UpdateStage.downloading ||
        updater.stage == UpdateStage.installing;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Material(
          elevation: 6,
          color: theme.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                child: Row(
                  children: [
                    Icon(
                      updater.stage == UpdateStage.failed
                          ? Symbols.error
                          : Symbols.download,
                      color: updater.stage == UpdateStage.failed
                          ? theme.colorScheme.error
                          : theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(text)),
                    for (final action in actions) ...[
                      const SizedBox(width: 8),
                      action,
                    ],
                    // Keeps the bar the same height while buttons come and go.
                    if (actions.isEmpty) const SizedBox(height: 40),
                  ],
                ),
              ),
              if (busy)
                LinearProgressIndicator(
                  value: updater.stage == UpdateStage.downloading
                      ? updater.progress
                      : null,
                  minHeight: 3,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
