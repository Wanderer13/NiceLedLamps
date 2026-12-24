import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'ble/keep_alive.dart';
import 'ble/lamp_registry.dart';
import 'ui/home_shell.dart';

class LedApp extends StatefulWidget {
  const LedApp({super.key, this.autoScan = true, this.registry});

  final bool autoScan;
  final LampRegistry? registry;

  @override
  State<LedApp> createState() => _LedAppState();
}

class _LedAppState extends State<LedApp> with WidgetsBindingObserver {
  late final LampRegistry _registry;
  late final bool _ownsRegistry;

  @override
  void initState() {
    super.initState();
    _ownsRegistry = widget.registry == null;
    _registry = widget.registry ?? LampRegistry();
    WidgetsBinding.instance.addObserver(this);
    LampKeepAlive.listen(_registry.handleKeepAliveHeartbeat);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_registry.handleAppResumed());
      return;
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _registry.handleAppBackgrounded();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsRegistry) _registry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Nice LED Lamps',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFFFB020),
          brightness: Brightness.dark,
        ),
      ),
      home: HomeShell(registry: _registry, autoScan: widget.autoScan),
    );
  }
}
