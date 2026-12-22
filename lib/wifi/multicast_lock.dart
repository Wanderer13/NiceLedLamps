import 'dart:io';

import 'package:flutter/services.dart';

class MulticastLock {
  static const MethodChannel _channel = MethodChannel('niceledlamps/wifi');

  static Future<void> acquire() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('acquireMulticast');
    } on PlatformException {
      // Discovery can still work on some networks without the lock.
    } on MissingPluginException {
      // Tests and desktop runs have no Android lock.
    }
  }

  static Future<void> release() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('releaseMulticast');
    } on PlatformException {
      // Ignore unlock failures during shutdown.
    } on MissingPluginException {
      // Tests and desktop runs have no Android lock.
    }
  }
}
