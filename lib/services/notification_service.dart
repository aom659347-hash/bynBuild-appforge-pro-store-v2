import 'package:flutter/services.dart';

class NotificationService {
  static const _channel = MethodChannel('appforge/notify');

  static Future<void> requestPermission() async {
    try {
      await _channel.invokeMethod('requestPermission');
    } catch (_) {}
  }

  static Future<void> showBuildNotification({
    required String title,
    required String body,
    int id = 101,
  }) async {
    try {
      await _channel.invokeMethod('showNotification', {
        'title': title,
        'body': body,
        'id': id,
      });
    } catch (_) {}
  }
}
