import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/sync_engine.dart';
import 'common.dart';

/// The tools an AI tool sees, as the server offers them (mcp_server.dart).
/// Read-only keys only get the ones that don't write. Matches
/// McpServerView.swift.
const mcpToolList = <({String name, bool writes, String about})>[
  (
    name: 'get_summary',
    writes: false,
    about: 'Today, streaks and the last few weeks, in one go',
  ),
  (
    name: 'list_habits',
    writes: false,
    about: 'Every habit, with its days and time',
  ),
  (
    name: 'get_habit_history',
    writes: false,
    about: "One habit's days between two dates",
  ),
  (
    name: 'list_tasks',
    writes: false,
    about: 'Open and finished tasks, with due dates and boxes',
  ),
  (
    name: 'get_weekly_review',
    writes: false,
    about: "A week's review and your scorecard",
  ),
  (
    name: 'check_in',
    writes: true,
    about: 'Mark a day done, not done, or a day off',
  ),
  (
    name: 'add_task',
    writes: true,
    about: 'Add a task, with a due date or importance',
  ),
  (
    name: 'update_task',
    writes: true,
    about: 'Rename, change the date, finish or reopen a task',
  ),
  (
    name: 'save_weekly_review',
    writes: true,
    about: "Fill in this week's review",
  ),
];

/// Settings › MCP server: lets AI tools that speak the Model Context
/// Protocol read and update OpenHabits through the server, with an API key
/// per tool. The switch is the server owner's; everyone makes their own
/// keys, which only reach their own data.
class McpPage extends StatefulWidget {
  const McpPage({super.key});

  @override
  State<McpPage> createState() => _McpPageState();
}

class _McpPageState extends State<McpPage> {
  McpSettings? _settings;
  Object? _error;
  List<ApiKey> _keys = const [];

