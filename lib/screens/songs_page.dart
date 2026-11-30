import 'package:material_ui/material_ui.dart';

import '../models/track.dart';
import '../store.dart';
import '../widgets/eq_bars.dart';
import '../widgets/music_glyph.dart';
import 'settings_page.dart';

class SongsPage extends StatelessWidget {
  const SongsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final tracks = store.tracks;
    final error = store.error;
    final downloading = store.batchTotal > 0;
    final showError = error != null && !store.refreshing && !downloading;
    final String status;
    if (store.refreshing) {
      status = 'Checking Google Drive…';
    } else if (downloading) {
      status = 'Downloading ${store.batchPosition} of ${store.batchTotal}';
    } else if (showError) {
      status = error;
    } else {
      status = '${tracks.length} songs';
    }
    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Songs', style: text.headlineSmall),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(Icons.folder, size: 16, color: scheme.outline),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            'My Drive/${store.folder}',
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(
                              color: scheme.outline,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Settings',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
                ),
                icon: CircleAvatar(
                  radius: 18,
                  foregroundImage: store.avatar == null
                      ? null
                      : MemoryImage(store.avatar!),
                  child: const Icon(Icons.person),
                ),
              ),
            ],
          ),
        ),
        if (tracks.isNotEmpty || (error != null && !store.refreshing))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  status,
                  style: text.labelMedium?.copyWith(
                    color: showError ? scheme.error : scheme.outline,
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 2,
                  child: downloading
                      ? LinearProgressIndicator(value: store.batchProgress)
                      : null,
                ),
              ],
            ),
          ),
        if (tracks.isNotEmpty)
          Expanded(
            child: ListView.builder(
              itemCount: tracks.length,
              itemBuilder: (context, i) => _TrackTile(track: tracks[i]),
            ),
          ),
      ],
    );
    return Stack(
      children: [
        SafeArea(bottom: false, child: list),
        if (tracks.isEmpty)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.music_off, size: 56, color: scheme.outline),
                  const SizedBox(height: 12),
                  Text(
                    store.refreshing
                        ? 'Loading…'
                        : 'No MP3 files in this folder',
                    textAlign: TextAlign.center,
                    style: text.bodyMedium?.copyWith(color: scheme.outline),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _TrackTile extends StatelessWidget {
  final Track track;
  const _TrackTile({required this.track});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final player = store.player;
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final isCurrent = player.current?.id == track.id;
        final playable = isCurrent || store.isDownloaded(track);
        final Widget leading;
        if (store.isDownloading(track)) {
          leading = SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              value: store.progressOf(track),
            ),
          );
        } else if (isCurrent) {
          leading = player.playing
              ? EqBars(playing: true, color: scheme.primary, size: 22)
              : Icon(Icons.pause, color: scheme.primary);
        } else if (store.isDownloaded(track)) {
          leading = MusicGlyph(size: 24, color: scheme.onSurface);
        } else {
          leading = Icon(Icons.cloud_outlined, color: scheme.outline);
        }
        final length = store.durationOf(track);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Material(
            color: isCurrent
                ? scheme.primaryContainer.withValues(alpha: 0.45)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              enabled: playable,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              leading: SizedBox(width: 32, child: Center(child: leading)),
              title: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: isCurrent
                    ? TextStyle(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                      )
                    : null,
              ),
              subtitle: Text(
                length == null || length == Duration.zero
                    ? 'Unknown'
                    : formatDuration(length),
              ),
              onTap: () {
                if (isCurrent) {
                  player.toggle();
                } else {
                  store.playTrack(track);
                }
              },
            ),
          ),
        );
      },
    );
  }
}
