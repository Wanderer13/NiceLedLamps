import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

class RouterNetworkInfo {
  const RouterNetworkInfo({
    required this.ssid,
    required this.phoneIp,
    required this.gateway,
    required this.prefixLength,
  });

  final String ssid;
  final String phoneIp;
  final String gateway;
  final int prefixLength;
}

class RouterClient {
  const RouterClient({
    required this.ip,
    required this.mac,
    required this.name,
    required this.role,
  });

  final String ip;
  final String mac;
  final String name;
  final String role;
}

class RouterScanResult {
  const RouterScanResult({
    required this.info,
    required this.clients,
  });

  final RouterNetworkInfo info;
  final List<RouterClient> clients;
}

class RouterDeviceScanner {
  static const MethodChannel _channel = MethodChannel('niceledlamps/wifi');

  Future<RouterScanResult> scan() async {
    await _ensureWifiPermission();
    final info = await _readNetworkInfo();
    if (info.phoneIp.isEmpty) {
      throw StateError('The phone is not connected to Wi-Fi');
    }

    final found = <String, RouterClient>{};
    void remember(RouterClient client) {
      final previous = found[client.ip];
      found[client.ip] = RouterClient(
        ip: client.ip,
        mac: client.mac.isNotEmpty ? client.mac : (previous?.mac ?? ''),
        name: client.name.isNotEmpty ? client.name : (previous?.name ?? ''),
        role: client.role != 'device' ? client.role : (previous?.role ?? 'device'),
      );
    }

    remember(
      RouterClient(
        ip: info.phoneIp,
        mac: '',
        name: 'This phone',
        role: 'phone',
      ),
    );
    if (info.gateway.isNotEmpty && info.gateway != '0.0.0.0') {
      remember(
        RouterClient(
          ip: info.gateway,
          mac: '',
          name: 'Router',
          role: 'router',
        ),
      );
    }

    await _bindWifi();
    try {
      for (final entry in await _sweepLan(info.phoneIp)) {
        if (_sameSubnet(entry.ip, info.phoneIp)) remember(entry);
      }
      for (final entry in await _readArp()) {
        if (_sameSubnet(entry.ip, info.phoneIp)) remember(entry);
      }

      final clients = found.values.toList();
      for (var i = 0; i < clients.length; i++) {
        final client = clients[i];
        if (client.name.isNotEmpty) continue;
        final host = await _lookupName(client.ip);
        if (host == null) continue;
        clients[i] = RouterClient(
          ip: client.ip,
          mac: client.mac,
          name: host,
          role: client.role,
        );
      }

      clients.sort((a, b) {
        final role = _roleOrder(a.role).compareTo(_roleOrder(b.role));
        if (role != 0) return role;
        return _ipValue(a.ip).compareTo(_ipValue(b.ip));
      });
      return RouterScanResult(info: info, clients: clients);
    } finally {
      await _unbindWifi();
    }
  }

  Future<void> _bindWifi() async {
    try {
      await _channel.invokeMethod<bool>('bindWifi');
    } on PlatformException {
      // Probes then use the default network.
    } on MissingPluginException {
      // Tests have no Android Wi-Fi channel.
    }
  }

  Future<void> _unbindWifi() async {
    try {
      await _channel.invokeMethod<void>('unbindWifi');
    } on PlatformException {
      // The process stays on the default network.
    } on MissingPluginException {
      // Tests have no Android Wi-Fi channel.
    }
  }

  Future<List<RouterClient>> _sweepLan(String phoneIp) async {
    final parts = phoneIp.split('.');
    if (parts.length != 4) return _readArp();
    final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
    try {
      final raw = await _channel.invokeListMethod<dynamic>('sweepLan', {'prefix': prefix});
      if (raw != null) {
        return raw.map((item) {
          final map = Map<String, dynamic>.from(item as Map);
          return RouterClient(
            ip: map['ip'] as String? ?? '',
            mac: map['mac'] as String? ?? '',
            name: map['name'] as String? ?? '',
            role: 'device',
          );
        }).where((client) => client.ip.isNotEmpty).toList();
      }
    } on PlatformException {
      // Fall back to the neighbor table without a fresh sweep.
    } on MissingPluginException {
      // Tests have no Android Wi-Fi channel.
    }
    return _fallbackSweep(prefix, phoneIp);
  }

  Future<List<RouterClient>> _fallbackSweep(String prefix, String phoneIp) async {
    final hosts = [
      for (var host = 1; host <= 254; host++)
        if ('$prefix.$host' != phoneIp) '$prefix.$host',
    ];
    const batchSize = 32;
    for (var i = 0; i < hosts.length; i += batchSize) {
      final batch = hosts.skip(i).take(batchSize);
      await Future.wait(batch.map(_touchHost));
    }
    return _readArp();
  }

  Future<void> _touchHost(String ip) async {
    await _tcpOpen(ip, 445) || await _tcpOpen(ip, 80) || await _ping(ip);
  }

  Future<void> _ensureWifiPermission() async {
    if (!Platform.isAndroid) return;
    await Permission.nearbyWifiDevices.request();
    await Permission.locationWhenInUse.request();
  }