  // Read once, so nothing reaches for the context after an await.
  late final SyncEngine _sync = AppScope.read(context).sync;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final s = await _sync.mcpSettings();
      final keys = s.enabled ? await _sync.apiKeys() : const <ApiKey>[];
      if (mounted) {
        setState(() {
          _settings = s;
          _keys = keys;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _attempt(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _setEnabled(bool on) => _attempt(() async {
    final s = await _sync.setMcpEnabled(on);
    // Shown straight away, even if the keys then fail to load.
    if (!mounted) return;
    setState(() => _settings = s);
    if (!s.enabled) return;
    final keys = await _sync.apiKeys();
    if (mounted) setState(() => _keys = keys);
  });

  Future<void> _revoke(ApiKey key) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Revoke ${key.name}?'),
        content: const Text(
          'Anything using this key stops working straight away. Changes it '
          'already made stay as they are.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Revoke key'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _attempt(() async {
      await _sync.revokeApiKey(key.id);
      if (!mounted) return;
      setState(() => _keys = [..._keys]..removeWhere((k) => k.id == key.id));
    });
  }

  Future<void> _create() async {
    await showDialog<void>(
      context: context,
      // Only Cancel or Done close it, so a key being made isn't lost.
      barrierDismissible: false,
      builder: (_) => _CreateKeyDialog(
        homeUrl: _sync.mcpHomeUrl ?? '',
        remoteUrl: _settings?.remoteUrl,
      ),
    );
    if (!mounted) return;
    await _attempt(() async {
      final keys = await _sync.apiKeys();
      if (mounted) setState(() => _keys = keys);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = _settings;
    final home = _sync.mcpHomeUrl ?? '';
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.outline,
    );
    Widget section(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 28, 4, 8),
      child: Text(title, style: theme.textTheme.titleMedium),
    );
    Widget note(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
      child: Text(text, style: muted),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('MCP server')),
      body: switch ((s, _error)) {
        (_, final Object e) => Center(child: Text('$e')),
        (null, _) => const Center(child: CircularProgressIndicator()),
        (final McpSettings s, _) => CenteredListView(
          maxWidth: 640,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            Card(
              child: s.canChange
                  ? SwitchListTile(
                      title: const Text('Turn on the MCP server'),
                      subtitle: s.enabled
                          ? Text(
                              'Running',
                              style: TextStyle(color: Colors.green.shade600),
                            )
                          : null,
                      value: s.enabled,
                      onChanged: _setEnabled,
                    )
                  : ListTile(
                      title: const Text('MCP server'),
                      trailing: Text(s.enabled ? 'On' : 'Off'),
                    ),
            ),
            note(
              s.canChange
                  ? 'Lets AI tools that support the Model Context Protocol, '
                        'like Gemini CLI, Claude Code and LM Studio, read and '
                        'update OpenHabits data. Each tool connects with an API '
                        'key you create. This switch is for the whole server, '
                        'and a key only reaches the data of the person who '
                        'made it.'
                  : s.enabled
                  ? 'AI tools that support the Model Context Protocol, like '
                        'Gemini CLI, Claude Code and LM Studio, can connect to '
                        'your habits with an API key you create below.'
                  : "Only your server's owner can turn this on. Once it's on, "
                        'you can make API keys here for AI tools like Gemini '
                        'CLI or Claude Code.',
            ),
            if (s.enabled) ...[
              section('Connection'),
              Card(
                child: Column(
                  children: [
                    _CopyTile(label: 'Endpoint (home)', value: home),
                    if (s.remoteUrl case final remote?)
                      _CopyTile(label: 'Endpoint (remote)', value: remote),
                    const ListTile(
                      title: Text('Transport'),
                      trailing: Text('Streamable HTTP'),
                    ),
                    const ListTile(
                      title: Text('Authentication'),
                      subtitle: SelectableText(
                        'Authorization: Bearer <API key>',
                        style: TextStyle(fontFamily: 'monospace'),
                      ),
                    ),
                  ],
                ),
              ),
              if (s.remoteUrl == null)
                note(
                  'This only works on your home network. To use it away from '
                  'home, give your server an address with a normal '
                  'certificate (a reverse proxy address, on its setup page '
                  'under Advanced).',
                ),
              section('Tools'),
              Card(
                child: Column(
                  children: [
                    for (final t in mcpToolList)
                      ListTile(
                        dense: true,
                        title: Text(
                          t.name,
                          style: const TextStyle(fontFamily: 'monospace'),
                        ),
                        subtitle: Text(t.about),
                        trailing: AccessBadge(writes: t.writes, short: true),
                      ),
                  ],
                ),
              ),
              note(
                'A read-only key only sees the Read tools. No tool can delete '
                'anything, or create, edit or delete habits.',
              ),
              section('Setup'),
              _SetupCard(homeUrl: home, remoteUrl: s.remoteUrl),
              section('Your API keys'),
              Card(
                child: Column(
                  children: [
                    for (final k in _keys)
                      _KeyTile(apiKey: k, onRevoke: () => _revoke(k)),
                    ListTile(
                      leading: const Icon(Icons.add),
                      title: const Text('Create API key…'),
                      onTap: _create,
                    ),
                  ],
                ),
              ),
              note(
                'A key only works for the MCP server, never for signing in or '
                'syncing.',
              ),
            ],
          ],
        ),
      },
    );
  }
}

/// "Read" or "Write", or for a key, "Read only" or "Read and write".
class AccessBadge extends StatelessWidget {
  final bool writes;
  final bool short;
  const AccessBadge({super.key, required this.writes, this.short = false});

  @override
  Widget build(BuildContext context) {
    final color = writes ? Colors.orange.shade700 : Colors.blue.shade600;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        short
            ? (writes ? 'Write' : 'Read')
            : (writes ? 'Read and write' : 'Read only'),
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class _CopyTile extends StatelessWidget {
  final String label;
  final String value;
  const _CopyTile({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(label),
    subtitle: SelectableText(
      value,
      style: const TextStyle(fontFamily: 'monospace'),
    ),
    trailing: IconButton(
      tooltip: 'Copy $label',
      icon: const Icon(Icons.copy_outlined),
      onPressed: () => Clipboard.setData(ClipboardData(text: value)),
    ),
  );
}

class _KeyTile extends StatelessWidget {
  final ApiKey apiKey;
  final VoidCallback onRevoke;
  const _KeyTile({required this.apiKey, required this.onRevoke});

  @override
  Widget build(BuildContext context) {
    final k = apiKey;
    final details = [
      'Created ${shortDate(k.createdAt.toLocal())}',
      k.lastUsed == null
          ? 'Not used yet'
          : 'Last used ${_ago(k.lastUsed!, DateTime.now())}',
      k.expiresAt == null
          ? 'Never expires'
          : 'Expires ${shortDate(k.expiresAt!.toLocal())}, ${k.expiresAt!.toLocal().year}',
    ].join(' · ');
    return ListTile(
      title: Text.rich(
        TextSpan(
          text: k.name,
          children: [
            TextSpan(
              text: '  oh_…${k.lastFour}',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                color: Theme.of(context).colorScheme.outline,
              ),
            ),
          ],
        ),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AccessBadge(writes: k.canWrite),
            const SizedBox(height: 4),
            Text(details),
          ],
        ),
      ),
      trailing: TextButton(
        style: TextButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.error,
        ),
        onPressed: onRevoke,
        child: const Text('Revoke…'),
      ),
    );
  }

  static String _ago(DateTime then, DateTime now) {
    final d = now.difference(then);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) {
      return '${d.inMinutes} minute${d.inMinutes == 1 ? '' : 's'} ago';
    }
    if (d.inDays < 1) {
      return '${d.inHours} hour${d.inHours == 1 ? '' : 's'} ago';
    }
    return '${d.inDays} day${d.inDays == 1 ? '' : 's'} ago';
  }
}

