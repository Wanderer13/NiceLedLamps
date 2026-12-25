import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../ble/lamp_registry.dart';
import '../ir/ir_controller.dart';
import '../protocol/lamp_models.dart';
import 'control_page.dart';
import 'ir_section.dart';
import 'page_padding.dart';

class ScanPage extends StatefulWidget {
  const ScanPage({
    super.key,
    required this.registry,
    required this.infrared,
    this.autoScan = true,
  });

  final LampRegistry registry;
  final IrController infrared;
  final bool autoScan;

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  final TextEditingController _ipController = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.registry.addListener(_onChange);
    if (widget.autoScan) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        widget.registry.startAutoSearch();
      });
    }
  }

  @override
  void dispose() {
    widget.registry.removeListener(_onChange);
    _ipController.dispose();
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  Future<void> _select(VisibleLamp lamp) async {
    final registry = widget.registry;
    if (registry.connecting) return;
    if (registry.isConnected(lamp.id)) {
      registry.selectLamp(lamp.id);
      if (registry.isWaiting(lamp.id)) {
        unawaited(registry.retryHeld());
      }
      return;
    }
    await registry.connectVisible(lamp);
  }

  @override
  Widget build(BuildContext context) {
    final registry = widget.registry;
    final connectedCount = registry.connected.length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nice LED Lamps'),
        actions: [
          IconButton(
            tooltip: 'Search again',
            onPressed: registry.scanning || registry.connecting ? null : registry.refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: pagePadding(context, const EdgeInsets.fromLTRB(16, 8, 16, 20)),
        children: [
          Text(
            connectedCount == 0 ? 'Choose a garland' : 'Your garlands',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 4),
          Text(
            _statusLine(registry),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show status icon'),
            subtitle: Text(
              registry.showStatusIcon
                  ? 'Keeps the phone linked to your garlands after you leave the app. Android shows a small lamp in the status bar.'
                  : 'Hides the status-bar lamp. Modes keep playing on the garlands, and the app links to them again when you open it.',
            ),
            value: registry.showStatusIcon,
            onChanged: (value) => registry.setShowStatusIcon(value),
          ),
          if (registry.lastError != null) ...[
            const SizedBox(height: 8),
            Text(
              registry.lastError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            if (registry.lastError == 'Bluetooth permission is required') ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton(
                  onPressed: registry.scanning ? null : registry.refresh,
                  child: const Text('Allow Bluetooth'),
                ),
              ),
            ],
          ],
          const SizedBox(height: 12),
          if (registry.garlands.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text(registry.scanning ? 'Searching…' : 'No garlands found'),
              ),
            )
          else
            for (final lamp in registry.garlands)
              _GarlandTile(
                lamp: lamp,
                registry: registry,
                onTap: registry.connecting ? null : () => _select(lamp),
              ),
          if (connectedCount > 1) ...[
            const SizedBox(height: 4),
            Text(
              'Tap a garland to control it. Each connected garland keeps its own light.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          IrGarlandList(infrared: widget.infrared),
          if (connectedCount > 0) ...[
            const SizedBox(height: 20),
            ControlPanel(registry: registry),
          ],
          const SizedBox(height: 12),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 8),
            title: const Text('Add a Bluetooth lamp'),
            children: [
              if (registry.otherBluetooth.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    registry.scanning
                        ? 'Searching nearby Bluetooth devices…'
                        : 'No extra Bluetooth devices found',
                  ),
                )
              else
                for (final device in registry.otherBluetooth)
                  _GarlandTile(
                    lamp: device,
                    registry: registry,
                    onTap: registry.connecting ? null : () => _select(device),
                  ),
            ],
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 8),
            title: const Text('Add a Wi-Fi lamp'),
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ipController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Lamp address',
                        hintText: '192.168.1.50',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: registry.connecting
                        ? null
                        : () => registry.connectWifiIp(_ipController.text),
                    child: const Text('Connect'),
                  ),
                ],
              ),
            ],
          ),
          IrAddTile(infrared: widget.infrared),
        ],
      ),
    );
  }

  String _statusLine(LampRegistry registry) {
    if (registry.connecting) return registry.status;
    if (registry.waitingCount > 0) return registry.status;
    if (registry.connected.isNotEmpty) {
      final active = registry.activeLamp;
      if (active == null) return 'Tap a connected garland to control it.';
      final connected = registry.connected.length;
      if (connected == 1) {
        return registry.showStatusIcon
            ? 'Controlling ${active.name}. The phone notification keeps it connected.'
            : 'Controlling ${active.name}. The mode keeps playing if you close the app.';
      }
      return registry.showStatusIcon
          ? 'Controlling ${active.name} · $connected connected. The phone notification keeps them connected.'
          : 'Controlling ${active.name} · $connected connected. Modes keep playing if you close the app.';
    }
    if (registry.scanning) return 'Searching nearby…';
    if (registry.garlands.isEmpty) return 'Turn the garland on and keep it nearby.';
    return '${registry.garlands.length} found. Tap one to connect.';
  }
}

class _GarlandTile extends StatelessWidget {
  const _GarlandTile({
    required this.lamp,
    required this.registry,
    required this.onTap,
  });

  final VisibleLamp lamp;
  final LampRegistry registry;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final connected = registry.isConnected(lamp.id);
    final waiting = registry.isWaiting(lamp.id);
    final selected = registry.isTargetSelected(lamp.id);
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: selected ? scheme.primaryContainer : scheme.surfaceContainerHighest,
      child: ListTile(
        onTap: onTap,
        leading: Icon(
          lamp.link == LampLink.wifi ? Icons.wifi : Icons.lightbulb,
          color: selected ? scheme.onPrimaryContainer : null,
        ),
        title: Text(lamp.name),
        subtitle: Text(_subtitle(connected, waiting, selected)),
        trailing: connected
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Disconnect',
                    onPressed: () => registry.disconnect(lamp.id),
                    icon: const Icon(Icons.link_off),
                  ),
                ],
              )
            : const Icon(Icons.chevron_right),
      ),
    );
  }

  String _subtitle(bool connected, bool waiting, bool selected) {
    if (waiting) {
      return registry.bluetoothOff ? 'Waiting, Bluetooth is off' : 'Waiting to reconnect';
    }
    if (!connected) {
      return lamp.link == LampLink.wifi ? 'Wi-Fi · tap to connect' : 'Tap to connect';
    }
    return selected ? 'Controlling' : 'Connected, tap to control';
  }
}
