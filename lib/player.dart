import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import 'models/track.dart';

enum PlayMode { order, shuffle, repeatOne }

class FadePlayer extends ChangeNotifier {
  final Future<File> Function(Track track) resolve;
  final AudioPlayer _player = AudioPlayer(handleInterruptions: false);
  final Random _random = Random();
  final List<String> _history = [];
  late final StreamSubscription<PlayerState> _stateSub;
  late final StreamSubscription<bool> _playingSub;
  final List<StreamSubscription<void>> _sessionSubs = [];
  AudioSession? _session;
  bool _resumeAfterInterruption = false;

  Duration fadeDuration = const Duration(milliseconds: 1500);
  List<Track> _queue = [];
  int _index = -1;
  bool _playing = false;
  bool _loading = false;
  bool _buffering = false;
  PlayMode _mode = PlayMode.order;
  double _level = 1;
  int _fadeToken = 0;
  int _loadToken = 0;
  String? _error;

  FadePlayer({required this.resolve}) {
    _stateSub = _player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed &&
          _playing &&
          !_loading) {
        unawaited(_load(_nextIndex(auto: true)));
      }
    });
    _playingSub = _player.playingStream.listen(_syncPlaying);
    unawaited(_initSession());
  }

  Future<void> _initSession() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    _session = session;
    _sessionSubs
      ..add(session.interruptionEventStream.listen(_onInterruption))
      ..add(session.becomingNoisyEventStream.listen((_) => pause()));
  }

  void _onInterruption(AudioInterruptionEvent event) {
    if (event.type == AudioInterruptionType.duck) return;
    if (event.begin) {
      if (!_playing) return;
      unawaited(pause());
      _resumeAfterInterruption = event.type == AudioInterruptionType.pause;
      return;
    }
    if (_resumeAfterInterruption) unawaited(play());
    _resumeAfterInterruption = false;
  }

  Future<void> _startPlayer() async {
    await _session?.setActive(true);
    unawaited(_player.play());
  }

  void _syncPlaying(bool playing) {
    if (_loading || playing == _playing) return;
    _playing = playing;
    ++_fadeToken;
    if (!playing) unawaited(_setLevel(1));
    notifyListeners();
  }

  Track? get current =>
      _index >= 0 && _index < _queue.length ? _queue[_index] : null;
  PlayMode get mode => _mode;
  bool get playing => _playing;
  bool get loading => _buffering;
  String? get error => _error;
  Duration? get duration => _player.duration;
  Duration get position => _player.position;
  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<PlaybackEvent> get eventStream => _player.playbackEventStream;

  List<Track> get queue => List.unmodifiable(_queue);
  int get index => _index;

  void setMode(PlayMode mode) {
    if (_mode == mode) return;
    _mode = mode;
    _history.clear();
    notifyListeners();
  }

  Future<void> playQueue(List<Track> queue, int? index) async {
    if (queue.isEmpty) return;
    _queue = List.of(queue);
    _history.clear();
    await _load(index ?? _random.nextInt(_queue.length));
  }

  Future<void> playAt(int index) async {
    if (index < 0 || index >= _queue.length) return;
    final id = current?.id;
    if (_mode == PlayMode.shuffle && id != null) _history.add(id);
    await _load(index);
  }

  void updateQueue(List<Track> queue) {
    final id = current?.id;
    _queue = List.of(queue);
    final ids = {for (final t in _queue) t.id};
    _history.removeWhere((h) => !ids.contains(h));
    if (id != null) _index = _queue.indexWhere((t) => t.id == id);
    if (_index < 0) {
      _index = -1;
      _playing = false;
      ++_loadToken;
      ++_fadeToken;
      unawaited(_player.stop());
    }
    notifyListeners();
  }

  Future<void> toggle() => _playing ? pause() : play();

  Future<void> play() async {
    if (current == null) return;
    _resumeAfterInterruption = false;
    _playing = true;
    notifyListeners();
    if (_loading) return;
    if (!_player.playing) {
      await _setLevel(0);
      await _startPlayer();
    }
    await _fadeTo(1);
  }

  Future<void> pause() async {
    _resumeAfterInterruption = false;
    _playing = false;
    notifyListeners();
    if (_loading) return;
    if (await _fadeTo(0)) await _player.pause();
  }

  int _nextIndex({bool auto = false}) {
    if (_mode == PlayMode.repeatOne && auto) return _index;
    if (_mode != PlayMode.shuffle) return _index + 1;
    final id = current?.id;
    if (id != null) _history.add(id);
    return _random.nextInt(_queue.length);
  }

  Future<void> next() async {
    if (_queue.isEmpty) return;
    await _load(_nextIndex());
  }

  Future<void> previous() async {
    if (_queue.isEmpty) return;
    if (_player.position > const Duration(seconds: 3)) {
      await _player.seek(Duration.zero);
      return;
    }
    if (_mode != PlayMode.shuffle) {
      await _load(_index - 1);
      return;
    }
    if (_history.isEmpty) {
      await _player.seek(Duration.zero);
      return;
    }
    final id = _history.removeLast();
    await _load(_queue.indexWhere((t) => t.id == id));
  }

  Future<void> seek(Duration position) => _player.seek(position);

  Future<void> stop() async {
    ++_loadToken;
    _playing = false;
    _loading = false;
    _buffering = false;
    notifyListeners();
    if (await _fadeTo(0)) await _player.stop();
  }

  Future<void> _load(int index) async {
    if (_queue.isEmpty) return;
    final token = ++_loadToken;
    _index = index % _queue.length;
    _playing = true;
    _loading = true;
    _error = null;
    ++_fadeToken;
    _buffering = false;
    notifyListeners();
    Timer(const Duration(milliseconds: 500), () {
      if (token != _loadToken || !_loading) return;
      _buffering = true;
      notifyListeners();
    });
    try {
      await _player.pause();
      final file = await resolve(_queue[_index]);
      if (token != _loadToken) return;
      await _player.setFilePath(file.path);
      if (token != _loadToken) return;
    } catch (e) {
      if (token != _loadToken) return;
      _loading = false;
      _buffering = false;
      _playing = false;
      _error = '$e';
      notifyListeners();
      return;
    }
    _loading = false;
    _buffering = false;
    notifyListeners();
    if (!_playing) {
      await _setLevel(1);
      return;
    }
    await _setLevel(1);
    await _startPlayer();
  }

  Future<void> _setLevel(double level) async {
    _level = level;
    await _player.setVolume(level * level);
  }

  Future<bool> _fadeTo(double target) async {
    final token = ++_fadeToken;
    final start = _level;
    final totalMs = fadeDuration.inMilliseconds * (target - start).abs();
    if (totalMs <= 0) {
      await _setLevel(target);
      return true;
    }
    final watch = Stopwatch()..start();
    while (true) {
      await Future<void>.delayed(const Duration(milliseconds: 16));
      if (token != _fadeToken) return false;
      final t = (watch.elapsedMilliseconds / totalMs).clamp(0.0, 1.0);
      await _setLevel(start + (target - start) * t);
      if (t >= 1) return true;
    }
  }

  @override
  void dispose() {
    _stateSub.cancel();
    _playingSub.cancel();
    for (final sub in _sessionSubs) {
      sub.cancel();
    }
    _player.dispose();
    super.dispose();
  }
}
