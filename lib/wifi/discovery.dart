import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../protocol/magic_home_protocol.dart';
import 'multicast_lock.dart';

class WifiLampDiscovery {
  Future<List<MagicHomeDevice>> scan({
    Duration listenFor = const Duration(seconds: 4),
    int probes = 4,
  }) async {
    await MulticastLock.acquire();
    final bound = await _bindWifi();
    RawDatagramSocket? socket;
    final found = <String, MagicHomeDevice>{};
    try {
      socket = await _bind();
      socket.broadcastEnabled = true;
      final localIps = await _localIpv4();
      final broadcasts = await _broadcastTargets();
      final subscription = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket?.receive();
        if (datagram == null) return;
        final text = utf8.decode(datagram.data, allowMalformed: true);
        final device = MagicHomeDiscovery.parseReply(
          text,
          fallbackIp: datagram.address.address,
        );
        if (device != null && !localIps.contains(device.ip)) {
          found[device.ip] = device;
        }
      });

      final probe = utf8.encode(MagicHomeProtocol.discoveryProbe);
      final gap = listenFor.inMilliseconds ~/ probes;
      for (var i = 0; i < probes; i++) {
        _sendProbe(socket, probe, broadcasts);
        await Future<void>.delayed(Duration(milliseconds: gap.clamp(200, 1500)));
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await subscription.cancel();
    } on SocketException {
      // No Wi-Fi route: return whatever was already collected.
    } finally {
      socket?.close();
      if (bound) await _unbindWifi();
      await MulticastLock.release();
    }
    final devices = found.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return devices;
  }

  Future<RawDatagramSocket> _bind() async {
    try {
      return await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        MagicHomeProtocol.discoveryPort,
        reuseAddress: true,
      );
    } on SocketException {
      return RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    }
  }

  void _sendProbe(
    RawDatagramSocket socket,
    List<int> probe,
    List<InternetAddress> broadcasts,
  ) {
    for (final target in broadcasts) {
      socket.send(probe, target, MagicHomeProtocol.discoveryPort);
    }
  }

  Future<Set<String>> _localIpv4() async {
    final ips = <String>{};
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLinkLocal: false,
    );
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        ips.add(address.address);
      }
    }
    return ips;
  }

  Future<List<InternetAddress>> _broadcastTargets() async {
    final targets = <String>{'255.255.255.255'};
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLinkLocal: false,
    );
    for (final interface in interfaces) {
      if (!_isLanInterface(interface.name)) continue;
      for (final address in interface.addresses) {
        final parts = address.address.split('.');
        if (parts.length == 4) {
          targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
        }
      }
    }
    return targets.map(InternetAddress.new).toList();
  }

  Future<bool> _bindWifi() async {
    try {
      return await const MethodChannel('niceledlamps/wifi')
              .invokeMethod<bool>('bindWifi') ??
          false;
    } on MissingPluginException {
      // Tests have no Android Wi-Fi channel.
    } on PlatformException {
      // Discovery continues on the default network.
    }
    return false;
  }

  Future<void> _unbindWifi() async {
    try {
      await const MethodChannel('niceledlamps/wifi').invokeMethod<void>('unbindWifi');
    } on MissingPluginException {
      // Tests have no Android Wi-Fi channel.
    } on PlatformException {
      // The process stays on the default network.
    }
  }

  bool _isLanInterface(String name) {
    final lower = name.toLowerCase();
    return lower.contains('wlan') ||
        lower.contains('wifi') ||
        lower.contains('eth') ||
        lower.contains('ap');
  }
}
