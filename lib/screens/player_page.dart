import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../models/track.dart';
import '../player.dart';
import '../store.dart';
import '../widgets/eq_bars.dart';
import '../widgets/cover_art.dart';

final _titleKey = GlobalKey();

class PlayerPage extends StatelessWidget {
  const PlayerPage({super.key});

  static Route<void> route() => PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 300),
    reverseTransitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (_, _, _) => const PlayerPage(),
    transitionsBuilder: (_, animation, _, child) => SlideTransition(
      position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(
        CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ),
      ),
      child: child,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final player = store.player;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.keyboard_arrow_down),
        ),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: player,
          builder: (context, _) {
            final track = player.current;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 32),
              child: Column(
                children: [
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: const CoverArt(radius: 32, glyphSize: 144),
                    ),
                  ),
                  const SizedBox(height: 32),
                  Text(
                    track?.title ?? 'Nothing playing',
                    key: _titleKey,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (player.error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      player.error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.error),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: _SeekBar(player: player),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        tooltip: switch (player.mode) {
                          PlayMode.order => 'Play in order',
                          PlayMode.shuffle => 'Shuffle',
                          PlayMode.repeatOne => 'Repeat one',
                        },
                        onPressed: () => store.setPlayMode(
                          PlayMode.values[(player.mode.index + 1) %
                              PlayMode.values.length],
                        ),
                        icon: Icon(switch (player.mode) {
                          PlayMode.order => Icons.repeat,
                          PlayMode.shuffle => Icons.shuffle,
                          PlayMode.repeatOne => Icons.repeat_one,
                        }),
                      ),
                      IconButton(
                        iconSize: 40,
                        onPressed: track == null ? null : player.previous,
                        icon: const Icon(Icons.skip_previous),
                      ),
                      SizedBox(
                        width: 80,
                        height: 80,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            shape: const CircleBorder(),
                            padding: EdgeInsets.zero,
                          ),
                          onPressed: track == null ? null : player.toggle,
                          child: player.loading
                              ? SizedBox(
                                  width: 32,
                                  height: 32,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 3,
                                    color: scheme.onPrimary,
                                  ),
                                )
                              : Icon(
                                  player.playing
                                      ? Icons.pause
                                      : Icons.play_arrow,
                                  size: 44,
                                ),
                        ),
                      ),
                      IconButton(
                        iconSize: 40,
                        onPressed: track == null ? null : player.next,
                        icon: const Icon(Icons.skip_next),
                      ),
                      IconButton(
                        tooltip: 'Queue',
                        onPressed: track == null
                            ? null
                            : () => _showQueue(context, player),
                        icon: const Icon(Icons.queue_music),
                      ),
                    ],
                  ),
                  const Spacer(),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

double _queueHeight(BuildContext context) {
  const handle = 48.0;
  const overlap = 8.0;
  final screen = MediaQuery.sizeOf(context).height;
  final box = _titleKey.currentContext?.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize) return screen * 0.35;
  final top = box.localToGlobal(Offset.zero).dy;
  return max(screen * 0.2, screen - top + overlap - handle);
}

void _showQueue(BuildContext context, FadePlayer player) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    barrierColor: Colors.black26,
    builder: (_) => _QueueSheet(player: player, height: _queueHeight(context)),
  );
}

class _QueueSheet extends StatefulWidget {
  final FadePlayer player;
  final double height;
  const _QueueSheet({required this.player, required this.height});

  @override
  State<_QueueSheet> createState() => _QueueSheetState();
}

class _QueueSheetState extends State<_QueueSheet> {
  static const _itemExtent = 56.0;
  ScrollController? _controller;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final height = widget.height;
    _controller ??= ScrollController(
      initialScrollOffset:
          (player.index * _itemExtent - (height - _itemExtent) / 2).clamp(
            0.0,
            max(0.0, player.queue.length * _itemExtent - height),
          ),
    );
    return SizedBox(
      height: height,
      child: ListenableBuilder(
        listenable: player,
        builder: (context, _) {
          final scheme = Theme.of(context).colorScheme;
          final queue = player.queue;
          return ListView.builder(
            controller: _controller,
            itemExtent: _itemExtent,
            itemCount: queue.length,
            itemBuilder: (context, i) {
              final isCurrent = i == player.index;
              return ListTile(
                leading: SizedBox(
                  width: 32,
                  child: Center(
                    child: isCurrent
                        ? EqBars(
                            playing: player.playing,
                            color: scheme.primary,
                            size: 22,
                          )
                        : Text(
                            '${i + 1}',
                            style: TextStyle(color: scheme.outline),
                          ),
                  ),
                ),
                title: Text(
                  queue[i].title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: isCurrent
                      ? TextStyle(
                          color: scheme.primary,
                          fontWeight: FontWeight.w600,
                        )
                      : null,
                ),
                onTap: isCurrent ? null : () => player.playAt(i),
              );
            },
          );
        },
      ),
    );
  }
}

class _SeekBar extends StatefulWidget {
  final FadePlayer player;
  const _SeekBar({required this.player});

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _dragMs;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return StreamBuilder<Duration>(
      stream: widget.player.positionStream,
      builder: (context, snap) {
        final total = widget.player.duration ?? Duration.zero;
        final maxMs = total.inMilliseconds.toDouble();
        final posMs = (_dragMs ?? (snap.data ?? Duration.zero).inMilliseconds)
            .toDouble()
            .clamp(0.0, maxMs <= 0 ? 0.0 : maxMs);
        final style = text.labelMedium?.copyWith(color: scheme.outline);
        return Column(
          children: [
            Slider(
              value: posMs,
              max: maxMs <= 0 ? 1 : maxMs,
              padding: const EdgeInsets.symmetric(vertical: 12),
              onChanged: maxMs <= 0 ? null : (v) => setState(() => _dragMs = v),
              onChangeEnd: (v) {
                widget.player.seek(Duration(milliseconds: v.round()));
                setState(() => _dragMs = null);
              },
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  formatDuration(Duration(milliseconds: posMs.round())),
                  style: style,
                ),
                Text(formatDuration(total), style: style),
              ],
            ),
          ],
        );
      },
    );
  }
}
