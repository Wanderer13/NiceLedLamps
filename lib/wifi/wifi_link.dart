import 'package:flutter/services.dart';

import '../build_channel.dart';

/// Keeps local traffic on Wi-Fi while a VPN or mobile data is also up.
class WifiLink {
  static const MethodChannel _channel = MethodChannel('niceledlamps/wifi');

  static const String vpnHint = isPlayBuild
      ? 'A VPN on this phone keeps this app off your Wi-Fi network. '
            'Many devices are missing here, and Wi-Fi lamps cannot be controlled. '
            'If your VPN app has split tunneling, exclude Nice LED Lamps there, '
            'then reconnect the VPN.'
      : 'A VPN on this phone keeps this app off your Wi-Fi network. '
            'Devices are still listed, but Wi-Fi lamps cannot be controlled. '
            'In AmneziaVPN, open the app split tunneling settings and exclude '
            'Nice LED Lamps, then reconnect the VPN.';

  /// Runs [action] with new sockets tied to Wi-Fi, when Android allows it.
  /// Sockets opened inside stay on Wi-Fi after it returns.
  static Future<T> run<T>(Future<T> Function() action) async {
    final bound = await _invoke('bindWifi');
    try {
      return await action();
    } finally {
      if (bound) await _invoke('unbindWifi');
    }
  }

  static Future<bool> vpnBlocksWifi() => _invoke('vpnBlocksWifi');

  static Future<bool> _invoke(String method) async {
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } on MissingPluginException {
      return false; // Tests have no Android Wi-Fi channel.
    } on PlatformException {
      return false; // Traffic stays on the default network.
    }
  }
}

/// A Wi-Fi lamp could not be reached because a VPN covers this app.
class WifiBlocked implements Exception {
  const WifiBlocked();

  @override
  String toString() => WifiLink.vpnHint;
}
