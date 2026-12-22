import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../permissions/app_permissions.dart';

/// Keeps the Android process alive while garlands stay connected.
class LampKeepAlive {
  static const MethodChannel _channel = MethodChannel('niceledlamps/keep_alive');
  static int _lastCount = -1;

  static Future<void> sync(int connectedCount) async {
    if (kIsWeb || !Platform.isAndroid) return;
    if (connectedCount == _lastCount) return;
    _lastCount = connectedCount;
    try {
      if (connectedCount <= 0) {
        await _channel.invokeMethod<void>('stop');
        return;
      }
      await AppPermissions.notifications();
      await _channel.invokeMethod<void>('start', {'count': connectedCount});
    } on MissingPluginException {
      // Widget tests have no Android keep-alive channel.
    } on PlatformException {
      _lastCount = -1;
    }
  }
}
