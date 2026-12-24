import 'package:material_ui/material_ui.dart';

import '../ble/lamp_registry.dart';
import '../ir/ir_controller.dart';
import 'devices_page.dart';
import 'scan_page.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.registry,
    required this.infrared,
    this.autoScan = true,
  });

  final LampRegistry registry;
  final IrController infrared;
  final bool autoScan;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          ScanPage(
            registry: widget.registry,
            infrared: widget.infrared,
            autoScan: widget.autoScan,
          ),
          DevicesPage(registry: widget.registry, autoScan: widget.autoScan),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (index) => setState(() => _index = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.lightbulb_outline),
            selectedIcon: Icon(Icons.lightbulb),
            label: 'Garlands',
          ),
          NavigationDestination(
            icon: Icon(Icons.devices_other_outlined),
            selectedIcon: Icon(Icons.devices_other),
            label: 'Devices',
          ),
        ],
      ),
    );
  }
}
