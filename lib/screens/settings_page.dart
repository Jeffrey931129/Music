import 'package:material_ui/material_ui.dart';

import '../store.dart';
import '../updater.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  Future<void> _editFolder(BuildContext context, AppStore store) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _FolderDialog(initial: store.folder),
    );
    if (result != null) await store.setFolder(result);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final busy = store.refreshing || store.syncing;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Theme', style: text.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(
                value: ThemeMode.light,
                label: Text('Light'),
                icon: Icon(Icons.light_mode),
              ),
              ButtonSegment(
                value: ThemeMode.dark,
                label: Text('Dark'),
                icon: Icon(Icons.dark_mode),
              ),
              ButtonSegment(
                value: ThemeMode.system,
                label: Text('System'),
                icon: Icon(Icons.brightness_auto),
              ),
            ],
            selected: {store.themeMode},
            onSelectionChanged: (s) => store.setThemeMode(s.first),
          ),
          const SizedBox(height: 32),
          Text('Google Drive', style: text.titleSmall),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.folder),
                  title: const Text('Music folder'),
                  subtitle: Text('My Drive/${store.folder}'),
                  trailing: const Icon(Icons.edit),
                  enabled: !busy,
                  onTap: () => _editFolder(context, store),
                ),
                ListTile(
                  leading: const Icon(Icons.sync),
                  title: const Text('Sync'),
                  subtitle: Text(
                    busy
                        ? 'Syncing…'
                        : store.error ?? '${store.tracks.length} songs',
                    style: !busy && store.error != null
                        ? TextStyle(color: scheme.error)
                        : null,
                  ),
                  trailing: busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : null,
                  onTap: busy ? null : store.syncAll,
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),
          Text('Account', style: text.titleSmall),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: CircleAvatar(
                foregroundImage: store.avatar == null
                    ? null
                    : MemoryImage(store.avatar!),
                child: const Icon(Icons.person),
              ),
              title: Text(store.profile?.displayName ?? 'Signed in'),
              subtitle: Text(store.profile?.email ?? ''),
              trailing: TextButton(
                onPressed: () {
                  Navigator.of(context).popUntil((route) => route.isFirst);
                  store.signOut();
                },
                child: const Text('Sign out'),
              ),
            ),
          ),
          const SizedBox(height: 32),
          Text('About', style: text.titleSmall),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.system_update),
              title: const Text('Version'),
              subtitle: FutureBuilder<String>(
                future: currentAppVersion(),
                builder: (_, snap) => Text(snap.hasData ? 'v${snap.data}' : ''),
              ),
              onTap: () => checkForUpdateManually(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _FolderDialog extends StatefulWidget {
  final String initial;
  const _FolderDialog({required this.initial});

  @override
  State<_FolderDialog> createState() => _FolderDialogState();
}

class _FolderDialogState extends State<_FolderDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Drive folder'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(
          prefixText: 'My Drive/',
          hintText: 'Music/Favorites',
        ),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
