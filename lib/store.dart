import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show md5;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:http/http.dart' show ClientException;
import 'package:just_audio/just_audio.dart' show AudioPlayer;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'download_notice.dart';
import 'drive.dart';
import 'models/profile.dart';
import 'models/track.dart';
import 'player.dart';

class ChecksumException implements Exception {
  const ChecksumException();

  @override
  String toString() => 'Downloaded file failed the checksum check';
}

class AppStore extends ChangeNotifier {
  static const _themeKey = 'theme_mode';
  static const _folderKey = 'drive_folder';
  static const _tracksKey = 'tracks';
  static const _profileKey = 'profile';
  static const _avatarKeyPrefix = 'avatar_';
  static const _durationsKey = 'durations';
  static const _legacyVersionsKey = 'versions';
  static const _checksumsKey = 'checksums';
  static const _folderIdKey = 'folder_id';
  static const _folderFilesKey = 'folder_files';
  static const _avatarUrlKeyPrefix = 'avatar_url_';
  static const _modeKey = 'play_mode';
  static const offlineMessage =
      'You are offline. Downloaded songs can still be played.';

  late SharedPreferences _prefs;
  late Directory _rootDir;
  late Directory _cacheDir;
  int _accountGen = 0;
  late final FadePlayer player = FadePlayer(resolve: ensureFile);
  late final DriveClient _drive = DriveClient(
    token: _accessToken,
    invalidate: _invalidateToken,
  );

  ThemeMode _themeMode = ThemeMode.system;
  Future<void> _accountQueue = Future.value();
  GoogleSignInAccount? _user;
  Profile? _profile;
  Uint8List? _avatar;
  String _folder = defaultDriveFolder;
  List<Track> _tracks = [];
  Future<void>? _refreshRequest;
  bool _syncing = false;
  String? _error;
  String? _token;
  Future<String>? _tokenRequest;
  final Set<String> _downloaded = {};
  final Map<String, double?> _progress = {};
  final Map<String, Future<File>> _pending = {};
  final Map<String, int> _durations = {};
  final Map<String, String> _checksums = {};
  bool _probing = false;
  int _batchTotal = 0;
  int _batchDone = 0;
  String? _batchCurrent;

  ThemeMode get themeMode => _themeMode;
  Profile? get profile => _profile;
  Uint8List? get avatar => _avatar;
  String get folder => _folder;
  List<Track> get tracks => List.unmodifiable(_tracks);
  bool get refreshing => _refreshRequest != null;
  bool get syncing => _syncing;
  String? get error => _error;
  List<Track> get downloadedTracks => _tracks.where(isDownloaded).toList();
  int get batchTotal => _batchTotal;
  int get batchPosition =>
      _batchTotal == 0 ? 0 : (_batchDone + 1).clamp(1, _batchTotal);
  double get batchProgress {
    if (_batchTotal == 0) return 0;
    final current = _batchCurrent == null ? 0.0 : _progress[_batchCurrent];
    return ((_batchDone + (current ?? 0)) / _batchTotal).clamp(0.0, 1.0);
  }

  bool isDownloaded(Track t) => _downloaded.contains(t.id);
  bool isDownloading(Track t) => _progress.containsKey(t.id);
  double? progressOf(Track t) => _progress[t.id];
  Duration? durationOf(Track t) {
    final ms = _durations[t.id];
    return ms == null ? null : Duration(milliseconds: ms);
  }

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final theme = _prefs.getString(_themeKey);
    if (theme != null) _themeMode = ThemeMode.values.byName(theme);
    final support = await getApplicationSupportDirectory();
    _rootDir = Directory('${support.path}${Platform.pathSeparator}music');
    await _rootDir.create(recursive: true);
    _cacheDir = _rootDir;
    final mode = _prefs.getString(_modeKey);
    if (mode != null) {
      player.setMode(PlayMode.values.asNameMap()[mode] ?? PlayMode.order);
    }
    final rawProfile = _prefs.getString(_profileKey);
    if (rawProfile != null) {
      try {
        _profile = Profile.fromJson(
          jsonDecode(rawProfile) as Map<String, dynamic>,
        );
        _loadCachedAvatar();
      } catch (_) {
        _profile = null;
      }
    }
    await _openAccount(_profile?.id);

