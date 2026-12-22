import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../patterns/software_patterns.dart';
import '../protocol/lamp_models.dart';
import '../protocol/magic_home_protocol.dart';
import '../wifi/discovery.dart';
import '../wifi/magic_home_client.dart';
import 'lamp_connection.dart';
import 'scanner.dart';

class VisibleLamp {
  VisibleLamp({
    required this.id,
    required this.name,
    required this.link,
    required this.family,
    required this.likelyLamp,
    this.rssi,
    this.ip,
    this.bleDevice,
  });

  final String id;
  final String name;
  final LampLink link;
  final ProtocolFamily family;
  final bool likelyLamp;
  final int? rssi;
  final String? ip;
  final BluetoothDevice? bleDevice;
}

class LampRegistry extends ChangeNotifier {
  static const int maxBleConnections = 6;

  final BleScanner _scanner = BleScanner();
  final BleLampConnector _bleConnector = BleLampConnector();
  final WifiLampDiscovery _wifiDiscovery = WifiLampDiscovery();

  final Map<String, VisibleLamp> _visible = {};
  final Map<String, ConnectedLamp> _connected = {};
  final Map<String, int> _seenOrder = {};
  final Map<String, StreamSubscription<BluetoothConnectionState>> _links = {};
  final Set<String> _intentionalDisconnect = <String>{};
  int _nextOrder = 0;

  bool scanning = false;
  bool connecting = false;
  bool showAllBle = false;
  String status = 'Ready to search';
  String? lastError;
  String? activeId;
  final Set<String> selectedIds = <String>{};

  Timer? _colorTimer;
  Timer? _scanUiTimer;
  final Map<String, _LampSession> _sessions = {};
  Future<void> _writeChain = Future<void>.value();
  StreamSubscription<BluetoothAdapterState>? _adapterSub;

  List<VisibleLamp> get visible => garlands;

  List<VisibleLamp> get garlands {
    final items = _visible.values.where((lamp) {
      if (lamp.link == LampLink.wifi) return true;
      return lamp.likelyLamp || _connected.containsKey(lamp.id);
    }).toList();
    items.sort(_byStableOrder);
    return items;
  }

  List<VisibleLamp> get otherBluetooth {
    final items = _visible.values.where((lamp) {
      return lamp.link == LampLink.bluetooth &&
          !lamp.likelyLamp &&
          !_connected.containsKey(lamp.id);
    }).toList();
    items.sort(_byStableOrder);
    return items;
  }

