import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'models/track.dart';

class DriveException implements Exception {
  final String message;
  final int? statusCode;
  final String? missingFolder;
  const DriveException(this.message, {this.statusCode, this.missingFolder});

  @override
  String toString() => message;
}

class DriveClient {
  static const scope = 'https://www.googleapis.com/auth/drive.readonly';
  static const _base = 'https://www.googleapis.com/drive/v3/files';
  static const _folderMime = 'application/vnd.google-apps.folder';

  final Future<String> Function() token;
  final Future<void> Function(String token) invalidate;
  final http.Client _http = http.Client();

  DriveClient({required this.token, required this.invalidate});

  Future<http.StreamedResponse> _send(Uri uri) async {
    for (var attempt = 0; ; attempt++) {
      final t = await token();
      final request = http.Request('GET', uri)
        ..headers['Authorization'] = 'Bearer $t';
      final response = await _http.send(request);
      if (response.statusCode == 401 && attempt == 0) {
        await response.stream.drain<void>();
        await invalidate(t);
        continue;
      }
      if (response.statusCode != 200) {
        final body = await response.stream.bytesToString();
        throw DriveException(
          'Drive error ${response.statusCode}: ${_errorMessage(body)}',
          statusCode: response.statusCode,
        );
      }
      return response;
    }
  }

  String _errorMessage(String body) {
    try {
      final data = jsonDecode(body) as Map<String, dynamic>;
      return (data['error'] as Map<String, dynamic>)['message'] as String;
    } catch (_) {
      return body;
    }
  }

  Future<Map<String, dynamic>> _getJson(Map<String, String> query) async {
    final response = await _send(
      Uri.parse(_base).replace(queryParameters: query),
    );
    return jsonDecode(await response.stream.bytesToString())
        as Map<String, dynamic>;
  }

  static String _quote(String s) =>
      "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'")}'";

  Future<String> resolveFolder(String path) async {
    var parent = 'root';
    final segments = path
        .split('/')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty);
    for (final segment in segments) {
      final data = await _getJson({
        'q':
            'name = ${_quote(segment)} and mimeType = ${_quote(_folderMime)} '
            'and ${_quote(parent)} in parents and trashed = false',
        'fields': 'files(id)',
        'pageSize': '1',
      });
      final files = data['files'] as List<dynamic>;
      if (files.isEmpty) {
        throw DriveException(
          'Folder not found: $segment',
          missingFolder: segment,
        );
      }
      parent = (files.first as Map<String, dynamic>)['id'] as String;
    }
    return parent;
  }

  Future<List<Track>> listMp3(String folderId) async {
    final tracks = <Track>[];
    String? pageToken;
    do {
      final data = await _getJson({
        'q':
            '${_quote(folderId)} in parents and trashed = false and '
            "(mimeType = 'audio/mpeg' or name contains '.mp3')",
        'fields': 'nextPageToken,files(id,name,size,md5Checksum)',
        'orderBy': 'modifiedTime desc,name',
        'pageSize': '1000',
        'pageToken': ?pageToken,
      });
      for (final f in data['files'] as List<dynamic>) {
        tracks.add(Track.fromJson(f as Map<String, dynamic>));
      }
      pageToken = data['nextPageToken'] as String?;
    } while (pageToken != null);
    return tracks;
  }

  Future<void> download(
    String id,
    File target, {
    void Function(int received, int? total)? onProgress,
  }) async {
    final response = await _send(
      Uri.parse('$_base/$id').replace(queryParameters: {'alt': 'media'}),
    );
    final part = File('${target.path}.part');
    final sink = part.openWrite();
    var received = 0;
    try {
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, response.contentLength);
      }
      await sink.close();
    } catch (_) {
      await sink.close();
      if (await part.exists()) await part.delete();
      rethrow;
    }
    if (await target.exists()) await target.delete();
    await part.rename(target.path);
  }
}
