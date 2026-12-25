import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../build_channel.dart';
import '../permissions/app_permissions.dart';
import 'wifi_link.dart';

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
    this.isLamp = false,
  });

  final String ip;
  final String mac;
  final String name;
  final String role;

  /// The Magic Home control port answered.
  final bool isLamp;
}

class RouterScanResult {
  const RouterScanResult({
    required this.info,
    required this.clients,
    this.vpnBlocked = false,
  });

  final RouterNetworkInfo info;
  final List<RouterClient> clients;

  /// A VPN keeps this app off Wi-Fi, so names and lamp control are unavailable.
  final bool vpnBlocked;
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
        isLamp: client.isLamp || (previous?.isLamp ?? false),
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

    final vpnBlocked = await WifiLink.vpnBlocksWifi();
    return WifiLink.run(() async {
      for (final entry in await _sweepLan(info, vpnBlocked)) {
        if (_sameSubnet(entry.ip, info.phoneIp, info.prefixLength)) remember(entry);
      }
      for (final entry in await _readArp()) {
        if (_sameSubnet(entry.ip, info.phoneIp, info.prefixLength)) remember(entry);
      }

      final clients = found.values.toList();
      for (var i = 0; i < clients.length; i++) {
        final client = clients[i];
        if (client.name.isNotEmpty || vpnBlocked) continue;
        final host = await _lookupName(client.ip);
        if (host == null) continue;
        clients[i] = RouterClient(
          ip: client.ip,
          mac: client.mac,
          name: host,
          role: client.role,
          isLamp: client.isLamp,
        );
      }

      clients.sort((a, b) {
        final role = _roleOrder(a.role).compareTo(_roleOrder(b.role));
        if (role != 0) return role;
        return _ipValue(a.ip).compareTo(_ipValue(b.ip));
      });
      return RouterScanResult(info: info, clients: clients, vpnBlocked: vpnBlocked);
    });
  }

  Future<List<RouterClient>> _sweepLan(RouterNetworkInfo info, bool vpnBlocked) async {
    final parts = info.phoneIp.split('.');
    if (parts.length != 4) return _readArp();
    final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
    try {
      final raw = await _channel.invokeListMethod<dynamic>('sweepLan', {
        'prefix': prefix,
        'phoneIp': info.phoneIp,
        'prefixLength': info.prefixLength,
      });
      final swept = [
        if (raw != null)
          for (final item in raw)
            RouterClient(
              ip: (item as Map)['ip'] as String? ?? '',
              mac: item['mac'] as String? ?? '',
              name: item['name'] as String? ?? '',
              role: 'device',
              isLamp: item['lamp'] == '1',
            ),
      ].where((client) => client.ip.isNotEmpty).toList();
      final extras = swept.where(
        (client) => client.ip != info.phoneIp && client.ip != info.gateway,
      );
      // Ordinary probes cannot leave the VPN tunnel, so there is no fallback then.
      // The Play build has already tried the same probes natively.
      if (extras.isNotEmpty || vpnBlocked || isPlayBuild) return swept;
      final fallback = await _fallbackSweep(info);
      final merged = <String, RouterClient>{};
      for (final client in [...swept, ...fallback, ...await _readArp()]) {
        merged[client.ip] = client;
      }
      return merged.values.toList();
    } on PlatformException {
      // Fall back to the neighbor table without a fresh sweep.
    } on MissingPluginException {
      // Tests have no Android Wi-Fi channel.
    }
    final fallback = await _fallbackSweep(info);
    if (fallback.isNotEmpty) return fallback;
    return _readArp();
  }

  Future<List<RouterClient>> _fallbackSweep(RouterNetworkInfo info) async {
    final hosts = _hostsFor(info);
    const batchSize = 32;
    final probed = <String>{};
    Future<void> probe(List<String> targets) async {
      for (var i = 0; i < targets.length; i += batchSize) {
        final batch = targets.skip(i).take(batchSize);
        final hits = await Future.wait(batch.map((ip) async {
          return (await _touchHost(ip)) ? ip : null;
        }));
        probed.addAll(hits.whereType<String>());
      }
    }

    await probe(hosts);
    await Future<void>.delayed(const Duration(milliseconds: 900));
    final first = await _readArp();
    final missing = hosts.where((ip) => !probed.contains(ip)).toList();
    if (missing.isNotEmpty) {
      await probe(missing);
    }
    await Future<void>.delayed(const Duration(milliseconds: 900));
    final second = await _readArp();
    final merged = <String, RouterClient>{};
    for (final client in [...first, ...second]) {
      merged[client.ip] = client;
    }
    for (final ip in probed) {
      merged.putIfAbsent(
        ip,
        () => RouterClient(ip: ip, mac: '', name: '', role: 'device'),
      );
    }
    return merged.values.toList();
  }

  List<String> _hostsFor(RouterNetworkInfo info) {
    final phone = _ipValue(info.phoneIp);
    if (phone == 0 && info.phoneIp != '0.0.0.0') {
      final parts = info.phoneIp.split('.');
      if (parts.length != 4) return const [];
    }
    final bits = _scanPrefix(info.prefixLength);
    final mask = bits == 0 ? 0 : (0xFFFFFFFF << (32 - bits)) & 0xFFFFFFFF;
    final network = phone & mask;
    final broadcast = network | (~mask & 0xFFFFFFFF);
    final hostCount = broadcast - network - 1;
    if (hostCount > 0 && hostCount <= 1024) {
      return [
        for (var value = network + 1; value < broadcast; value++)
          if (_ipFromValue(value) != info.phoneIp) _ipFromValue(value),
      ];
    }
    final parts = info.phoneIp.split('.');
    if (parts.length != 4) return const [];
    final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
    return [
      for (var host = 1; host <= 254; host++)
        if ('$prefix.$host' != info.phoneIp) '$prefix.$host',
    ];
  }

  String _ipFromValue(int value) {
    return [
      (value >> 24) & 0xFF,
      (value >> 16) & 0xFF,
      (value >> 8) & 0xFF,
      value & 0xFF,
    ].join('.');
  }

  Future<bool> _touchHost(String ip) async {
    return await _tcpOpen(ip, 445) ||
        await _tcpOpen(ip, 139) ||
        await _tcpOpen(ip, 135) ||
        await _tcpOpen(ip, 3389) ||
        await _tcpOpen(ip, 22) ||
        await _tcpOpen(ip, 80) ||
        await _tcpOpen(ip, 443) ||
        await _tcpOpen(ip, 5355) ||
        await _ping(ip);
  }

  Future<void> _ensureWifiPermission() async {
    if (!Platform.isAndroid) return;
    await AppPermissions.ensureStartup();
    await AppPermissions.wifi();
    try {
      final granted = await _channel.invokeMethod<bool>('requestLocalNetwork');
      if (granted == false) {
        throw StateError('Local network access is needed to list Wi-Fi devices');
      }
    } on PlatformException {
      // Older phones do not expose this permission.
    } on MissingPluginException {
      // Tests have no Android Wi-Fi channel.
    }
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
            prefixLength: _scanPrefix((raw['prefix'] as int?) ?? 24),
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

  bool _sameSubnet(String ip, String phoneIp, [int prefixLength = 24]) {
    final left = _ipValue(ip);
    final right = _ipValue(phoneIp);
    if (left == 0 && ip != '0.0.0.0') return false;
    final bits = _scanPrefix(prefixLength);
    if (bits == 0) return true;
    final mask = bits == 32 ? 0xFFFFFFFF : ((0xFFFFFFFF << (32 - bits)) & 0xFFFFFFFF);
    return (left & mask) == (right & mask);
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
        timeout: const Duration(milliseconds: 220),
      );
      socket.destroy();
      return true;
    } on SocketException catch (error) {
      final message = error.message.toLowerCase();
      return message.contains('refused') || message.contains('econnrefused');
    } catch (_) {
      return false;
    }
  }

  int _scanPrefix(int prefixLength) {
    if (prefixLength < 16 || prefixLength > 30) return 24;
    return prefixLength;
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