  int _byStableOrder(VisibleLamp a, VisibleLamp b) {
    final left = _seenOrder[a.id] ?? 1 << 30;
    final right = _seenOrder[b.id] ?? 1 << 30;
    if (left != right) return left.compareTo(right);
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  void _rememberOrder(String id) {
    _seenOrder.putIfAbsent(id, () => _nextOrder++);
  }

  List<ConnectedLamp> get connected => _connected.values.toList();

  bool isConnected(String id) => _connected.containsKey(id);

  ConnectedLamp? get activeLamp {
    final id = activeId;
    if (id == null) return null;
    return _connected[id];
  }

  List<ConnectedLamp> get targets {
    final lamp = activeLamp;
    return lamp == null ? const [] : [lamp];
  }

  bool get allTargetsSelected =>
      connected.isNotEmpty && selectedIds.length == connected.length;

  bool isTargetSelected(String id) => activeId == id;

  RgbColor get color => activeLamp?.color ?? const RgbColor(255, 140, 32);
  int get brightness => activeLamp?.brightness ?? 100;
  int get white => activeLamp?.white ?? 0;
  int get speed => activeLamp?.speed ?? 60;
  bool get powerOn => activeLamp?.powerOn ?? true;
  bool get colorNeeded => activeLamp?.colorNeeded ?? false;
  SoftwarePattern? get activePattern =>
      activeId == null ? null : _sessions[activeId]?.pattern;

  Future<void> startAutoSearch() async {
    _adapterSub ??= FlutterBluePlus.adapterState.listen((state) {
      if (state == BluetoothAdapterState.off) {
        status = 'Turn on Bluetooth';
        notifyListeners();
      }
    });
    await refresh();
  }

  Future<void> refresh() async {
    lastError = null;
    scanning = true;
    status = 'Searching for garlands';
    notifyListeners();

    final wifiFuture = _scanWifi();
    await _scanBle();
    await wifiFuture;

    scanning = false;
    if (lastError == null) {
      if (_connected.isNotEmpty) {
        status = 'Connected: ${_connected.length}';
      } else {
        final count = visible.length;
        status = count == 0 ? 'No garlands found yet' : 'Found: $count';
      }
    }
    notifyListeners();
  }

  Future<void> _scanBle() async {
    if (!_bleSupported) {
      status = 'Bluetooth is available in the Android app';
      return;
    }
    final allowed = await _ensureBlePermissions();
    if (!allowed) {
      lastError = 'Bluetooth permission is required';
      status = lastError!;
      return;
    }
    try {
      final adapter = await FlutterBluePlus.adapterState
          .where((state) => state != BluetoothAdapterState.unknown)
          .first
          .timeout(const Duration(seconds: 4));
      if (adapter != BluetoothAdapterState.on) {
        lastError = 'Turn on Bluetooth';
        status = lastError!;
        return;
      }
      await _scanner.start(
        onHit: (hit) {
          final previous = _visible[hit.id];
          final name = _cleanName(hit.name);
          final changed = previous == null ||
              previous.name != name ||
              previous.family != hit.family ||
              previous.likelyLamp != hit.likelyLamp;
          _rememberOrder(hit.id);
          _visible[hit.id] = VisibleLamp(
            id: hit.id,
            name: name,
            link: LampLink.bluetooth,
            family: hit.family,
            likelyLamp: hit.likelyLamp || (previous?.likelyLamp ?? false),
            rssi: hit.rssi,
            bleDevice: hit.device,
          );
          if (changed) _scheduleScanNotify();
        },
        onError: (error) {
          lastError = 'Scan error: $error';
          notifyListeners();
        },
      );
      await FlutterBluePlus.isScanning.where((value) => value == false).first;
    } catch (error) {
      lastError = 'Bluetooth: $error';
      status = lastError!;
    } finally {
      await _scanner.stop();
    }
  }

  Future<void> _scanWifi() async {
    try {
      final devices = await _wifiDiscovery.scan();
      for (final device in devices) {
        _rememberWifi(device);
      }
      notifyListeners();
    } catch (error) {
      // Wi-Fi search is optional. Bluetooth results stay on screen.
      if (_visible.isEmpty) {
        status = 'Wi-Fi search is unavailable';
      }
    }
  }

  Future<void> connectVisible(VisibleLamp lamp) async {
    await connectMany([lamp]);
  }

  Future<void> connectMany(List<VisibleLamp> lamps) async {
    if (lamps.isEmpty || connecting) return;
    connecting = true;
    lastError = null;
    final resumeScan = scanning;
    notifyListeners();
    try {
      await _scanner.stop();
      for (final lamp in lamps) {
        if (_connected.containsKey(lamp.id)) {
          selectLamp(lamp.id);
          continue;
        }
        if (lamp.link == LampLink.bluetooth) {
          final bleCount = _connected.values.where((item) => item.link == LampLink.bluetooth).length;
          if (bleCount >= maxBleConnections) {
            lastError = 'You can connect at most $maxBleConnections Bluetooth lamps';
            break;
          }
        }
        status = 'Connecting to ${lamp.name}';
        notifyListeners();
        try {
          if (lamp.link == LampLink.bluetooth) {
            final device = lamp.bleDevice;
            if (device == null) throw StateError('Bluetooth device is missing');
            final connected = await _bleConnector.connect(device: device, name: lamp.name);
            _connected[connected.id] = connected;
            _watchConnection(connected);
            selectLamp(connected.id);
            _rememberOrder(lamp.id);
            _visible[lamp.id] = VisibleLamp(
              id: lamp.id,
              name: _cleanName(lamp.name),
              link: lamp.link,
              family: connected.family,
              likelyLamp: true,
              rssi: lamp.rssi,
              bleDevice: device,
            );
          } else {
            await _connectWifi(lamp.ip ?? lamp.id, name: lamp.name);
          }
        } catch (error) {
          lastError = '${lamp.name}: $error';
        }
      }
      status = _connected.isEmpty ? 'Could not connect' : 'Connected: ${_connected.length}';
    } finally {
      connecting = false;
      notifyListeners();
      if (resumeScan && _connected.isEmpty) {
        unawaited(refresh());
      } else if (_connected.isNotEmpty) {
        unawaited(_scanForMore());
      }
    }
  }

  Future<void> _scanForMore() async {
    if (scanning || connecting || !_bleSupported) return;
    scanning = true;
    notifyListeners();
    try {
      await _scanBle();
    } finally {
      scanning = false;
      if (_connected.isNotEmpty) {
        status = 'Connected: ${_connected.length}';
      }
      notifyListeners();
    }
  }

  Future<void> connectWifiIp(String rawIp, {String? name}) async {
    final ip = rawIp.trim();
    if (!_isIp(ip)) {
      lastError = 'Enter an address such as 192.168.1.50';
      notifyListeners();
      return;
    }
    if (connecting) return;
    connecting = true;
    lastError = null;
    status = 'Connecting to $ip';
    notifyListeners();
    try {
      await _connectWifi(ip, name: name);
      status = 'Connected: ${_connected.length}';
    } catch (error) {
      lastError = 'Wi-Fi $ip: $error';
      status = 'Could not connect';
    } finally {
      connecting = false;
      notifyListeners();
    }
  }

  Future<void> _connectWifi(String ip, {String? name}) async {
    final client = MagicHomeClient();
    try {
      await client.connect(ip);
    } catch (error) {
      await client.disconnect();
      rethrow;
    }
    final lamp = ConnectedLamp(
      id: ip,
      name: name ?? 'Wi-Fi $ip',
      link: LampLink.wifi,
      family: ProtocolFamily.magicHome,
    )..wifiClient = client;
    _connected[ip] = lamp;
    selectLamp(ip);
    _rememberOrder(ip);
    _visible[ip] = VisibleLamp(
      id: ip,
      name: lamp.name,
      link: LampLink.wifi,
      family: ProtocolFamily.magicHome,
      likelyLamp: true,
      ip: ip,
    );
  }

  Future<void> disconnect(String id) async {
    _intentionalDisconnect.add(id);
    await _links.remove(id)?.cancel();
    _stopSession(id);
    final lamp = _connected.remove(id);
    selectedIds.remove(id);
    if (activeId == id) {
      activeId = _connected.keys.isEmpty ? null : _connected.keys.first;
      selectedIds
        ..clear()
        ..addAll([?activeId]);
    }
    await lamp?.disconnect();
    _intentionalDisconnect.remove(id);
    if (_connected.isEmpty) stopPattern();
    status = _connected.isEmpty ? 'No garlands connected' : 'Connected: ${_connected.length}';
    notifyListeners();
  }

  void _watchConnection(ConnectedLamp lamp) {
    final device = lamp.bleDevice;
    if (device == null) return;
    unawaited(_links.remove(lamp.id)?.cancel());
    var sawConnected = device.isConnected;
    _links[lamp.id] = device.connectionState.listen((state) {
      if (state == BluetoothConnectionState.connected) {
        sawConnected = true;
        return;
      }
      if (state == BluetoothConnectionState.disconnected && sawConnected) {
        sawConnected = false;
        unawaited(_restoreConnection(lamp.id));
      }
    });
  }

  Future<void> _restoreConnection(String id) async {
    if (_intentionalDisconnect.contains(id)) return;
    if (connecting) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (_intentionalDisconnect.contains(id) || connecting) return;
    }
    if (!_connected.containsKey(id)) return;
    final visible = _visible[id];
    final device = visible?.bleDevice ?? _connected[id]?.bleDevice;
    if (device == null) return;

    status = 'Keeping connection to ${visible?.name ?? _connected[id]?.name ?? 'garland'}';
    notifyListeners();
    try {
      await _scanner.stop();
      final restored = await _bleConnector.connect(
        device: device,
        name: visible?.name ?? _connected[id]!.name,
      );
      if (_intentionalDisconnect.contains(id)) {
        await restored.disconnect();
        return;
      }
      restored.color = _connected[id]?.color ?? restored.color;
      restored.brightness = _connected[id]?.brightness ?? restored.brightness;
      restored.powerOn = _connected[id]?.powerOn ?? restored.powerOn;
      restored.white = _connected[id]?.white ?? restored.white;
      restored.speed = _connected[id]?.speed ?? restored.speed;
      _connected[id] = restored;
      if (activeId == null) selectLamp(id);
      _watchConnection(restored);
      status = 'Connected: ${_connected.length}';
      lastError = null;
    } catch (error) {
      _stopSession(id);
      _connected.remove(id);
      selectedIds.remove(id);
      if (activeId == id) {
        activeId = _connected.keys.isEmpty ? null : _connected.keys.first;
        selectedIds
          ..clear()
          ..addAll([?activeId]);
      }
      await _links.remove(id)?.cancel();
      lastError = '${visible?.name ?? id}: connection lost';
      status = _connected.isEmpty ? 'No garlands connected' : 'Connected: ${_connected.length}';
    }
    notifyListeners();
  }

