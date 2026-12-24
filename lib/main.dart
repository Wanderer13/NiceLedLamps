import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'ble/lamp_registry.dart';

final LampRegistry appRegistry = LampRegistry();

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // One slow lamp must not hold back the others.
  FlutterBluePlus.setOperationQueueMode(OperationQueueMode.perDevice);
  runApp(LedApp(registry: appRegistry));
}
