import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../build_channel.dart';

/// Serializes Android runtime permission dialogs.
///
/// A freshly installed APK has to ask for these itself. USB test installs often
/// grant them ahead of time, which hides a first-launch race: the Garlands scan,
/// the Devices tab, and the native Wi-Fi helper can otherwise request
/// permissions at the same moment, and Android drops the extra dialogs.
class AppPermissions {
  static const MethodChannel _channel = MethodChannel('niceledlamps/wifi');

  static Future<void> _tail = Future<void>.value();
  static Future<void>? _startup;
  static int? _sdkInt;

  static Future<T> _enqueue<T>(Future<T> Function() action) {
    final done = Completer<T>();
    _tail = _tail.then((_) {}, onError: (_) {}).then((_) async {
      try {
        done.complete(await action());
      } catch (error, stack) {
        done.completeError(error, stack);
      }
    });
    return done.future;
  }

  static Future<void> ensureStartup() {
    return _startup ??= _enqueue(() async {
      try {
        await _requestBluetooth();
        await _requestWifi();
      } finally {
        _startup = null;
      }
    });
  }

  static Future<bool> bluetooth() {
    return _enqueue(_requestBluetooth);
  }

  static Future<void> wifi() {
    return _enqueue(_requestWifi);
  }

  static Future<void> notifications() {
    return _enqueue(() async {
      if (kIsWeb || !Platform.isAndroid) return;
      final sdk = await androidSdk();
      if (sdk >= 33) {
        await Permission.notification.request();
      }
    });
  }

  static Future<bool> _requestBluetooth() async {
    if (kIsWeb || !Platform.isAndroid) return true;

    final sdk = await androidSdk();
    final permissions = <Permission>[
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      if (sdk < 31) Permission.locationWhenInUse,
    ];
    final statuses = await permissions.request();
    final scan = statuses[Permission.bluetoothScan]?.isGranted ?? false;
    final connect = statuses[Permission.bluetoothConnect]?.isGranted ?? false;
    if (sdk >= 31) {
      return scan && connect;
    }
    final location = statuses[Permission.locationWhenInUse]?.isGranted ?? false;
    return location;
  }

  static Future<void> _requestWifi() async {
    if (kIsWeb || !Platform.isAndroid) return;
    await Permission.nearbyWifiDevices.request();
    // Location only adds the network name. The Play build does without it; on
    // Android 11 and older the Bluetooth request above already covers it.
    if (!isPlayBuild) await Permission.locationWhenInUse.request();
    await _requestLocalNetwork();
  }

  static Future<void> _requestLocalNetwork() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('requestLocalNetwork');
    } on MissingPluginException {
      // Widget tests have no Android permission channel.
    } on PlatformException {
      // Local network access is only needed for the Devices tab.
    }
  }

  static Future<int> androidSdk() async {
    final cached = _sdkInt;
    if (cached != null) return cached;
    if (kIsWeb || !Platform.isAndroid) return 0;
    try {
      final sdk = await _channel.invokeMethod<int>('sdkInt');
      _sdkInt = sdk ?? 31;
    } on MissingPluginException {
      _sdkInt = 31;
    } on PlatformException {
      _sdkInt = 31;
    }
    return _sdkInt ?? 31;
  }
}