  Future<RouterNetworkInfo> _readNetworkInfo() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('wifiInfo');
      if (raw != null) {
        final phoneIp = (raw['ip'] as String?) ?? '';
        if (phoneIp.isNotEmpty && await _isLanAddress(phoneIp)) {
          return RouterNetworkInfo(
            ssid: (raw['ssid'] as String?)?.trim().isNotEmpty == true
                ? raw['ssid'] as String
                : 'Current Wi-Fi network',
            phoneIp: phoneIp,
            gateway: _cleanGateway(raw['gateway'] as String?),
            prefixLength: (raw['prefix'] as int?) ?? 24,
          );
        }
      }
    } on PlatformException {
      // Fall through to the Dart interface lookup.
    } on MissingPluginException {
      // Tests have no Android Wi-Fi channel.
    }

    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLinkLocal: false,
    );
    final ranked = [...interfaces]..sort((a, b) {
      return _interfaceRank(a.name).compareTo(_interfaceRank(b.name));
    });
    for (final interface in ranked) {
      if (_interfaceRank(interface.name) > 1) continue;
      for (final address in interface.addresses) {
        if (address.isLoopback) continue;
        return RouterNetworkInfo(
          ssid: 'Current Wi-Fi network',
          phoneIp: address.address,
          gateway: '',
          prefixLength: 24,
        );
      }
    }
    return const RouterNetworkInfo(
      ssid: 'Current Wi-Fi network',
      phoneIp: '',
      gateway: '',
      prefixLength: 24,
    );
  }

  Future<List<RouterClient>> _readArp() async {
    try {
      final raw = await _channel.invokeListMethod<dynamic>('arpTable');
      if (raw == null) return const [];
      return raw.map((item) {
        final map = Map<String, dynamic>.from(item as Map);
        return RouterClient(
          ip: map['ip'] as String? ?? '',
          mac: map['mac'] as String? ?? '',
          name: '',
          role: 'device',
        );
      }).where((client) => client.ip.isNotEmpty).toList();
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  bool _sameSubnet(String ip, String phoneIp) {
    final left = ip.split('.');
    final right = phoneIp.split('.');
    if (left.length != 4 || right.length != 4) return false;
    final host = int.tryParse(left[3]);
    if (host == null || host < 1 || host > 254) return false;
    return left[0] == right[0] && left[1] == right[1] && left[2] == right[2];
  }

  Future<bool> _ping(String ip) async {
    for (final command in ['ping', '/system/bin/ping']) {
      try {
        final result = await Process.run(command, ['-c', '1', '-W', '1', ip])
            .timeout(const Duration(seconds: 2));
        if (result.exitCode == 0) return true;
      } catch (_) {
        // Try the next ping binary.
      }
    }
    return false;
  }

  Future<bool> _isLanAddress(String ip) async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLinkLocal: false,
    );
    for (final interface in interfaces) {
      if (_interfaceRank(interface.name) > 0) continue;
      if (interface.addresses.any((address) => address.address == ip)) {
        return true;
      }
    }
    // If the OS hides interface names, keep a private Wi-Fi address.
    return ip.startsWith('192.168.') || ip.startsWith('10.') || ip.startsWith('172.');
  }

  String _cleanGateway(String? gateway) {
    final value = gateway?.trim() ?? '';
    if (value.isEmpty || value == '0.0.0.0') return '';
    return value;
  }

  int _interfaceRank(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('wlan') || lower.contains('wifi') || lower.contains('eth')) {
      return 0;
    }
    if (lower.startsWith('tun') ||
        lower.startsWith('tap') ||
        lower.contains('ccmni') ||
        lower.contains('rmnet') ||
        lower.contains('dummy')) {
      return 2;
    }
    return 1;
  }

  Future<bool> _tcpOpen(String ip, int port) async {
    try {
      final socket = await Socket.connect(
        ip,
        port,
        timeout: const Duration(milliseconds: 180),
      );
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String?> _lookupName(String ip) async {
    try {
      final native = await _channel.invokeMethod<String>('lanName', {'ip': ip});
      if (native != null && native.trim().isNotEmpty && native.trim() != ip) {
        return native.trim();
      }
    } on PlatformException {
      // Fall through to reverse DNS.
    } on MissingPluginException {
      // Tests have no Android Wi-Fi channel.
    }
    try {
      final resolved = await InternetAddress(ip)
          .reverse()
          .timeout(const Duration(milliseconds: 400));
      final host = resolved.host.trim();
      if (host.isEmpty || host == ip) return null;
      return host;
    } catch (_) {
      return null;
    }
  }

  int _roleOrder(String role) {
    switch (role) {
      case 'router':
        return 0;
      case 'phone':
        return 1;
      default:
        return 2;
    }
  }

  int _ipValue(String ip) {
    final parts = ip.split('.').map(int.tryParse).toList();
    if (parts.length != 4 || parts.any((part) => part == null)) return 0;
    return (parts[0]! << 24) + (parts[1]! << 16) + (parts[2]! << 8) + parts[3]!;
  }
}