  void setShowAllBle(bool value) {
    showAllBle = value;
    notifyListeners();
  }

  void selectLamp(String id) {
    if (!_connected.containsKey(id)) return;
    activeId = id;
    selectedIds
      ..clear()
      ..add(id);
    _colorTimer?.cancel();
    notifyListeners();
  }

  void setTargetSelected(String id, bool selected) {
    if (!_connected.containsKey(id)) return;
    if (selected) {
      selectLamp(id);
      return;
    }
    if (activeId == id) {
      activeId = null;
      selectedIds.clear();
      notifyListeners();
    }
  }

  void selectAllTargets() {
    if (_connected.isEmpty) return;
    selectLamp(_connected.keys.first);
  }

  void clearTargets() {
    activeId = null;
    selectedIds.clear();
    notifyListeners();
  }

  Future<void> applyPower(bool on) async {
    final lamp = activeLamp;
    if (lamp == null) return;
    stopPattern();
    lamp.powerOn = on;
    notifyListeners();
    await _serialize(() => _forTargets((target) => target.setPower(on)));
  }

  Future<void> applySolidColor() async {
    final lamp = activeLamp;
    if (lamp == null) return;
    stopPattern();
    lamp.colorNeeded = true;
    notifyListeners();
    await applyColor(lamp.color);
  }

