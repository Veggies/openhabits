import 'dart:io';

import 'package:core/core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:url_launcher/url_launcher.dart';

import '../data/sync_engine.dart';
import '../data/updater.dart';
import 'common.dart';
import 'sync_status.dart';
import 'connect.dart';
import 'mcp_page.dart';
import 'onboarding.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      // Opened from the gear on Habits, it keeps its back arrow even if the
      // window is then widened; as a tab in a wide window it needs none.
      appBar: isWide(context) && !Navigator.of(context).canPop()
          ? null
          : AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: Listenable.merge([scope.sync, scope.repo.store]),
        builder: (context, _) {
          final sync = scope.sync;
          final repo = scope.repo;
          final account = sync.account;
          final signedIn = sync.isConfigured && account != null;

          Widget section(String title) => Padding(
            padding: const EdgeInsets.fromLTRB(4, 28, 4, 8),
            child: Text(title, style: theme.textTheme.titleMedium),
          );

          return CenteredListView(
            maxWidth: 560,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
            children: [
              section('Account'),
              if (signedIn) ...[
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: CircleAvatar(
                          child: Text(
                            account.username.substring(0, 1).toUpperCase(),
                          ),
                        ),
                        title: Text('Signed in as ${account.username}'),
                        trailing: SyncStatusButton(sync: sync),
                      ),
                      if (sync.status == SyncStatus.error &&
                          sync.lastError != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: Text(
                            sync.lastError!,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Symbols.qr_code_2),
                        title: const Text('Add a device'),
                        subtitle: const Text(
                          'Show a QR code to sign in your phone or another computer',
                        ),
                        onTap: () => showAddDevice(context),
                      ),
                      ListTile(
                        leading: const Icon(Symbols.password),
                        title: const Text('Change password'),
                        onTap: () => _changePassword(context, sync),
                      ),
                      if (account.isOwner)
                        ListTile(
                          leading: const Icon(Symbols.dns),
                          title: const Text('Server settings'),
                          subtitle: const Text(
                            'Remote access, people and sign-in options',
                          ),
                          trailing: const Icon(Symbols.open_in_new, size: 18),
                          onTap: () => launchUrl(Uri.parse(sync.setupPageUrl!)),
                        ),
                      ListTile(
                        leading: const Icon(Symbols.logout),
                        title: const Text('Sign out'),
                        onTap: () => sync.signOut(),
                      ),
                    ],
                  ),
                ),
                if (repo.store.pendingCount case final n when n > 0)
                  Text(
                    '$n change${n == 1 ? '' : 's'} waiting to upload',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.outline,
                    ),
                  ),
              ] else
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          sync.status == SyncStatus.signedOut
                              ? 'You were signed out. Sign in again to keep syncing.'
                              : "Everything works on this device as it is. If you'd like your other devices to stay in sync, connect to your server.",
                        ),
                        const SizedBox(height: 16),
                        ConnectForm(onSignedIn: (_) {}),
                      ],
                    ),
                  ),
                ),
              if (signedIn && account.isOwner) ...[
                section('People'),
                const _People(),
              ],
              section('Reminders'),
              const _RemindersCard(),
              section('AI tools'),
              Card(
                child: ListTile(
                  leading: const Icon(Symbols.hub),
                  title: const Text('MCP server'),
                  subtitle: Text(
                    signedIn
                        ? 'Let AI tools like Gemini CLI or Claude Code read and update your habits.'
                        : 'Connect to your server first, above.',
                  ),
                  enabled: signedIn,
                  trailing: const Icon(Symbols.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const McpPage()),
                  ),
                ),
              ),
              section('Habits'),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      title: const Text('Week starts on'),
                      trailing: MacSegmented<int>(
                        segments: const [
                          (DateTime.sunday, 'Sunday'),
                          (DateTime.monday, 'Monday'),
                        ],
                        selected: repo.weekStart,
                        onChanged: (d) => repo.setPrefs({'weekStart': d}),
                      ),
                    ),
                    ListTile(
                      leading: const Icon(Symbols.event),
                      title: const Text('Show habits in your calendar app'),
                      subtitle: Text(
                        signedIn
                            ? 'Habits with a time show up in Apple, Google or Outlook Calendar.'
                            : 'Connect to your server first, above.',
                      ),
                      enabled: signedIn,
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (_) => const _CalendarLinkDialog(),
                      ),
                    ),
                    const _AppearancePicker(),
                    const _AccentPicker(),
                    const _TickSoundSwitch(),
                    ListTile(
                      leading: const Icon(Symbols.auto_awesome),
                      title: const Text('Show the tour again'),
                      subtitle: const Text(
                        'A quick look at everything OpenHabits can do, with the option to build a habit step by step.',
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          fullscreenDialog: true,
                          builder: (route) => Onboarding(
                            replay: true,
                            onDone: () => Navigator.of(route).pop(),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (scope.updater case final updater?) ...[
                section('Updates'),
                _UpdatesCard(updater: updater),
              ],
            ],
          );
        },
      ),
    );
  }

  Future<void> _changePassword(BuildContext context, SyncEngine sync) async {
    final current = TextEditingController();
    final next = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Change password'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: current,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Current password'),
            ),
            TextField(
              controller: next,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'New password',
                helperText: 'At least 8 characters',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Change'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await _guard(
        context,
        () => sync.changePassword(current.text, next.text),
        success: 'Password changed.',
      );
    }
  }
}

