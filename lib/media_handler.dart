import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart' show PlaybackEvent;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'models/track.dart';
import 'player.dart';

class MediaHandler extends BaseAudioHandler with SeekHandler {
  final FadePlayer player;
  final Duration? Function(Track track) durationOf;
  late final StreamSubscription<PlaybackEvent> _eventSub;
  Uri? _artUri;

  MediaHandler(this.player, {required this.durationOf}) {
    player.addListener(_broadcast);
    _eventSub = player.eventStream.listen((_) => _broadcast());
    unawaited(_prepareArt());
  }

  static Future<MediaHandler> start(
    FadePlayer player, {
    required Duration? Function(Track track) durationOf,
  }) {
    return AudioService.init(
      builder: () => MediaHandler(player, durationOf: durationOf),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.jeffrey.music.playback',
        androidNotificationChannelName: 'Playback',
        androidNotificationIcon: 'drawable/ic_stat_music',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
      ),
    );
  }

  @override
  Future<void> play() => player.play();

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> stop() async {
    await player.stop();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> skipToNext() => player.next();

  @override
  Future<void> skipToPrevious() => player.previous();

  void _broadcast() {
    final track = player.current;
    if (track == null) {
      if (mediaItem.value != null) mediaItem.add(null);
      playbackState.add(
        playbackState.value.copyWith(
          processingState: AudioProcessingState.idle,
          playing: false,
        ),
      );
      return;
    }
    final duration = player.duration ?? durationOf(track);
    final item = MediaItem(
      id: track.id,
      title: track.title,
      album: 'Music',
      duration: duration == null || duration == Duration.zero ? null : duration,
      artUri: _artUri,
    );
    if (mediaItem.value != item) mediaItem.add(item);
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          player.playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {MediaAction.seek},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: player.loading
            ? AudioProcessingState.buffering
            : AudioProcessingState.ready,
        playing: player.playing,
        updatePosition: player.position,
      ),
    );
  }

  Future<void> _prepareArt() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}cover_v1.png');
      if (!file.existsSync()) await file.writeAsBytes(await _renderArt());
      _artUri = file.uri;
      _broadcast();
    } catch (e) {
      debugPrint('MediaHandler art error: $e');
    }
  }

  static Future<Uint8List> _renderArt() async {
    const size = 512.0;
    final data = await rootBundle.load('assets/images/note.png');
    final codec = await ui.instantiateImageCodec(
      data.buffer.asUint8List(),
      targetWidth: 320,
      targetHeight: 320,
    );
    final note = (await codec.getNextFrame()).image;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const rect = Rect.fromLTWH(0, 0, size, size);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF03A9F4), Color(0xFF7E57C2)],
        ).createShader(rect),
    );
    canvas.drawImage(
      note,
      Offset((size - note.width) / 2, (size - note.height) / 2),
      Paint()..filterQuality = FilterQuality.high,
    );
    final image = await recorder.endRecording().toImage(
      size.toInt(),
      size.toInt(),
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  }

  void dispose() {
    player.removeListener(_broadcast);
    unawaited(_eventSub.cancel());
  }
}