/// The AI tools there's ready-made setup for.
enum _Client {
  gemini('Gemini CLI', 'Add this to ~/.gemini/settings.json'),
  claudeCode('Claude Code', 'Run this in a terminal'),
  lmStudio('LM Studio', 'Add this to mcp.json (Program › Edit mcp.json)'),
  openWebUI(
    'Open WebUI',
    'In Admin Settings › External Tools, add a connection with these details',
  );

  final String label;
  final String where;
  const _Client(this.label, this.where);

  String setup(String url, String key) => switch (this) {
    gemini =>
      '{\n'
          '  "mcpServers": {\n'
          '    "openhabits": {\n'
          '      "httpUrl": "$url",\n'
          '      "headers": { "Authorization": "Bearer $key" }\n'
          '    }\n'
          '  }\n'
          '}',
    claudeCode =>
      'claude mcp add --transport http openhabits $url '
          '--header "Authorization: Bearer $key"',
    lmStudio =>
      '{\n'
          '  "mcpServers": {\n'
          '    "openhabits": {\n'
          '      "url": "$url",\n'
          '      "headers": { "Authorization": "Bearer $key" }\n'
          '    }\n'
          '  }\n'
          '}',
    openWebUI =>
      'Type: MCP (Streamable HTTP)\nURL: $url\nAuth: Bearer\nKey: $key',
  };
}

/// Copy-and-paste setup for each AI tool, with [apiKey] filled in when it's
/// known (right after making one) or a placeholder.
class _SetupCard extends StatefulWidget {
  final String homeUrl;

  /// The address away from home, if the server has one AI tools accept.
  final String? remoteUrl;
  final String? apiKey;
  const _SetupCard({required this.homeUrl, this.remoteUrl, this.apiKey});

  @override
  State<_SetupCard> createState() => _SetupCardState();
}