/// Runs [action], showing its error (or [success]) in a snackbar.
Future<void> _guard(
  BuildContext context,
  Future<void> Function() action, {
  String? success,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
    if (success != null) {
      messenger.showSnackBar(SnackBar(content: Text(success)));
    }
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('$e')));
  }
}

/// The owner's household list: add and remove people.
class _People extends StatefulWidget {
  const _People();

  @override
  State<_People> createState() => _PeopleState();
}

class _PeopleState extends State<_People> {
  late Future<List<Account>> _people = AppScope.read(context).sync.people();

  void _reload() =>
      setState(() => _people = AppScope.read(context).sync.people());

  @override
  Widget build(BuildContext context) {
    final sync = AppScope.of(context).sync;
    return Card(
      child: FutureBuilder(
        future: _people,
        builder: (context, snapshot) => Column(
          children: [
            if (snapshot.hasError)
              ListTile(title: Text('${snapshot.error}'))
            else if (!snapshot.hasData)
              const Padding(
                padding: EdgeInsets.all(16),
                child: LinearProgressIndicator(),
              )
            else
              for (final p in snapshot.data!)
                ListTile(
                  leading: const Icon(Symbols.person),
                  title: Text(p.username),
                  subtitle: p.isOwner ? const Text('Owner') : null,
                  trailing: p.isOwner
                      ? null
                      : IconButton(
                          tooltip: 'Remove ${p.username}',
                          icon: const Icon(Symbols.person_remove),
                          onPressed: () async {
                            final confirmed = await showDialog<bool>(
                              context: context,
                              builder: (context) => AlertDialog(
                                title: Text('Remove ${p.username}?'),
                                content: const Text(
                                  "This deletes their account and everything they've saved on this server.",
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(context, false),
                                    child: const Text('Cancel'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.pop(context, true),
                                    child: const Text('Remove'),
                                  ),
                                ],
                              ),
                            );
                            if (confirmed == true && context.mounted) {
                              await _guard(
                                context,
                                () => sync.removePerson(p.id),
                              );
                              _reload();
                            }
                          },
                        ),
                ),
            ListTile(
              leading: const Icon(Symbols.person_add),
              title: const Text('Add a person'),
              subtitle: const Text('Everyone gets their own private habits'),
              onTap: () => _add(context, sync),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _add(BuildContext context, SyncEngine sync) async {
    final username = TextEditingController();
    final password = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add a person'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: username,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Username'),
            ),
            TextField(
              controller: password,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Password',
                helperText: 'At least 8 characters',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await _guard(
        context,
        () => sync.addPerson(username.text.trim(), password.text),
        success: 'Added ${username.text.trim()}.',
      );
      _reload();
    }
  }
}

/// The private calendar link, with how to add it to each calendar app.
class _CalendarLinkDialog extends StatefulWidget {
  const _CalendarLinkDialog();

  @override
  State<_CalendarLinkDialog> createState() => _CalendarLinkDialogState();
}

class _CalendarLinkDialogState extends State<_CalendarLinkDialog> {
  late Future<({String url, bool anywhere})> _link = AppScope.read(context).sync
      .calendarLink();

  Future<void> _replace() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Make a new link?'),
        content: const Text(
          'The current link will stop working, so any calendar using it will '
          'stop showing your habits until you add the new one.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Make a new link'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(
      () => _link = AppScope.read(context).sync.calendarLink(replace: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.outline,
    );
    return AlertDialog(
      title: const Text('Show habits in your calendar app'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: FutureBuilder(
          future: _link,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Text("Couldn't get your link: ${snapshot.error}");
            }
            final link = snapshot.data;
            if (link == null) {
              return const SizedBox(
                height: 80,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Any habit with a time shows up in your calendar as a repeating "
                    "event, on the days it's scheduled. When you change a habit here, "
                    'your calendar catches up within an hour or so.',
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SelectableText(
                      link.url,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        icon: const Icon(Symbols.content_copy),
                        label: const Text('Copy link'),
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: link.url),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Link copied.')),
                            );
                          }
                        },
                      ),
                    ],
                  ),
                  if (!link.anywhere) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        "Right now this link only works on your home network, so it won't "
                        "work in Google Calendar or when you're out. Calendar apps need an "
                        "address with a normal certificate, so on your server's setup page, "
                        "add a reverse proxy address under Advanced.",
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Text('How to add it', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(
                    '• Apple Calendar: choose File → New Calendar Subscription '
                    'and paste the link.\n'
                    '• Google Calendar: on the website, next to "Other calendars", '
                    'choose + → From URL and paste the link.\n'
                    '• Outlook: choose Add calendar → Subscribe from web and paste the link.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    "Anyone with this link can see your habits' names and times, so keep "
                    "it to yourself. If it's ever shared by mistake, make a new one.",
                    style: muted,
                  ),
                ],
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(onPressed: _replace, child: const Text('Make a new link')),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

/// The soft tick when you tick off a habit or finish a task.
class _TickSoundSwitch extends StatelessWidget {
  const _TickSoundSwitch();

  @override
  Widget build(BuildContext context) {
    final celebrations = AppScope.of(context).celebrations;
    return ListenableBuilder(
      listenable: celebrations,
      builder: (context, _) => SwitchListTile(
        secondary: const Icon(Icons.volume_up_outlined),
        title: const Text('Tick sound'),
        subtitle: const Text(
          'Play a soft tick when you tick off a habit or finish a task.',
        ),
        value: celebrations.soundOn,
        onChanged: (on) => celebrations.soundOn = on,
      ),
    );
  }
}

/// Whether to look for new versions, and install them by themselves.
class _UpdatesCard extends StatefulWidget {
  final Updater updater;
  const _UpdatesCard({required this.updater});

  @override
  State<_UpdatesCard> createState() => _UpdatesCardState();
}

class _UpdatesCardState extends State<_UpdatesCard> {
  bool _checking = false;

  Future<void> _checkNow() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _checking = true);
    // When there's a new version, the bar at the bottom says so; a message
    // as well would only cover it.
    String? message;
    try {
      final release = await widget.updater.check(now: true);
      if (release == null) message = "You're up to date.";
    } catch (_) {
      message = "Couldn't reach GitHub to check. Check your internet connection and try again.";
    }
    if (!mounted) return;
    setState(() => _checking = false);
    // "Check now" means you want to hear about it, even if you said
    // "Not now" to this version before.
    widget.updater.undismiss();
    if (message != null) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final updater = widget.updater;
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) => Card(
        child: Column(
          children: [
            SwitchListTile(
              secondary: const Icon(Symbols.update),
              title: const Text('Check for updates'),
              subtitle: const Text(
                "Once a day, OpenHabits asks GitHub whether there's a newer "
                'version. Nothing about you or your habits is sent.',
              ),
              value: updater.checks,
              onChanged: (on) => updater.checks = on,
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.download),
              title: const Text('Install updates automatically'),
              subtitle: Text(switch (updater.method) {
                InstallMethod.manual when Platform.isWindows =>
                  "This copy can't update itself because it was unzipped "
                      'rather than installed. Use the installer from GitHub '
                      'and updates can install by themselves.',
                InstallMethod.manual =>
                  "This copy can't update itself because its folder can't "
                      'be changed. Move it to a folder you own and updates '
                      'can install by themselves.',
                _ =>
                  'New versions download in the background and install the '
                      'next time you close OpenHabits.',
              }),
              value: updater.automatic,
              onChanged:
                  updater.checks && updater.method != InstallMethod.manual
                  ? (on) => updater.automatic = on
                  : null,
            ),
            ListTile(
              leading: const Icon(Symbols.refresh),
              title: const Text('Check now'),
              subtitle: Text("You're on version ${updater.current}."),
              trailing: _checking
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : null,
              onTap: _checking ? null : _checkNow,
            ),
          ],
        ),
      ),
    );
  }
}