    final google = GoogleSignIn.instance;
    await google.initialize(
      serverClientId: googleServerClientId.isEmpty
          ? null
          : googleServerClientId,
    );
    google.authenticationEvents.listen(_onAuthEvent, onError: (_) {});
  }

  void _onAuthEvent(GoogleSignInAuthenticationEvent event) {
    switch (event) {
      case GoogleSignInAuthenticationEventSignIn(:final user):
        unawaited(_setAccount(user));
      case GoogleSignInAuthenticationEventSignOut():
        _user = null;
        _token = null;
    }
    notifyListeners();
  }

  Future<void> _setAccount(GoogleSignInAccount account) {
    final task = _accountQueue.then((_) => _applyAccount(account));
    _accountQueue = task.catchError((_) {});
    return task;
  }

  Future<void> _applyAccount(GoogleSignInAccount account) async {
    if (account.id != _user?.id) _token = null;
    final changed = account.id != _profile?.id;
    _user = account;
    _profile = Profile.fromAccount(account);
    _prefs.setString(_profileKey, jsonEncode(_profile!.toJson()));
    if (changed) {
      _avatar = null;
      _loadCachedAvatar();
      await player.stop();
      await _openAccount(account.id);
    }
    unawaited(_refreshAvatar(_profile!));
  }

  String _accountKey(String key, String id) => '${key}_$id';

  Future<void> _openAccount(String? id) async {
    final gen = ++_accountGen;
    _tracks = [];
    _downloaded.clear();
    _durations.clear();
    _checksums.clear();
    _progress.clear();
    _pending.clear();
    _error = null;
    _folder = defaultDriveFolder;
    _cacheDir = _rootDir;
    if (id == null) {
      notifyListeners();
      return;
    }
    final dir = Directory('${_rootDir.path}${Platform.pathSeparator}$id');
    await dir.create(recursive: true);
    await _migrateLegacy(id, dir);
    if (gen != _accountGen) return;
    _cacheDir = dir;
    _folder =
        _prefs.getString(_accountKey(_folderKey, id)) ?? defaultDriveFolder;
    final raw = _prefs.getString(_accountKey(_tracksKey, id));
    if (raw != null) {
      try {
        _tracks = (jsonDecode(raw) as List<dynamic>)
            .map((e) => Track.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {
        _tracks = [];
      }
    }
    final rawDurations = _prefs.getString(_accountKey(_durationsKey, id));
    if (rawDurations != null) {
      try {
        _durations.addAll(
          (jsonDecode(rawDurations) as Map<String, dynamic>).map(
            (k, v) => MapEntry(k, v as int),
          ),
        );
      } catch (_) {}
    }
    unawaited(_prefs.remove(_accountKey(_legacyVersionsKey, id)));
    final rawChecksums = _prefs.getString(_accountKey(_checksumsKey, id));
    if (rawChecksums != null) {
      try {
        _checksums.addAll(
          (jsonDecode(rawChecksums) as Map<String, dynamic>).map(
            (k, v) => MapEntry(k, v as String),
          ),
        );
      } catch (_) {}
    }
    await _scanDownloaded();
    if (gen != _accountGen) return;
    notifyListeners();
    unawaited(_probeDurations());
  }

  Future<void> _migrateLegacy(String id, Directory dir) async {
    for (final key in [_folderKey, _tracksKey, _durationsKey]) {
      final value = _prefs.getString(key);
      if (value == null) continue;
      final target = _accountKey(key, id);
      if (!_prefs.containsKey(target)) await _prefs.setString(target, value);
      await _prefs.remove(key);
    }
    await for (final entity in _rootDir.list()) {
      final name = entity.uri.pathSegments.last;
      if (entity is File && name.endsWith('.mp3')) {
        await entity.rename('${dir.path}${Platform.pathSeparator}$name');
      }
    }
  }

  Future<void> signIn() async {
    final account = await GoogleSignIn.instance.authenticate(
      scopeHint: const [DriveClient.scope],
    );
    final auth = await account.authorizationClient.authorizeScopes(const [
      DriveClient.scope,
    ]);
    await _setAccount(account);
    _token = auth.accessToken;
    notifyListeners();
    unawaited(syncAll());
  }

  Future<void> signOut() async {
    await player.stop();
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
    final id = _profile?.id;
    if (id != null) {
      await _prefs.remove('$_avatarKeyPrefix$id');
      await _prefs.remove('$_avatarUrlKeyPrefix$id');
    }
    await _prefs.remove(_profileKey);
    _user = null;
    _profile = null;
    _avatar = null;
    _token = null;
    await _openAccount(null);
  }

  void _loadCachedAvatar() {
    final id = _profile?.id;
    if (id == null) return;
    final raw = _prefs.getString('$_avatarKeyPrefix$id');
    if (raw == null) return;
    try {
      _avatar = base64Decode(raw);
    } catch (_) {
      _avatar = null;
    }
  }

  Future<void> _refreshAvatar(Profile profile) async {
    final url = profile.photoUrl;
    if (url == null) return;
    final urlKey = '$_avatarUrlKeyPrefix${profile.id}';
    if (_avatar != null && _prefs.getString(urlKey) == url) return;
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 10);
      try {
        final response = await (await client.getUrl(Uri.parse(url))).close();
        if (response.statusCode != 200) return;
        final bytes = Uint8List.fromList(
          await response.fold<List<int>>(
            [],
            (acc, chunk) => acc..addAll(chunk),
          ),
        );
        if (_profile?.id != profile.id) return;
        _avatar = bytes;
        await _prefs.setString(
          '$_avatarKeyPrefix${profile.id}',
          base64Encode(bytes),
        );
        await _prefs.setString(urlKey, url);
        notifyListeners();
      } finally {
        client.close();
      }
    } catch (_) {}
  }

  static bool _isOffline(Object e) =>
      e is SocketException || e is ClientException || e is TimeoutException;

  String _describe(Object e) {
    debugPrint('AppStore error: $e');
    if (_isOffline(e)) return offlineMessage;
    if (e is GoogleSignInException) {
      return 'Google authorization failed. Sign out and sign in again.';
    }
    if (e is ChecksumException) {
      return 'A downloaded file was damaged. Sync again.';
    }
    if (e is FileSystemException) {
      return 'Could not save the file. Check free storage space.';
    }
    if (e is DriveException) {
      final folder = e.missingFolder;
      if (folder != null) return 'Folder "$folder" was not found in My Drive.';
      return switch (e.statusCode) {
        null => 'Google authorization failed. Sign out and sign in again.',
        401 || 403 => 'Google Drive denied access. Sign out and sign in again.',
        404 => 'A file was removed from Google Drive. Sync again.',
        429 || >= 500 => 'Google Drive is busy. Try again later.',
        _ => 'Google Drive request failed. Try again later.',
      };
    }
    return 'Something went wrong. Try again later.';
  }

  Future<String> _accessToken() {
    final cached = _token;
    if (cached != null) return Future.value(cached);
    return _tokenRequest ??= _requestToken().whenComplete(() {
      _tokenRequest = null;
    });
  }

  Future<ClientAuthorizationTokenData?> _authorize(
    Profile profile, {
    required bool prompt,
  }) => GoogleSignInPlatform.instance.clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters(
      request: AuthorizationRequestDetails(
        scopes: const [DriveClient.scope],
        userId: profile.id,
        email: profile.email,
        promptIfUnauthorized: prompt,
      ),
    ),
  );

  Future<String> _requestToken() async {
    final profile = _profile;
    if (profile == null) throw const DriveException('Not signed in');
    final auth =
        await _authorize(profile, prompt: false) ??
        await _authorize(profile, prompt: true);
    if (auth == null) throw const DriveException('Authorization failed');
    if (_profile?.id == profile.id) _token = auth.accessToken;
    return auth.accessToken;
  }

  Future<void> _invalidateToken(String token) async {
    if (_token == token) _token = null;
    await GoogleSignIn.instance.authorizationClient.clearAuthorizationToken(
      accessToken: token,
    );
  }

  Future<void> refresh() => _refreshRequest ??= _refresh().whenComplete(() {
    _refreshRequest = null;
    notifyListeners();
  });

  Future<void> _refresh() async {
    final id = _profile?.id;
    if (id == null) return;
    final gen = _accountGen;
    _error = null;
    notifyListeners();
    try {
      await InternetAddress.lookup('www.googleapis.com')
          .timeout(const Duration(seconds: 5));
      final (folderId, tracks) = await _listTracks(id);
      if (gen != _accountGen) return;
      _tracks = tracks;
      _error = null;
      await _prefs.setString(
        _accountKey(_tracksKey, id),
        jsonEncode(_tracks.map((t) => t.toJson()).toList()),
      );
      await _dropChanged(id, gen);
      if (gen != _accountGen) return;
      player.updateQueue(downloadedTracks);
      await _pruneRemoved(id, gen, folderId);
    } catch (e) {
      if (gen != _accountGen) return;
      _error = _describe(e);
    }
  }

  Future<(String, List<Track>)> _listTracks(String account) async {
    final key = _accountKey(_folderIdKey, account);
    final path = _folder;
    String? cachedId;
    final raw = _prefs.getString(key);
    if (raw != null) {
      try {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        if (data['path'] == path) cachedId = data['id'] as String?;
      } catch (_) {}
    }
    List<Track>? cached;
    if (cachedId != null) {
      try {
        cached = await _drive.listMp3(cachedId);
        if (cached.isNotEmpty) return (cachedId, cached);
      } on DriveException {
        cached = null;
      }
    }
    final folderId = await _drive.resolveFolder(path);
    await _prefs.setString(key, jsonEncode({'path': path, 'id': folderId}));
    if (folderId == cachedId && cached != null) return (folderId, cached);
    return (folderId, await _drive.listMp3(folderId));
  }

  Future<void> _saveChecksums(String account) => _prefs.setString(
    _accountKey(_checksumsKey, account),
    jsonEncode(_checksums),
  );

  Future<void> _dropChanged(String account, int gen) async {
    var dirty = false;
    for (final t in _tracks) {
      final remote = t.md5Checksum;
      if (remote == null || !_downloaded.contains(t.id)) continue;
      final local = _checksums[t.id];
      if (local == remote) continue;
      dirty = true;
      if (local == null) {
        _checksums[t.id] = remote;
        continue;
      }
      _checksums.remove(t.id);
      _downloaded.remove(t.id);
      _durations.remove(t.id);
      try {
        await _fileFor(t).delete();
      } catch (_) {}
      if (gen != _accountGen) return;
    }
    if (dirty) await _saveChecksums(account);
  }

  Future<void> _pruneRemoved(String account, int gen, String folderId) async {
    final manifestKey = _accountKey(_folderFilesKey, account);
    final manifest = <String, List<String>>{};
    final raw = _prefs.getString(manifestKey);
    if (raw != null) {
      try {
        manifest.addAll(
          (jsonDecode(raw) as Map<String, dynamic>).map(
            (k, v) => MapEntry(k, (v as List<dynamic>).cast<String>()),
          ),
        );
      } catch (_) {}
    }
    manifest[folderId] = [for (final t in _tracks) t.id];
    await _prefs.setString(manifestKey, jsonEncode(manifest));
    if (gen != _accountGen) return;
    final keep = {for (final ids in manifest.values) ...ids, ..._pending.keys};
    final removed = <String>{};
    await for (final entity in _cacheDir.list()) {
      if (gen != _accountGen) return;
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      final id = name.endsWith('.mp3')
          ? name.substring(0, name.length - 4)
          : name.endsWith('.mp3.part')
          ? name.substring(0, name.length - 9)
          : null;
      if (id == null || keep.contains(id)) continue;
      try {
        await entity.delete();
        removed.add(id);
      } catch (_) {}
    }
    if (removed.isEmpty || gen != _accountGen) return;
    _downloaded.removeAll(removed);
    _durations.removeWhere((id, _) => removed.contains(id));
    _checksums.removeWhere((id, _) => removed.contains(id));
    await _saveChecksums(account);
    await _prefs.setString(
      _accountKey(_durationsKey, account),
      jsonEncode(_durations),
    );
    notifyListeners();
  }

  File _fileFor(Track t) =>
      File('${_cacheDir.path}${Platform.pathSeparator}${t.id}.mp3');

  Future<void> _scanDownloaded() async {
    _downloaded.clear();
    await for (final entity in _cacheDir.list()) {
      final name = entity.uri.pathSegments.last;
      if (entity is File && name.endsWith('.mp3')) {
        _downloaded.add(name.substring(0, name.length - 4));
      }
    }
  }

  Future<File> ensureFile(Track t) {
    final file = _fileFor(t);
    if (_downloaded.contains(t.id) && file.existsSync()) {
      return Future.value(file);
    }
    final existing = _pending[t.id];
    if (existing != null) return existing;
    late final Future<File> request;
    request = _download(t, file).whenComplete(() {
      if (identical(_pending[t.id], request)) _pending.remove(t.id);
    });
    return _pending[t.id] = request;
  }

  Future<File> _download(Track t, File file) async {
    final gen = _accountGen;
    _progress[t.id] = null;
    notifyListeners();
    try {
      for (var attempt = 0; ; attempt++) {
        await _drive.download(
          t.id,
          file,
          onProgress: (received, total) {
            final size = total ?? t.size;
            _progress[t.id] = size == null || size == 0
                ? null
                : received / size;
            notifyListeners();
          },
        );
        final expected = t.md5Checksum;
        if (expected == null) break;
        final actual = await md5.bind(file.openRead()).first;
        if (actual.toString() == expected) break;
        await file.delete();
        if (attempt > 0) throw const ChecksumException();
        _progress[t.id] = null;
        notifyListeners();
      }
      if (gen == _accountGen) {
        _downloaded.add(t.id);
        final checksum = t.md5Checksum;
        final account = _profile?.id;
        if (checksum != null && account != null) {
          _checksums[t.id] = checksum;
          await _saveChecksums(account);
        }
        player.updateQueue(downloadedTracks);
        unawaited(_probeDurations());
      }
      return file;
    } finally {
      if (gen == _accountGen) _progress.remove(t.id);
      notifyListeners();
    }
  }

  Future<void> _probeDurations() async {
    if (_probing) return;
    _probing = true;
    final probe = AudioPlayer();
    try {
      while (true) {
        final gen = _accountGen;
        final account = _profile?.id;
        if (account == null) break;
        final missing = _downloaded
            .where((id) => !_durations.containsKey(id))
            .toList();
        if (missing.isEmpty) break;
        for (final id in missing) {
          final file = File(
            '${_cacheDir.path}${Platform.pathSeparator}$id.mp3',
          );
          int ms;
          try {
            ms = (await probe.setFilePath(file.path))?.inMilliseconds ?? 0;
          } catch (_) {
            ms = 0;
          }
          if (gen != _accountGen) break;
          _durations[id] = ms;
          notifyListeners();
        }
        if (gen != _accountGen) continue;
        await _prefs.setString(
          _accountKey(_durationsKey, account),
          jsonEncode(_durations),
        );
      }
    } finally {
      await probe.dispose();
      _probing = false;
    }
  }

  Future<void> downloadAll() async {
    final gen = _accountGen;
    final queue = _tracks.where((t) => !isDownloaded(t)).toList();
    if (queue.isEmpty) return;
    var failed = 0;
    Object? lastError;
    _batchTotal = queue.length;
    _batchDone = 0;
    unawaited(DownloadNotice.show(0, queue.length));
    try {
      for (final t in queue) {
        if (gen != _accountGen) return;
        _batchCurrent = t.id;
        notifyListeners();
        try {
          await ensureFile(t);
        } catch (e) {
          if (gen != _accountGen) return;
          if (_isOffline(e)) {
            _error = offlineMessage;
            return;
          }
          failed++;
          lastError = e;
        }
        _batchDone++;
        unawaited(DownloadNotice.show(_batchDone, queue.length));
      }
    } finally {
      unawaited(DownloadNotice.hide());
      _batchTotal = 0;
      _batchDone = 0;
      _batchCurrent = null;
      notifyListeners();
    }
    if (failed == 0 || gen != _accountGen) return;
    _error = failed == 1
        ? '1 song could not be downloaded. ${_describe(lastError!)}'
        : '$failed songs could not be downloaded. ${_describe(lastError!)}';
    notifyListeners();
  }

  Future<void> syncAll() async {
    if (_syncing) return;
    _syncing = true;
    notifyListeners();
    try {
      await refresh();
      if (_error == null) await downloadAll();
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  Future<void> shufflePlay() async {
    setPlayMode(PlayMode.shuffle);
    await player.playQueue(downloadedTracks, null);
  }

  Future<void> playTrack(Track t) async {
    final queue = downloadedTracks;
    final index = queue.indexWhere((x) => x.id == t.id);
    if (index < 0) return;
    await player.playQueue(queue, index);
  }

  Future<void> setFolder(String path) async {
    final cleaned = path
        .split('/')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .join('/');
    final id = _profile?.id;
    if (id == null || cleaned == _folder) return;
    _folder = cleaned;
    await _prefs.setString(_accountKey(_folderKey, id), cleaned);
    notifyListeners();
    await syncAll();
  }

  void setPlayMode(PlayMode mode) {
    player.setMode(mode);
    _prefs.setString(_modeKey, mode.name);
  }

  void setThemeMode(ThemeMode mode) {
    _themeMode = mode;
    _prefs.setString(_themeKey, mode.name);
    notifyListeners();
  }
}

class StoreScope extends InheritedNotifier<AppStore> {
  const StoreScope({super.key, required AppStore store, required super.child})
    : super(notifier: store);

  static AppStore of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StoreScope>()!.notifier!;
}