  Future<void> applyColor(RgbColor next, {bool immediate = true}) async {
    final lamp = activeLamp;
    final id = activeId;
    if (lamp == null || id == null) return;
    stopPattern();
    lamp.colorNeeded = true;
    lamp.color = next;
    lamp.white = 0;
    lamp.powerOn = true;
    notifyListeners();
    _colorTimer?.cancel();
    if (immediate) {
      await _sendColor(id, next);
      return;
    }
    _colorTimer = Timer(const Duration(milliseconds: 90), () {
      if (activeId == id) unawaited(_sendColor(id, lamp.color));
    });
  }

  Future<void> _sendColor(String id, RgbColor next) async {
    final session = _session(id);
    final epoch = session.epoch;
    await _serialize(() async {
      if (session.epoch != epoch) return;
      final lamp = _connected[id];
      if (lamp == null) return;
      try {
        await lamp.setColor(next);
        lastError = null;
      } catch (error) {
        lastError = '${lamp.name}: $error';
      }
      notifyListeners();
    });
  }

  void previewBrightness(int value) {
    final lamp = activeLamp;
    if (lamp == null) return;
    lamp.brightness = value.clamp(0, 100);
    notifyListeners();
  }

  Future<void> applyBrightness(int value) async {
    final lamp = activeLamp;
    if (lamp == null) return;
    lamp.brightness = value.clamp(0, 100);
    notifyListeners();
    await _serialize(() => lamp.setBrightness(lamp.brightness));
  }

  Future<void> applyWhite(int value) async {
    final lamp = activeLamp;
    if (lamp == null) return;
    stopPattern();
    lamp.white = value.clamp(0, 255);
    lamp.powerOn = true;
    notifyListeners();
    await _serialize(() async {
      if (lamp.supportsWhite) await lamp.setWhite(lamp.white);
    });
  }

  Future<void> applyMode(int modeId) async {
    final lamp = activeLamp;
    if (lamp == null) return;
    stopPattern();
    lamp.colorNeeded = false;
    lamp.powerOn = true;
    notifyListeners();
    await _serialize(() => lamp.setMode(modeId));
  }

  void previewSpeed(int value) {
    final lamp = activeLamp;
    if (lamp == null) return;
    lamp.speed = value.clamp(0, 100);
    notifyListeners();
  }

  Future<void> applySpeed(int value) async {
    final lamp = activeLamp;
    if (lamp == null) return;
    lamp.speed = value.clamp(0, 100);
    notifyListeners();
    await lamp.setSpeed(lamp.speed);
  }

  void startPattern(SoftwarePattern pattern) {
    final id = activeId;
    final lamp = activeLamp;
    if (id == null || lamp == null) return;
    stopPattern();
    final session = _session(id);
    session.pattern = pattern;
    session.engine = SoftwarePatternEngine(pattern);
    lamp.colorNeeded = true;
    lamp.powerOn = true;
    session.timer = Timer.periodic(const Duration(milliseconds: 80), (_) {
      unawaited(_tickPattern(id));
    });
    notifyListeners();
  }

  void stopPattern() {
    final id = activeId;
    if (id == null) return;
    final hadPattern = _sessions[id]?.pattern != null;
    _stopSession(id);
    if (hadPattern) notifyListeners();
  }

