import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'ble/lamp_registry.dart';

final LampRegistry appRegistry = LampRegistry();

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(LedApp(registry: appRegistry));
}
