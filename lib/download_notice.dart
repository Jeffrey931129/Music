import 'package:flutter/services.dart';

class DownloadNotice {
  static const _channel = MethodChannel('com.jeffrey.music/downloads');

  static Future<void> show(int done, int total) async {
    try {
      await _channel.invokeMethod<void>('show', {'done': done, 'total': total});
    } catch (_) {}
  }

  static Future<void> hide() async {
    try {
      await _channel.invokeMethod<void>('hide');
    } catch (_) {}
  }
}