  void _stopSession(String id) {
    final session = _sessions[id];
    if (session == null) return;
    session.epoch++;
    session.timer?.cancel();
    session.timer = null;
    session.engine = null;
    session.pattern = null;
  }

  _LampSession _session(String id) => _sessions.putIfAbsent(id, _LampSession.new);

  Future<void> _tickPattern(String id) async {
    final session = _sessions[id];
    final lamp = _connected[id];
    if (session == null || lamp == null || session.busy || session.engine == null) {
      return;
    }
    final epoch = session.epoch;
    final engine = session.engine;
    session.busy = true;
    try {
      await _serialize(() async {
        if (session.epoch != epoch || engine == null || session.engine != engine) {
          return;
        }
        final next = engine.next(lamp.color);
        await lamp.setColor(next, ensurePower: false, remember: false);
      });
    } catch (error) {
      lastError = '${lamp.name}: $error';
      notifyListeners();
    } finally {
      session.busy = false;
    }
  }

  Future<void> _serialize(Future<void> Function() action) {
    final previous = _writeChain;
    final gate = Completer<void>();
    _writeChain = gate.future;
    return previous.catchError((_) {}).then((_) => action()).whenComplete(gate.complete);
  }

  Future<void> _forTargets(
    Future<void> Function(ConnectedLamp lamp) action, {
    bool report = true,
  }) async {
    final lamps = targets;
    if (connected.isEmpty) {
      lastError = 'Connect a garland first';
      notifyListeners();
      return;
    }
    if (lamps.isEmpty) {
      lastError = 'Select at least one garland';
      notifyListeners();
      return;
    }
    final errors = <String>[];
    for (final lamp in lamps) {
      try {
        await action(lamp);
      } catch (error) {
        errors.add('${lamp.name}: $error');
      }
    }
    if (report) {
      lastError = errors.isEmpty ? null : errors.join('\n');
      notifyListeners();
    }
  }

  void _rememberWifi(MagicHomeDevice device) {
    final existing = _visible[device.ip];
    _rememberOrder(device.ip);
    _visible[device.ip] = VisibleLamp(
      id: device.ip,
      name: existing?.name ?? device.name,
      link: LampLink.wifi,
      family: ProtocolFamily.magicHome,
      likelyLamp: true,
      ip: device.ip,
    );
  }

  void _scheduleScanNotify() {
    _scanUiTimer ??= Timer(const Duration(milliseconds: 280), () {
      _scanUiTimer = null;
      notifyListeners();
    });
  }

  String _cleanName(String name) {
    final cleaned = name.replaceAll(RegExp(r'\s+'), ' ').trim();
    return cleaned.isEmpty ? 'Unnamed device' : cleaned;
  }

  Future<bool> _ensureBlePermissions() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    final permissions = <Permission>[
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
    ];
    final statuses = await permissions.request();
    final scan = statuses[Permission.bluetoothScan];
    final connect = statuses[Permission.bluetoothConnect];
    if ((scan?.isGranted ?? false) && (connect?.isGranted ?? false)) {
      return true;
    }
    final location = await Permission.locationWhenInUse.request();
    return location.isGranted;
  }

  bool get _bleSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  bool _isIp(String value) {
    final parts = value.split('.');
    if (parts.length != 4) return false;
    for (final part in parts) {
      final number = int.tryParse(part);
      if (number == null || number < 0 || number > 255) return false;
    }
    return true;
  }

  @visibleForTesting
  void attachConnectedForTest(ConnectedLamp lamp) {
    _connected[lamp.id] = lamp;
    _rememberOrder(lamp.id);
    selectLamp(lamp.id);
  }

  @visibleForTesting
  void rememberVisibleForTest(VisibleLamp lamp) {
    _rememberOrder(lamp.id);
    _visible[lamp.id] = lamp;
    notifyListeners();
  }

  @override
  void dispose() {
    for (final id in _sessions.keys.toList()) {
      _stopSession(id);
    }
    _colorTimer?.cancel();
    _scanUiTimer?.cancel();
    _adapterSub?.cancel();
    for (final link in _links.values) {
      unawaited(link.cancel());
    }
    unawaited(_scanner.stop());
    for (final lamp in _connected.values) {
      unawaited(lamp.disconnect());
    }
    super.dispose();
  }
}

class _LampSession {
  SoftwarePattern? pattern;
  SoftwarePatternEngine? engine;
  Timer? timer;
  int epoch = 0;
  bool busy = false;
}
