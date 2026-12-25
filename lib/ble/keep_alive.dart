import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../permissions/app_permissions.dart';
import 'app_settings.dart';

/// Keeps the Android process alive while garlands stay connected.
class LampKeepAlive {
  static const MethodChannel _channel = MethodChannel('niceledlamps/keep_alive');
  static int _lastCount = -1;
  static bool showStatusIcon = AppSettings.statusIconDefault;
  static bool _loaded = false;
  static void Function()? onHeartbeat;

  static void listen(void Function() heartbeat) {
    onHeartbeat = heartbeat;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'heartbeat') {
        onHeartbeat?.call();
      }
    });
  }

  static Future<void> load() async {
    showStatusIcon = await AppSettings.showStatusIcon();
    _loaded = true;
    _lastCount = -1;
  }

  static Future<void> setShowStatusIcon(bool value) async {
    showStatusIcon = value;
    await AppSettings.setShowStatusIcon(value);
    _lastCount = -1;
  }

  static Future<void> sync(int connectedCount) async {
    if (kIsWeb || !Platform.isAndroid) return;
    if (!_loaded) await load();
    if (!showStatusIcon) {
      if (_lastCount == 0) return;
      _lastCount = 0;
      try {
        await _channel.invokeMethod<void>('stop');
      } on MissingPluginException {
        // Widget tests have no Android keep-alive channel.
      } on PlatformException {
        _lastCount = -1;
      }
      return;
    }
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