class _SetupCardState extends State<_SetupCard> {
  var _client = _Client.gemini;
  var _away = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final remote = widget.remoteUrl;
    final url = _away && remote != null ? remote : widget.homeUrl;
    final text = _client.setup(url, widget.apiKey ?? '<API key>');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<_Client>(
                showSelectedIcon: false,
                segments: [
                  for (final c in _Client.values)
                    ButtonSegment(value: c, label: Text(c.label)),
                ],
                selected: {_client},
                onSelectionChanged: (s) => setState(() => _client = s.first),
              ),
            ),
            if (remote != null) ...[
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Home network')),
                  ButtonSegment(value: true, label: Text('Away from home')),
                ],
                selected: {_away},
                onSelectionChanged: (s) => setState(() => _away = s.first),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              '${_client.where}'
              '${widget.apiKey == null ? ', with one of your API keys in place of <API key>.' : '.'}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(
                text,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              icon: const Icon(Icons.copy_outlined),
              label: const Text('Copy'),
              onPressed: () => Clipboard.setData(ClipboardData(text: text)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Make an API key: a name, an expiry and the access. Then the key, shown
/// once, with the setup filled in.
class _CreateKeyDialog extends StatefulWidget {
  final String homeUrl;
  final String? remoteUrl;
  const _CreateKeyDialog({required this.homeUrl, this.remoteUrl});

  @override
  State<_CreateKeyDialog> createState() => _CreateKeyDialogState();
}

class _CreateKeyDialogState extends State<_CreateKeyDialog> {
  final _name = TextEditingController();
  var _canWrite = false;
  int? _expiry;
  var _working = false;
  String? _problem;
  ({String key, ApiKey info})? _made;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() => _working = true);
    final sync = AppScope.read(context).sync;
    try {
      final made = await sync.createApiKey(
        name: _name.text.trim(),
        canWrite: _canWrite,
        expiresInDays: _expiry,
      );
      if (mounted) setState(() => _made = made);
    } catch (e) {
      if (mounted) setState(() => _problem = '$e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.outline,
    );
    final made = _made;
    Widget option(bool writes, String about) {
      final tools = mcpToolList
          .where((t) => writes || !t.writes)
          .map((t) => t.name)
          .join(' ');
      return RadioListTile<bool>(
        value: writes,
        title: Text(writes ? 'Read and write' : 'Read only'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(about),
            const SizedBox(height: 4),
            Text(
              tools,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 11,
                color: writes ? Colors.orange.shade700 : Colors.blue.shade600,
              ),
            ),
          ],
        ),
      );
    }

    // Esc (or a back gesture) can't close it while a key is being made,
    // so its one-time value isn't lost.
    return PopScope(
      canPop: !_working,
      child: AlertDialog(
        title: Text(made == null ? 'Create API key' : 'API key created'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: made == null
                ? RadioGroup<bool>(
                    groupValue: _canWrite,
                    onChanged: (v) => setState(() => _canWrite = v ?? false),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextField(
                          controller: _name,
                          autofocus: true,
                          decoration: const InputDecoration(
                            labelText: 'Name',
                            hintText: 'Gemini CLI',
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<int?>(
                          initialValue: _expiry,
                          decoration: const InputDecoration(
                            labelText: 'Expires',
                          ),
                          items: const [
                            DropdownMenuItem(value: null, child: Text('Never')),
                            DropdownMenuItem(
                              value: 30,
                              child: Text('In 30 days'),
                            ),
                            DropdownMenuItem(
                              value: 90,
                              child: Text('In 90 days'),
                            ),
                            DropdownMenuItem(
                              value: 365,
                              child: Text('In a year'),
                            ),
                          ],
                          onChanged: (v) => setState(() => _expiry = v),
                        ),
                        const SizedBox(height: 16),
                        Text('Access', style: theme.textTheme.titleSmall),
                        option(
                          false,
                          'Your habits and their history, plans and identity, '
                          'tasks, and weekly reviews with the scorecard.',
                        ),
                        option(
                          true,
                          'Everything above, plus checking habits in (done, not '
                          'done or a day off), adding, editing, finishing and '
                          "reopening tasks, and filling in this week's review.",
                        ),
                        Text(
                          'Neither can delete anything, create, edit or delete '
                          'habits, or change your identity, plans or settings.',
                          style: muted,
                        ),
                        if (_problem case final p?) ...[
                          const SizedBox(height: 8),
                          Text(
                            p,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ],
                      ],
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Card(
                        color: Colors.orange.withValues(alpha: 0.15),
                        child: const ListTile(
                          leading: Icon(Icons.warning_amber_rounded),
                          title: Text(
                            "Copy this key now. You won't be able to see it "
                            'again. If you lose it, revoke it and create a new '
                            'one.',
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(made.info.name, style: theme.textTheme.titleSmall),
                      SelectableText(
                        made.key,
                        style: const TextStyle(fontFamily: 'monospace'),
                      ),
                      Row(
                        children: [
                          AccessBadge(writes: made.info.canWrite),
                          const SizedBox(width: 8),
                          Text(
                            made.info.expiresAt == null
                                ? 'Never expires'
                                : 'Expires in $_expiry days',
                            style: muted,
                          ),
                          const Spacer(),
                          TextButton.icon(
                            icon: const Icon(Icons.copy_outlined),
                            label: const Text('Copy key'),
                            onPressed: () => Clipboard.setData(
                              ClipboardData(text: made.key),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _SetupCard(
                        homeUrl: widget.homeUrl,
                        remoteUrl: widget.remoteUrl,
                        apiKey: made.key,
                      ),
                    ],
                  ),
          ),
        ),
        actions: made == null
            ? [
                TextButton(
                  onPressed: _working ? null : () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: _working || _name.text.trim().isEmpty
                      ? null
                      : _create,
                  child: const Text('Create key'),
                ),
              ]
            : [
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
              ],
      ),
    );
  }
}