/// Light, dark, or "System" to follow the device.
class _AppearancePicker extends StatelessWidget {
  const _AppearancePicker();

  @override
  Widget build(BuildContext context) {
    final nav = AppScope.of(context).nav;
    return ValueListenableBuilder(
      valueListenable: nav.appearance,
      builder: (context, mode, _) => ListTile(
        leading: const Icon(Symbols.contrast),
        title: const Text('Appearance'),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: MacSegmented<String>(
              segments: const [
                ('system', 'System'),
                ('light', 'Light'),
                ('dark', 'Dark'),
              ],
              selected: mode,
              onChanged: (m) => nav.appearance.value = m,
            ),
          ),
        ),
      ),
    );
  }
}

/// Choose the accent colour. "System" follows the device: the accent
/// colour on Windows.
class _AccentPicker extends StatelessWidget {
  const _AccentPicker();

  @override
  Widget build(BuildContext context) {
    final nav = AppScope.of(context).nav;
    final theme = Theme.of(context);
    return ValueListenableBuilder(
      valueListenable: nav.accent,
      builder: (context, accent, _) {
        Widget swatch(String name, String label, Decoration fill) {
          final on = accent == name;
          return Tooltip(
            message: label,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => nav.accent.value = name,
              child: Container(
                width: 34,
                height: 34,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: on
                      ? Border.all(color: theme.colorScheme.onSurface, width: 2)
                      : null,
                ),
                child: DecoratedBox(decoration: fill),
              ),
            ),
          );
        }

        return ListTile(
          leading: const Icon(Symbols.palette),
          title: const Text('Accent colour'),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                swatch(
                  'system',
                  'System',
                  const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: SweepGradient(
                      colors: [
                        Colors.red,
                        Colors.orange,
                        Colors.yellow,
                        Colors.green,
                        Colors.blue,
                        Colors.purple,
                        Colors.red,
                      ],
                    ),
                  ),
                ),
                for (final (name, label, color) in accentChoices)
                  swatch(
                    name,
                    label,
                    BoxDecoration(shape: BoxShape.circle, color: color),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Which reminders this device sends.
class _RemindersCard extends StatelessWidget {
  const _RemindersCard();

  @override
  Widget build(BuildContext context) {
    final reminders = AppScope.of(context).reminders;
    final theme = Theme.of(context);
    if (reminders == null) {
      return Card(
        child: ListTile(
          leading: const Icon(Symbols.notifications_off),
          title: const Text("Reminders aren't available here"),
          subtitle: const Text(
            'Reminders at set times work on your phone and on Windows. '
            'Habits with a time can still show up in your calendar app.',
          ),
        ),
      );
    }
    return ListenableBuilder(
      listenable: reminders,
      builder: (context, _) => Card(
        child: Column(
          children: [
            SwitchListTile(
              secondary: const Icon(Symbols.alarm),
              title: const Text("At each habit's time"),
              subtitle: const Text(
                'For habits with a set time. You can mark it done right from the reminder.',
              ),
              value: reminders.habitTimes,
              onChanged: reminders.setHabitTimes,
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.notifications),
              title: const Text('Daily check-in'),
              subtitle: const Text(
                "Lists the habits you haven't marked yet that day. It stays quiet once everything's done.",
              ),
              value: reminders.checkIn,
              onChanged: reminders.setCheckIn,
            ),
            if (reminders.checkIn)
              ListTile(
                leading: const SizedBox(width: 24),
                title: const Text('Check-in time'),
                trailing: TextButton(
                  child: Text(timeLabel(context, reminders.checkInTime)),
                  onPressed: () async {
                    final t = parseTime(reminders.checkInTime);
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(hour: t.hour, minute: t.minute),
                    );
                    if (picked != null) {
                      reminders.setCheckInTime(
                        formatTime(picked.hour, picked.minute),
                      );
                    }
                  },
                ),
              ),
            if (reminders.denied)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  'Notifications are turned off for OpenHabits. To get reminders, '
                  "turn them on in your phone's Settings, under Apps, OpenHabits, Notifications.",
                  style: TextStyle(color: Colors.orange.shade800),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                'Reminders are set on this device only, so you can have them on your phone but not your computer.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
