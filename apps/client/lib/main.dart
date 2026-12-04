import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'cli.dart';
import 'data/focus_controller.dart';
import 'data/local_store.dart';
import 'data/reminders.dart';
import 'data/repo.dart';
import 'data/sync_engine.dart';
import 'data/updater.dart';
import 'platform/platform.dart';
import 'ui/celebrations.dart';
import 'ui/common.dart';
import 'ui/onboarding.dart';
import 'ui/shell.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // `openhabits summary` and the like answer and quit before the window
  // shows: the window only appears once the first frame is drawn.
  if (!kIsWeb) {
    if (await runCommand(args) case final status?) {
      await stdout.flush();
      exit(status);
    }
  }
  // In a browser, only one tab can use the database at a time.
  if (!await claimThisWindow()) return runApp(const OpenElsewhere());
  // The data folder, on a computer. A browser keeps the database itself.
  final dir = kIsWeb ? null : await getApplicationSupportDirectory();
  await dir?.create(recursive: true);
  final store = LocalStore(
    await openAppDatabase(dir == null ? null : '${dir.path}/data.sqlite'),
  );
  // Picks up changes an `openhabits` command made to the database, so they
  // show here and sync.
  Timer.periodic(
    const Duration(seconds: 2),
    (_) => store.reloadIfChangedElsewhere(),
  );
  final repo = Repo(store);
  final sync = SyncEngine(store)..start();
  final reminders = Reminders.supported ? (Reminders(repo)..start()) : null;
  final updater = dir == null ? null : Updater.forThisCopy(store, dir)
    ?..start();
  runApp(
    App(
      repo: repo,
      sync: sync,
      focus: FocusController(repo),
      reminders: reminders,
      updater: updater,
    ),
  );
}

class App extends StatefulWidget {
  final Repo repo;
  final SyncEngine sync;
  final FocusController focus;
  final Reminders? reminders;
  final Updater? updater;
  const App({
    super.key,
    required this.repo,
    required this.sync,
    required this.focus,
    this.reminders,
    this.updater,
  });

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> with WidgetsBindingObserver {
  late final nav = AppNav(widget.repo.store);
  late final celebrations = Celebrations(widget.repo.store);

  /// The device's own colour, for the "System" accent: the accent colour
  /// on Windows.
  Color? systemColor;

  /// Looks for a new day starting, so "Today" moves on by itself.
  late final Timer _dayWatch;

  /// Installs a downloaded update as the app closes, when automatic
  /// updates are on.
  AppLifecycleListener? _exitWatch;

  @override
  void initState() {
    super.initState();
    _loadSystemColor();
    WidgetsBinding.instance.addObserver(this);
    _dayWatch = Timer.periodic(
      const Duration(seconds: 5),
      (_) => widget.repo.checkNewDay(),
    );
    if (widget.updater case final updater?) {
      _exitWatch = AppLifecycleListener(
        onExitRequested: () async {
          await updater.installOnExit();
          return ui.AppExitResponse.exit;
        },
      );
    }
  }

  // Coming back to the app, perhaps the next morning: show the new day
  // straight away.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) widget.repo.checkNewDay();
  }

  Future<void> _loadSystemColor() async {
    try {
      final palette = await DynamicColorPlugin.getCorePalette();
      final accent = palette != null
          ? Color(palette.primary.get(40))
          : await DynamicColorPlugin.getAccentColor();
      if (accent != null && mounted) setState(() => systemColor = accent);
    } catch (_) {
      // Not available here (tests, older systems): use the default.
    }
  }

  @override
  void dispose() {
    _dayWatch.cancel();
    _exitWatch?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    nav.dispose();
    celebrations.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([nav.accent, nav.appearance]),
    builder: (context, _) {
      final chosen = accentChoices.where((c) => c.$1 == nav.accent.value);
      final seed = chosen.isNotEmpty
          ? chosen.first.$3
          : systemColor ?? const Color(0xFF4772FA);
      return AppScope(
        repo: widget.repo,
        sync: widget.sync,
        focus: widget.focus,
        nav: nav,
        celebrations: celebrations,
        reminders: widget.reminders,
        updater: widget.updater,
        child: MaterialApp(
          title: 'OpenHabits',
          debugShowCheckedModeBanner: false,
          theme: _theme(seed, Brightness.light),
          darkTheme: _theme(seed, Brightness.dark),
          themeMode: switch (nav.appearance.value) {
            'light' => ThemeMode.light,
            'dark' => ThemeMode.dark,
            _ => ThemeMode.system,
          },
          home: _Root(store: widget.repo.store),
          // Confetti falls over everything, and never blocks a tap.
          builder: (context, child) => Stack(
            children: [
              child!,
              Positioned.fill(child: ConfettiLayer(celebrations: celebrations)),
            ],
          ),
        ),
      );
    },
  );
}

ThemeData _theme(Color seed, Brightness brightness) {
  final base = _baseTheme(seed, brightness);
  // Thin line icons, closer to the Mac's than Material's classic ones. Only
  // the weight changes: the theme's icon colour has to stay, or icons
  // without a colour of their own (like the Settings gear) turn black.
  return base.copyWith(iconTheme: base.iconTheme.copyWith(weight: iconWeight));
}

ThemeData _baseTheme(Color seed, Brightness brightness) => ThemeData(
  colorSchemeSeed: seed,
  brightness: brightness,
  // The spreading "ripple" on tap is an Android convention; on a computer
  // it looks like a glitch, so only hover and press highlights are kept.
  splashFactory: NoSplash.splashFactory,
  // Draws country flags, which Windows' emoji font doesn't have.
  fontFamilyFallback: const [flagFontFamily],
  // Nothing pops up when the pointer rests on something. The labels are
  // still there for screen readers, and a long press still shows them on a
  // touch screen. (Hiding tooltips outright would take the labels too.)
  tooltipTheme: const TooltipThemeData(waitDuration: hoverNever),
);

/// The line weight of the app's Material Symbols: light, like the Mac's.
const double iconWeight = 300;

/// Long enough that a hover label never appears.
const hoverNever = Duration(days: 365);

/// Shown in a second browser tab: two tabs changing the same habits at once
/// would overwrite each other.
class OpenElsewhere extends StatelessWidget {
  const OpenElsewhere({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'OpenHabits',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(brightness: Brightness.light),
    darkTheme: ThemeData(brightness: Brightness.dark),
    home: Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: const Text(
              'OpenHabits is already open in another tab. Use that one, or '
              'close it and reload this page, so your habits are only '
              'changed in one place.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    ),
  );
}

/// Shows the setup wizard until it has been completed on this device.
class _Root extends StatefulWidget {
  final LocalStore store;
  const _Root({required this.store});

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  late bool onboarded = widget.store.meta('onboarded') != null;

  @override
  Widget build(BuildContext context) => onboarded
      ? const Shell()
      : Onboarding(onDone: () => setState(() => onboarded = true));
}
