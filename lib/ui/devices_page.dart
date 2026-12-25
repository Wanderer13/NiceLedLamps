import 'package:material_ui/material_ui.dart';

import '../ble/lamp_registry.dart';
import '../build_channel.dart';
import '../wifi/router_devices.dart';
import '../wifi/wifi_link.dart';
import 'page_padding.dart';

class DevicesPage extends StatefulWidget {
  const DevicesPage({super.key, required this.registry, this.autoScan = true});

  final LampRegistry registry;
  final bool autoScan;

  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  final RouterDeviceScanner _scanner = RouterDeviceScanner();
  bool _scanningLan = false;
  String? _lanError;
  RouterScanResult? _lan;

  @override
  void initState() {
    super.initState();
    widget.registry.addListener(_onRegistry);
    if (widget.autoScan) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scanLan());
    }
  }

  @override
  void dispose() {
    widget.registry.removeListener(_onRegistry);
    super.dispose();
  }

  void _onRegistry() {
    if (mounted) setState(() {});
  }

  Future<void> _refresh() async {
    if (!widget.registry.scanning && !widget.registry.connecting) {
      await widget.registry.refresh();
    }
    await _scanLan();
  }

  void _show(RouterScanResult result) {
    setState(() => _lan = result);
    for (final client in result.clients) {
      if (client.isLamp) widget.registry.addFoundWifiLamp(client.ip, name: client.name);
    }
  }

  Future<void> _scanLan() async {
    setState(() {
      _scanningLan = true;
      _lanError = null;
    });
    try {
      var result = await _scanner.scan();
      if (result.info.phoneIp.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        result = await _scanner.scan();
      }
      if (!mounted) return;
      _show(result);
    } catch (error) {
      if (!mounted) return;
      if ('$error'.contains('not connected to Wi-Fi')) {
        try {
          await Future<void>.delayed(const Duration(milliseconds: 1200));
          final result = await _scanner.scan();
          if (!mounted) return;
          _show(result);
          return;
        } catch (retryError) {
          if (!mounted) return;
          setState(() => _lanError = '$retryError');
          return;
        }
      }
      setState(() => _lanError = '$error');
    } finally {
      if (mounted) setState(() => _scanningLan = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final others = widget.registry.otherBluetooth;
    final lan = _lan;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Devices'),
        actions: [
          IconButton(
            tooltip: 'Search again',
            onPressed: _scanningLan || widget.registry.scanning ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: pagePadding(context, const EdgeInsets.fromLTRB(16, 12, 16, 16)),
        children: [
          Text(
            'Other nearby devices. Garlands stay on the first tab.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          Text('Nearby Bluetooth', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (others.isEmpty)
            Text(widget.registry.scanning ? 'Searching…' : 'No other Bluetooth devices')
          else
            for (final device in others)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const Icon(Icons.bluetooth),
                  title: Text(device.name),
                  subtitle: const Text('Bluetooth'),
                ),
              ),
          const SizedBox(height: 16),
          Text('Wi-Fi network', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (_scanningLan) const LinearProgressIndicator(),
          if (_lanError != null) ...[
            const SizedBox(height: 8),
            Text(
              _lanError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          if (lan != null) ...[
            if (lan.vpnBlocked) ...[
              const SizedBox(height: 8),
              const Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  leading: Icon(Icons.vpn_lock),
                  title: Text('VPN is on'),
                  subtitle: Text(WifiLink.vpnHint),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text('${lan.info.ssid} · ${lan.clients.length} devices'),
            if (isPlayBuild)
              Text(
                'Some devices do not answer apps and may be missing.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            const SizedBox(height: 8),
            for (final client in _sortedClients(lan.clients))
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Icon(
                    client.isLamp
                        ? Icons.lightbulb
                        : client.role == 'router'
                            ? Icons.router
                            : client.role == 'phone'
                                ? Icons.smartphone
                                : Icons.devices,
                  ),
                  title: Text(client.name.isEmpty ? client.ip : client.name),
                  subtitle: Text(
                    [
                      client.ip,
                      if (client.role == 'router') 'router',
                      if (client.role == 'phone') 'this phone',
                      if (client.isLamp) 'Wi-Fi lamp, connect it on the Garlands tab',
                      if (client.mac.isNotEmpty) client.mac,
                    ].join(' · '),
                  ),
                ),
              ),
          ] else if (!_scanningLan && _lanError == null)
            const Text('No network devices found yet'),
        ],
      ),
    );
  }

  List<RouterClient> _sortedClients(List<RouterClient> clients) {
    final items = [...clients];
    items.sort((a, b) {
      final left = _ipParts(a.ip);
      final right = _ipParts(b.ip);
      if (left == null || right == null) return a.ip.compareTo(b.ip);
      for (var i = 0; i < 4; i++) {
        final cmp = left[i].compareTo(right[i]);
        if (cmp != 0) return cmp;
      }
      return 0;
    });
    return items;
  }

  List<int>? _ipParts(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return null;
    final numbers = <int>[];
    for (final part in parts) {
      final value = int.tryParse(part);
      if (value == null) return null;
      numbers.add(value);
    }
    return numbers;
  }
}
