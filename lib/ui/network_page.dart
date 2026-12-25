import 'package:material_ui/material_ui.dart';

import '../wifi/router_devices.dart';
import 'page_padding.dart';

class NetworkPage extends StatefulWidget {
  const NetworkPage({super.key});

  @override
  State<NetworkPage> createState() => _NetworkPageState();
}

class _NetworkPageState extends State<NetworkPage> {
  final RouterDeviceScanner _scanner = RouterDeviceScanner();
  bool _scanning = false;
  String? _error;
  RouterScanResult? _result;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scan());
  }

  Future<void> _scan() async {
    setState(() {
      _scanning = true;
      _error = null;
    });
    try {
      final result = await _scanner.scan();
      if (!mounted) return;
      setState(() => _result = result);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Wi-Fi network devices'),
        actions: [
          IconButton(
            tooltip: 'Search again',
            onPressed: _scanning ? null : _scan,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: pagePadding(context, const EdgeInsets.fromLTRB(16, 12, 16, 16)),
        children: [
          const Text('Clients of the current router. This list is separate from garland search.'),
          const SizedBox(height: 12),
          if (_scanning) const LinearProgressIndicator(),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          if (result != null) ...[
            const SizedBox(height: 8),
            Text('Network: ${result.info.ssid}'),
            Text('Phone: ${result.info.phoneIp}'),
            if (result.info.gateway.isNotEmpty) Text('Router: ${result.info.gateway}'),
            Text('Devices found: ${result.clients.length}'),
            const SizedBox(height: 8),
            for (final client in result.clients)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  client.role == 'router'
                      ? Icons.router
                      : client.role == 'phone'
                          ? Icons.smartphone
                          : Icons.devices,
                ),
                title: Text(client.name.isEmpty ? client.ip : client.name),
                subtitle: Text(
                  [
                    client.ip,
                    if (client.mac.isNotEmpty) client.mac,
                    if (client.role == 'router') 'router',
                    if (client.role == 'phone') 'this phone',
                  ].join(' · '),
                ),
              ),
          ] else if (!_scanning && _error == null)
            const Padding(
              padding: EdgeInsets.only(top: 32),
              child: Center(child: Text('No network devices found yet')),
            ),
        ],
      ),
    );
  }
}
