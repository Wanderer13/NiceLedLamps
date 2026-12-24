import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../patterns/software_patterns.dart';
import '../permissions/app_permissions.dart';
import '../protocol/lamp_models.dart';
import '../protocol/lednet_protocol.dart';
import '../protocol/magic_home_protocol.dart';
import '../wifi/discovery.dart';
import '../wifi/magic_home_client.dart';
import 'keep_alive.dart';
import 'lamp_connection.dart';
import 'lamp_store.dart';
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
  LampRegistry({LampStore? store}) : _store = store ?? PrefsLampStore();

  static const int maxBleConnections = 6;

  final LampStore _store;
  final BleScanner _scanner = BleScanner();
  final BleLampConnector _bleConnector = BleLampConnector();
  final WifiLampDiscovery _wifiDiscovery = WifiLampDiscovery();
  final Map<String, SavedLamp> _remembered = {};
  final Map<String, SoftwarePattern> _heldPatterns = {};
  final Set<String> _waiting = <String>{};

  final Map<String, VisibleLamp> _visible = {};
  final Map<String, ConnectedLamp> _connected = {};
  final Map<String, int> _seenOrder = {};
  final Map<String, StreamSubscription<BluetoothConnectionState>> _links = {};
  final Set<String> _intentionalDisconnect = <String>{};
  int _nextOrder = 0;

  bool scanning = false;
  bool connecting = false;
  bool showAllBle = false;
  bool bluetoothOff = false;
  bool showStatusIcon = true;
  String status = 'Ready to search';
  String? lastError;
  String? activeId;
  final Set<String> selectedIds = <String>{};

  Timer? _colorTimer;
  Timer? _scanUiTimer;
  Timer? _retryTimer;
  Timer? _paceTimer;
  Timer? _watchdog;
  int _paceTick = 0;
  bool _paceBusy = false;
  DateTime _paceBusySince = DateTime.fromMillisecondsSinceEpoch(0);
  final Map<String, _LampSession> _sessions = {};
  final Map<String, Future<void>> _writeChains = {};
  StreamSubscription<BluetoothAdapterState>? _adapterSub;
  bool _autoSearchStarted = false;
  bool _retrying = false;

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

  bool isWaiting(String id) => _waiting.contains(id);

  int get waitingCount => _waiting.length;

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

  RgbColor get color {
    final lamp = activeLamp;
    if (lamp == null) return const RgbColor(255, 140, 32);
    if (activePattern == SoftwarePattern.pace) {
      final slot = lamp.paceSlot.clamp(0, lamp.paceColors.length - 1);
      return lamp.paceColors[slot];
    }
    return lamp.color;
  }

  List<RgbColor> get paceColors =>
      activeLamp?.paceColors ?? SoftwarePatternEngine.defaultPaceColors;

  int get paceSlot => activeLamp?.paceSlot ?? 0;
  int get brightness => activeLamp?.brightness ?? 100;
  int get white => activeLamp?.white ?? 0;
  int get speed => activeLamp?.speed ?? 60;
  bool get powerOn => activeLamp?.powerOn ?? true;
  bool get colorNeeded => activeLamp?.colorNeeded ?? false;
  SoftwarePattern? get activePattern {
    final id = activeId;
    if (id == null) return null;
    return _sessions[id]?.pattern ?? _heldPatterns[id];
  }
  int? get activeModeId => activeLamp?.activeModeId;

  bool get paceChaseActive =>
      _connected.keys.any(_lampHasPace) ||
      _heldPatterns.values.any((pattern) => pattern == SoftwarePattern.pace);

  String get paceLineHint {
    final lamp = activeLamp;
    if (lamp == null) return 'Pace walks the chosen colors along a line.';
    if (lamp.family == ProtocolFamily.lednet || lamp.isAddressableMagicHome) {
      return 'Pace walks the chosen colors LED by LED along this garland.';
    }
    if (lamp.family == ProtocolFamily.mrStar ||
        lamp.family == ProtocolFamily.magicHome) {
      return 'Pace stores the chosen colors on this lamp so the chase keeps running.';
    }
    if (_connected.length > 1) {
      return 'Pace paints a moving color line across the connected garlands.';
    }
    return 'Pace cycles the chosen colors on this garland.';
  }

  bool _lampHasPace(String id) =>
      _sessions[id]?.pattern == SoftwarePattern.pace ||
      _heldPatterns[id] == SoftwarePattern.pace;

  SoftwarePattern? _patternFor(String id) =>
      _sessions[id]?.pattern ?? _heldPatterns[id];

  bool _lampHasPaint(String id) {
    final pattern = _patternFor(id);
    final lamp = _connected[id];
    return pattern != null &&
        pattern.usesLampPaint &&
        lamp != null &&
        _usesStoredEffect(lamp, pattern);
  }

  bool _usesStoredEffect(ConnectedLamp lamp, SoftwarePattern pattern) {
    if (!pattern.usesLampPaint) return false;
    if (lamp.family == ProtocolFamily.lednet) return true;
    if (lamp.family == ProtocolFamily.mrStar && pattern == SoftwarePattern.pace) {
      return true;
    }
    if (lamp.family == ProtocolFamily.magicHome &&
        (pattern == SoftwarePattern.pace || lamp.isAddressableMagicHome)) {
      return true;
    }
    return false;
  }

  bool _paceNeedsPhoneTimer() {
    return _connected.values.any(
      (lamp) =>
          _lampHasPace(lamp.id) &&
          lamp.reachable &&
          !_usesStoredEffect(lamp, SoftwarePattern.pace),
    );
  }

  Future<void> handleAppResumed() async {
    _releaseStuckTicks();
    for (final lamp in _connected.values) {
      final pattern = _heldPatterns[lamp.id] ?? _sessions[lamp.id]?.pattern;
      if (pattern == null || !lamp.reachable) continue;
      if (pattern == SoftwarePattern.pace) {
        if (_paceNeedsPhoneTimer() && _paceTimer == null) _startPaceChase();
        if (_usesStoredEffect(lamp, SoftwarePattern.pace) && !lamp.lampPaintActive) {
          unawaited(_paintLampPattern(lamp, SoftwarePattern.pace));
        }
        continue;
      }
      if (_usesStoredEffect(lamp, pattern)) {
        if (!lamp.lampPaintActive) {
          unawaited(_paintLampPattern(lamp, pattern));
        }
        continue;
      }
      if (_sessions[lamp.id]?.timer == null) {
        _startPatternFor(lamp.id, pattern);
      }
    }
    if (_waiting.isNotEmpty) {
      await retryHeld();
    }
    notifyListeners();
  }

  void handleAppBackgrounded() {
    _ensureWatchdog();
  }

  void handleKeepAliveHeartbeat() {
    _releaseStuckTicks();
    for (final lamp in _connected.values) {
      final pattern = _heldPatterns[lamp.id] ?? _sessions[lamp.id]?.pattern;
      if (pattern == null || !lamp.reachable) continue;
      if (_usesStoredEffect(lamp, pattern)) {
        continue;
      }
      if (pattern == SoftwarePattern.pace) {
        if (_paceNeedsPhoneTimer() && _paceTimer == null) {
          _restartPaceTimer();
          unawaited(_tickPaceChase());
        }
        continue;
      }
      if (_sessions[lamp.id]?.timer == null) {
        _startPatternFor(lamp.id, pattern);
      }
    }
  }

  Future<void> startAutoSearch() async {
    _adapterSub ??= FlutterBluePlus.adapterState.listen((state) {
      if (state == BluetoothAdapterState.off) {
        _onBluetoothOff();
      } else if (state == BluetoothAdapterState.on) {
        bluetoothOff = false;
        unawaited(retryHeld());
      }
    });
    if (_autoSearchStarted) {
      if (_waiting.isNotEmpty || _connected.isEmpty) {
        await retryHeld();
      }
      return;
    }
    _autoSearchStarted = true;
    await LampKeepAlive.load();
    showStatusIcon = LampKeepAlive.showStatusIcon;
    await _loadRemembered();
    _holdRememberedPlaceholders();
    _syncKeepAlive();
    _ensureRetry();
    _ensureWatchdog();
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
    await _reconnectRemembered();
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
          if (_waiting.contains(hit.id)) {
            unawaited(retryHeld());
          }
          if (_allRememberedBleVisible()) {
            unawaited(_scanner.stop());
          }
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
      await AppPermissions.ensureStartup();
      await AppPermissions.wifi();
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
        final waiting = _waiting.contains(lamp.id);
        if (_connected.containsKey(lamp.id) && !waiting) {
          selectLamp(lamp.id);
          continue;
        }
        if (lamp.link == LampLink.bluetooth) {
          final bleCount = _connected.entries
              .where((entry) => entry.value.link == LampLink.bluetooth && !_waiting.contains(entry.key))
              .length;
          if (!waiting && bleCount >= maxBleConnections) {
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
            final saved = _remembered[lamp.id];
            if (saved != null) _copySavedOnto(connected, saved);
            connected.reachable = true;
            _waiting.remove(connected.id);
            _connected[connected.id] = connected;
            _watchConnection(connected);
            selectLamp(connected.id);
            await _rememberConnected(connected);
            if (saved != null) {
              await _applySavedState(saved);
            } else if (paceChaseActive) {
              _startPaceChase();
            }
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
          if (_remembered.containsKey(lamp.id)) {
            _markWaiting(lamp.id, lamp.name);
          } else {
            lastError = '${lamp.name}: $error';
          }
        }
      }
      status = _statusAfterLinkChange();
    } finally {
      connecting = false;
      notifyListeners();
      _syncKeepAlive();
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
      _syncKeepAlive();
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
    final pixels = client.pixelCount;
    if (pixels != null) {
      lamp.queriedLedCount = pixels;
      lamp.ledCountFromLamp = true;
      lamp.ledCountReady = true;
      lamp.ledCount = pixels;
    }
    final saved = _remembered[ip];
    if (saved != null) _copySavedOnto(lamp, saved);
    lamp.reachable = true;
    _waiting.remove(ip);
    _connected[ip] = lamp;
    selectLamp(ip);
    await _rememberConnected(lamp);
    if (saved != null) {
      await _applySavedState(saved);
    } else if (paceChaseActive) {
      _startPaceChase();
    }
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
    _remembered.remove(id);
    _waiting.remove(id);
    _heldPatterns.remove(id);
    await _persistRemembered();
    if (_connected.isEmpty) unawaited(stopPattern());
    status = _statusAfterLinkChange();
    _syncKeepAlive();
    _ensureRetry();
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
    if (bluetoothOff) {
      _markWaiting(id, _connected[id]?.name ?? id);
      return;
    }
    final visible = _visible[id];
    final device = visible?.bleDevice ?? _connected[id]?.bleDevice ?? (_bleSupported ? BluetoothDevice.fromId(id) : null);
    if (device == null) {
      _markWaiting(id, _connected[id]?.name ?? id);
      return;
    }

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
      final previous = _connected[id];
      restored.color = previous?.color ?? restored.color;
      restored.paceColors = List<RgbColor>.from(
        previous?.paceColors ?? restored.paceColors,
      );
      restored.paceSlot = previous?.paceSlot ?? restored.paceSlot;
      restored.brightness = previous?.brightness ?? restored.brightness;
      restored.powerOn = previous?.powerOn ?? restored.powerOn;
      restored.white = previous?.white ?? restored.white;
      restored.speed = previous?.speed ?? restored.speed;
      restored.activeModeId = previous?.activeModeId;
      restored.colorNeeded = previous?.colorNeeded ?? restored.colorNeeded;
      restored.segmentCount = previous?.segmentCount ?? restored.segmentCount;
      restored.ledCount = previous?.ledCount ?? restored.ledCount;
      restored.queriedLedCount = previous?.queriedLedCount ?? restored.queriedLedCount;
      restored.ledCountOverride = previous?.ledCountOverride ?? restored.ledCountOverride;
      restored.ledCountReady = previous?.ledCountReady ?? restored.ledCountReady;
      restored.ledCountFromLamp = previous?.ledCountFromLamp ?? restored.ledCountFromLamp;
      restored.colorOrder = previous?.colorOrder ?? restored.colorOrder;
      restored.applyLedCountOverride(restored.ledCountOverride);
      restored.reportedSegments = previous?.reportedSegments ?? restored.reportedSegments;
      restored.reachable = true;
      _waiting.remove(id);
      _connected[id] = restored;
      if (activeId == null) selectLamp(id);
      _watchConnection(restored);
      final saved = _remembered[id];
      if (saved != null) await _applySavedState(saved);
      status = _statusAfterLinkChange();
      lastError = null;
    } catch (error) {
      _markWaiting(id, visible?.name ?? _connected[id]?.name ?? id);
    }
    _syncKeepAlive();
    _ensureRetry();
    notifyListeners();
  }

  void setShowAllBle(bool value) {
    showAllBle = value;
    notifyListeners();
  }

  Future<void> setShowStatusIcon(bool value) async {
    showStatusIcon = value;
    await LampKeepAlive.setShowStatusIcon(value);
    _syncKeepAlive();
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
    await stopPattern();
    lamp.powerOn = on;
    notifyListeners();
    if (lamp.reachable) {
      await _serializeLamp(lamp.id, () => _forTargets((target) => target.setPower(on)));
    }
    await _persistRemembered();
  }

  Future<void> applySolidColor() async {
    final lamp = activeLamp;
    if (lamp == null) return;
    await stopPattern();
    lamp.colorNeeded = true;
    notifyListeners();
    await applyColor(lamp.color);
  }

  void selectPaceSlot(int slot) {
    final lamp = activeLamp;
    if (lamp == null || lamp.paceColors.isEmpty) return;
    lamp.paceSlot = slot.clamp(0, lamp.paceColors.length - 1);
    notifyListeners();
  }

  Future<void> addPaceColor([RgbColor? color]) async {
    final lamp = activeLamp;
    if (lamp == null) return;
    if (lamp.paceColors.length >= SoftwarePatternEngine.maxPaceColors) return;
    lamp.paceColors.add(color ?? colorForPaceAdd(lamp));
    lamp.paceSlot = lamp.paceColors.length - 1;
    _syncPacePalette(lamp);
    notifyListeners();
    await _repaintActiveLampModes();
    await _persistRemembered();
  }

  Future<void> removePaceColor() async {
    final lamp = activeLamp;
    if (lamp == null) return;
    if (lamp.paceColors.length <= SoftwarePatternEngine.minPaceColors) return;
    final slot = lamp.paceSlot.clamp(0, lamp.paceColors.length - 1);
    lamp.paceColors.removeAt(slot);
    lamp.paceSlot = slot.clamp(0, lamp.paceColors.length - 1);
    _syncPacePalette(lamp);
    notifyListeners();
    await _repaintActiveLampModes();
    await _persistRemembered();
  }

  void _syncPacePalette(ConnectedLamp source) {
    if (!paceChaseActive) return;
    for (final lamp in _connected.values) {
      if (identical(lamp, source)) continue;
      lamp.paceColors = List<RgbColor>.from(source.paceColors);
      lamp.paceSlot = source.paceSlot.clamp(0, lamp.paceColors.length - 1);
    }
  }

  RgbColor colorForPaceAdd(ConnectedLamp lamp) {
    const extras = [
      RgbColor(0, 180, 255),
      RgbColor(255, 80, 160),
      RgbColor(255, 255, 255),
      RgbColor(255, 170, 90),
    ];
    for (final color in extras) {
      if (lamp.paceColors.every((item) => item.hex != color.hex)) return color;
    }
    return extras[lamp.paceColors.length % extras.length];
  }

  Future<void> applyColor(RgbColor next, {bool immediate = true}) async {
    final lamp = activeLamp;
    final id = activeId;
    if (lamp == null || id == null) return;
    if (activePattern == SoftwarePattern.pace) {
      final slot = lamp.paceSlot.clamp(0, lamp.paceColors.length - 1);
      lamp.paceColors[slot] = next;
      lamp.colorNeeded = true;
      lamp.white = 0;
      lamp.powerOn = true;
      _syncPacePalette(lamp);
      notifyListeners();
      _colorTimer?.cancel();
      if (immediate) {
        await _repaintActiveLampModes();
        await _persistRemembered();
        return;
      }
      _colorTimer = Timer(const Duration(milliseconds: 90), () {
        if (activeId == id) {
          unawaited(_repaintActiveLampModes());
          unawaited(_persistRemembered());
        }
      });
      return;
    }
    lamp.colorNeeded = true;
    lamp.color = next;
    lamp.white = 0;
    lamp.powerOn = true;
    notifyListeners();
    await stopPattern();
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
    await _serializeLamp(id, () async {
      if (session.epoch != epoch) return;
      final lamp = _connected[id];
      if (lamp == null) return;
      if (!lamp.reachable) return;
      try {
        await lamp.setColor(next);
        lastError = null;
      } catch (error) {
        lastError = '${lamp.name}: $error';
      }
      notifyListeners();
    });
    await _persistRemembered();
  }

  ColorOrder get colorOrder => activeLamp?.colorOrder ?? ColorOrder.rgb;

  int get ledCount => activeLamp?.ledCount ?? LednetProtocol.defaultLedCount;

  String get ledCountSource => activeLamp?.ledCountSource ?? 'fallback';

  bool get showLedCount =>
      activeLamp?.family == ProtocolFamily.lednet ||
      (activeLamp?.isAddressableMagicHome ?? false);

  List<RgbColor> get paintPreview {
    final lamp = activeLamp;
    final pattern = activePattern;
    if (lamp == null || pattern == null || !pattern.usesLampPaint) {
      return const [];
    }
    if (lamp.family == ProtocolFamily.lednet || lamp.isAddressableMagicHome) {
      return [
        for (final color in SoftwarePatternEngine.lampPicture(
          pattern,
          lamp.ledCount,
          paceColors: lamp.paceColors,
        ))
          lamp.wireColor(color),
      ];
    }
    if (pattern == SoftwarePattern.pace && _connected.length > 1) {
      final lamps = _connected.values.toList();
      return [
        for (var i = 0; i < lamps.length; i++)
          lamps[i].wireColor(
            SoftwarePatternEngine.paceLampColor(
              paceColors: lamp.paceColors,
              lampIndex: i,
              tick: 0,
            ),
          ),
      ];
    }
    final picture = SoftwarePatternEngine.lampPicture(
      pattern,
      1,
      paceColors: lamp.paceColors,
    );
    return [lamp.wireColor(picture.first)];
  }

  Future<void> applyColorOrder(ColorOrder order) async {
    final lamp = activeLamp;
    if (lamp == null) return;
    lamp.colorOrder = order;
    notifyListeners();
    if (lamp.reachable) {
      await _resendCurrentLight(lamp);
    }
    await _persistRemembered();
  }

  Future<void> testColorChannel(RgbColor color) async {
    final lamp = activeLamp;
    if (lamp == null || !lamp.reachable) return;
    lamp.colorNeeded = true;
    lamp.color = color;
    lamp.white = 0;
    lamp.powerOn = true;
    notifyListeners();
    await stopPattern();
    await _sendColor(lamp.id, color);
  }

  Future<void> applyLedCountOverride(int count) async {
    final lamp = activeLamp;
    if (lamp == null) return;
    lamp.applyLedCountOverride(count);
    notifyListeners();
    if (lamp.reachable) {
      await _repaintIfNeeded(lamp);
    }
    await _persistRemembered();
  }

  Future<void> useLampLedCount() async {
    final lamp = activeLamp;
    if (lamp == null) return;
    lamp.applyLedCountOverride(null);
    if (lamp.reachable && lamp.family == ProtocolFamily.lednet) {
      await _serializeLamp(lamp.id, () => lamp.queryLedCount());
    }
    notifyListeners();
    if (lamp.reachable) {
      await _repaintIfNeeded(lamp);
    }
    await _persistRemembered();
  }

  Future<void> _resendCurrentLight(ConnectedLamp lamp) async {
    final pattern = _patternFor(lamp.id);
    if (pattern != null && _usesStoredEffect(lamp, pattern)) {
      await _paintLampPattern(lamp, pattern);
      return;
    }
    if (pattern != null) {
      return;
    }
    if (lamp.white > 0 && lamp.supportsWhite) {
      await _serializeLamp(lamp.id, () => lamp.setWhite(lamp.white));
      return;
    }
    await _sendColor(lamp.id, lamp.color);
  }

  Future<void> _repaintIfNeeded(ConnectedLamp lamp) async {
    final pattern = _patternFor(lamp.id);
    if (pattern != null && _usesStoredEffect(lamp, pattern)) {
      await _paintLampPattern(lamp, pattern);
    }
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
    if (lamp.reachable) {
      await _serializeLamp(lamp.id, () async {
        if (_lampHasPaint(lamp.id)) {
          await _paintLampPattern(lamp, _patternFor(lamp.id)!);
          return;
        }
        await lamp.setBrightness(lamp.brightness);
      });
    }
    await _persistRemembered();
  }

  Future<void> applyWhite(int value) async {
    final lamp = activeLamp;
    if (lamp == null) return;
    lamp.white = value.clamp(0, 255);
    lamp.powerOn = true;
    lamp.colorNeeded = true;
    notifyListeners();
    await stopPattern();
    if (lamp.reachable) {
      await _serializeLamp(lamp.id, () async {
        if (lamp.supportsWhite) await lamp.setWhite(lamp.white);
      });
    }
    await _persistRemembered();
  }

  Future<void> applyMode(int modeId) async {
    final lamp = activeLamp;
    if (lamp == null) return;
    await stopPattern();
    lamp.colorNeeded = false;
    lamp.powerOn = true;
    lamp.activeModeId = modeId;
    notifyListeners();
    if (lamp.reachable) {
      await _serializeLamp(lamp.id, () => lamp.setMode(modeId));
    }
    notifyListeners();
    await _persistRemembered();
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
    if (paceChaseActive) {
      for (final other in _connected.values) {
        other.speed = lamp.speed;
      }
      _restartPaceTimer();
      if (_paceNeedsPhoneTimer()) {
        unawaited(_tickPaceChase());
      }
      await _updateStoredMotionSpeed();
    } else {
      final id = activeId;
      if (id != null) {
        _restartPatternTimer(id);
        unawaited(_tickPattern(id));
      }
      if (_lampHasPaint(lamp.id)) {
        await _updateStoredMotionSpeed();
      }
    }
    if (lamp.reachable) {
      await _serializeLamp(lamp.id, () => lamp.setSpeed(lamp.speed));
    }
    await _persistRemembered();
  }

  Future<void> startPattern(SoftwarePattern pattern) async {
    final id = activeId;
    if (id == null) return;
    if (pattern == SoftwarePattern.pace) {
      await _stopPaceChase();
      await stopPattern();
      _startPaceChase();
      notifyListeners();
      unawaited(_persistRemembered());
      return;
    }
    await _stopPaceChase();
    await stopPattern();
    _startPatternFor(id, pattern);
    notifyListeners();
    unawaited(_persistRemembered());
  }

  void _startPatternFor(String id, SoftwarePattern pattern) {
    final lamp = _connected[id];
    if (lamp == null) return;
    if (pattern == SoftwarePattern.pace) {
      _startPaceChase();
      return;
    }
    _stopSession(id);
    lamp.colorNeeded = pattern.needsColor;
    lamp.powerOn = true;
    lamp.activeModeId = null;
    if (!lamp.reachable) {
      _heldPatterns[id] = pattern;
      return;
    }
    _heldPatterns.remove(id);
    final session = _session(id);
    session.pattern = pattern;
    session.engine = SoftwarePatternEngine(pattern);
    if (_usesStoredEffect(lamp, pattern)) {
      unawaited(_paintLampPattern(lamp, pattern));
      return;
    }
    session.timer = Timer.periodic(_patternInterval(lamp.speed, pattern, lamp), (_) {
      unawaited(_tickPattern(id));
    });
    unawaited(_tickPattern(id));
    _ensureWatchdog();
  }

  void _startPaceChase() {
    final source = activeLamp;
    if (source == null) return;
    unawaited(_stopPaceChase(keepHeld: false, stopPaint: false));
    for (final lamp in _connected.values) {
      _stopSession(lamp.id);
      lamp.paceColors = List<RgbColor>.from(source.paceColors);
      lamp.paceSlot = source.paceSlot.clamp(0, lamp.paceColors.length - 1);
      lamp.speed = source.speed;
      lamp.colorNeeded = true;
      lamp.powerOn = true;
      lamp.activeModeId = null;
      if (!lamp.reachable) {
        _heldPatterns[lamp.id] = SoftwarePattern.pace;
        continue;
      }
      _heldPatterns.remove(lamp.id);
      final session = _session(lamp.id);
      session.pattern = SoftwarePattern.pace;
      session.engine = SoftwarePatternEngine(SoftwarePattern.pace);
    }
    _paceTick = 0;
    for (final lamp in _connected.values) {
      if (lamp.reachable && _usesStoredEffect(lamp, SoftwarePattern.pace)) {
        unawaited(_paintLampPattern(lamp, SoftwarePattern.pace));
      }
    }
    _restartPaceTimer();
    if (_paceNeedsPhoneTimer()) {
      unawaited(_tickPaceChase());
    }
    _ensureWatchdog();
  }

  void _restartPaceTimer() {
    _paceTimer?.cancel();
    _paceTimer = null;
    if (!_paceNeedsPhoneTimer()) return;
    final speed = activeLamp?.speed ?? 60;
    _paceTimer = Timer.periodic(
      _patternInterval(speed, SoftwarePattern.pace, activeLamp),
      (_) {
        unawaited(_tickPaceChase());
      },
    );
  }

  Future<void> _stopPaceChase({bool keepHeld = false, bool stopPaint = true}) async {
    _paceTimer?.cancel();
    _paceTimer = null;
    _paceBusy = false;
    for (final id in _connected.keys.toList()) {
      final lamp = _connected[id];
      if (stopPaint && lamp != null && lamp.lampPaintActive) {
        await _stopLampPaint(lamp);
      }
      if (_sessions[id]?.pattern == SoftwarePattern.pace) {
        _stopSession(id);
      }
      if (!keepHeld && _heldPatterns[id] == SoftwarePattern.pace) {
        _heldPatterns.remove(id);
      }
    }
  }

  Future<void> _paintLampPattern(ConnectedLamp lamp, SoftwarePattern pattern) async {
    if (!lamp.reachable || !_usesStoredEffect(lamp, pattern)) return;
    try {
      await _serializeLamp(lamp.id, () async {
        if (lamp.family == ProtocolFamily.lednet) {
          if (!lamp.ledCountReady && lamp.ledCountOverride == null) {
            await lamp.queryLedCount();
          }
          await lamp.ensureLednetMtu();
          await lamp.paintLedPicture(
            SoftwarePatternEngine.lampPicture(
              pattern,
              lamp.ledCount,
              paceColors: lamp.paceColors,
            ),
            motion: pattern.lampMotion,
            speed: lamp.speed,
          );
          return;
        }
        if (lamp.family == ProtocolFamily.mrStar) {
          await lamp.startMrStarChase(lamp.paceColors.length);
          return;
        }
        if (lamp.family == ProtocolFamily.magicHome) {
          final picture = lamp.isAddressableMagicHome
              ? SoftwarePatternEngine.lampPicture(
                  pattern,
                  lamp.ledCount,
                  paceColors: lamp.paceColors,
                )
              : lamp.paceColors;
          await lamp.setCustomPattern(
            pattern == SoftwarePattern.pace
                ? lamp.paceColors
                : _paletteFromPicture(picture, pattern),
          );
        }
      });
      lastError = null;
    } catch (error) {
      lastError = '${lamp.name}: $error';
      notifyListeners();
    }
  }

  List<RgbColor> _paletteFromPicture(List<RgbColor> picture, SoftwarePattern _) {
    final unique = <String, RgbColor>{};
    for (final color in picture) {
      unique.putIfAbsent(color.hex, () => color);
    }
    return unique.values.take(16).toList();
  }

  Future<void> _repaintActiveLampModes() async {
    for (final lamp in _connected.values) {
      final pattern = _patternFor(lamp.id);
      if (pattern == null || !_usesStoredEffect(lamp, pattern) || !lamp.reachable) {
        continue;
      }
      await _paintLampPattern(lamp, pattern);
    }
    if (_paceNeedsPhoneTimer()) {
      unawaited(_tickPaceChase());
    }
  }

  Future<void> _updateStoredMotionSpeed() async {
    for (final lamp in _connected.values) {
      final pattern = _patternFor(lamp.id);
      if (pattern == null || !_usesStoredEffect(lamp, pattern) || !lamp.reachable) {
        continue;
      }
      if (lamp.family == ProtocolFamily.lednet) {
        await _serializeLamp(lamp.id, () {
          return lamp.updatePaintMotion(
            motion: pattern.lampMotion,
            speed: lamp.speed,
            colors: SoftwarePatternEngine.lampPicture(
              pattern,
              lamp.ledCount,
              paceColors: lamp.paceColors,
            ),
          );
        });
        continue;
      }
      await _paintLampPattern(lamp, pattern);
    }
  }

  Future<void> _stopLampPaint(ConnectedLamp lamp) async {
    if (!lamp.reachable) {
      lamp.lampPaintActive = false;
      return;
    }
    try {
      await _serializeLamp(lamp.id, () async {
        if (lamp.family == ProtocolFamily.lednet) {
          await lamp.stopLedPaint();
        } else {
          lamp.lampPaintActive = false;
          await lamp.setColor(lamp.color);
        }
      });
    } catch (_) {
      lamp.lampPaintActive = false;
    }
  }

  void _ensureWatchdog() {
    _watchdog ??= Timer.periodic(const Duration(seconds: 2), (_) {
      _releaseStuckTicks();
    });
  }

  void _releaseStuckTicks() {
    final now = DateTime.now();
    if (_paceBusy && now.difference(_paceBusySince) > const Duration(seconds: 3)) {
      _paceBusy = false;
    }
    for (final session in _sessions.values) {
      if (session.busy &&
          session.busySince != null &&
          now.difference(session.busySince!) > const Duration(seconds: 3)) {
        session.busy = false;
      }
    }
  }

  Duration _patternInterval(
    int speed, [
    SoftwarePattern? pattern,
    ConnectedLamp? lamp,
  ]) {
    final level = speed.clamp(0, 100);
    final floor = lamp?.link == LampLink.wifi ? 20 : 50;
    if (pattern == SoftwarePattern.pace || pattern == SoftwarePattern.holly) {
      final mapped = (120 - (level * 0.7)).round();
      return Duration(milliseconds: mapped.clamp(floor, 120));
    }
    final mapped = (140 - (level * 0.9)).round();
    return Duration(milliseconds: mapped.clamp(floor, 140));
  }

  void _restartPatternTimer(String id) {
    final lamp = _connected[id];
    final session = _sessions[id];
    if (lamp == null || session == null || session.pattern == null) return;
    session.timer?.cancel();
    session.timer = Timer.periodic(_patternInterval(lamp.speed, session.pattern, lamp), (_) {
      unawaited(_tickPattern(id));
    });
  }

  Future<void> stopPattern() async {
    final id = activeId;
    if (paceChaseActive) {
      await _stopPaceChase();
      final lamp = activeLamp;
      if (lamp != null) lamp.colorNeeded = true;
      notifyListeners();
      unawaited(_persistRemembered());
      return;
    }
    if (id == null) return;
    final lamp = _connected[id];
    if (lamp != null && lamp.lampPaintActive) {
      await _stopLampPaint(lamp);
    }
    final hadPattern = _sessions[id]?.pattern != null || _heldPatterns.containsKey(id);
    _stopSession(id);
    _heldPatterns.remove(id);
    if (lamp != null && hadPattern) {
      lamp.colorNeeded = true;
    }
    if (hadPattern) {
      notifyListeners();
      unawaited(_persistRemembered());
    }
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
    if (session == null || lamp == null || !lamp.reachable || session.engine == null) {
      return;
    }
    if (session.pattern == SoftwarePattern.pace) return;
    if (session.pattern != null && _usesStoredEffect(lamp, session.pattern!)) {
      return;
    }
    if (session.busy) {
      session.pendingColor = session.engine!.next(lamp.color, paceColors: lamp.paceColors);
      return;
    }
    final epoch = session.epoch;
    final engine = session.engine;
    session.busy = true;
    session.busySince = DateTime.now();
    try {
      await _serializeLamp(id, () async {
        if (session.epoch != epoch || engine == null || session.engine != engine) {
          return;
        }
        final next = session.pendingColor ??
            engine.next(lamp.color, paceColors: lamp.paceColors);
        session.pendingColor = null;
        await lamp.setColor(next, ensurePower: false, remember: false);
      });
    } catch (error) {
      lastError = '${lamp.name}: $error';
      notifyListeners();
    } finally {
      session.busy = false;
      session.busySince = null;
      final pending = session.pendingColor;
      if (pending != null && session.epoch == epoch) {
        session.pendingColor = null;
        unawaited(_sendPendingPatternColor(id, pending, epoch));
      }
    }
  }

  Future<void> _sendPendingPatternColor(String id, RgbColor next, int epoch) async {
    final session = _sessions[id];
    final lamp = _connected[id];
    if (session == null || lamp == null || !lamp.reachable || session.epoch != epoch) {
      return;
    }
    session.busy = true;
    session.busySince = DateTime.now();
    try {
      await _serializeLamp(id, () async {
        if (session.epoch != epoch) return;
        await lamp.setColor(next, ensurePower: false, remember: false);
      });
    } catch (error) {
      lastError = '${lamp.name}: $error';
      notifyListeners();
    } finally {
      session.busy = false;
      session.busySince = null;
    }
  }

  Future<void> _tickPaceChase() async {
    if (!paceChaseActive || _paceBusy) return;
    _paceBusy = true;
    _paceBusySince = DateTime.now();
    final tick = _paceTick;
    _paceTick++;
    try {
      final lamps = _connected.values.toList();
      final phoneLamps = [
        for (final lamp in lamps)
          if (_lampHasPace(lamp.id) &&
              lamp.reachable &&
              !_usesStoredEffect(lamp, SoftwarePattern.pace))
            lamp,
      ];
      await Future.wait([
        for (var index = 0; index < lamps.length; index++)
          _tickPaceLamp(lamps, phoneLamps, index, tick),
      ]);
    } finally {
      _paceBusy = false;
    }
  }

  Future<void> _tickPaceLamp(
    List<ConnectedLamp> lamps,
    List<ConnectedLamp> phoneLamps,
    int index,
    int tick,
  ) async {
    final lamp = lamps[index];
    if (!_lampHasPace(lamp.id) || !lamp.reachable) return;
    try {
      if (_usesStoredEffect(lamp, SoftwarePattern.pace)) {
        if (!lamp.lampPaintActive) {
          await _paintLampPattern(lamp, SoftwarePattern.pace);
        }
        return;
      }
      final phoneIndex = phoneLamps.indexOf(lamp);
      await _serializeLamp(lamp.id, () async {
        if (phoneLamps.length > 1) {
          await lamp.setColor(
            SoftwarePatternEngine.paceLampColor(
              paceColors: lamp.paceColors,
              lampIndex: phoneIndex < 0 ? index : phoneIndex,
              tick: tick,
            ),
            ensurePower: false,
            remember: false,
          );
        } else {
          await lamp.setColor(
            SoftwarePatternEngine.paceCycleColor(
              paceColors: lamp.paceColors,
              tick: tick,
            ),
            ensurePower: false,
            remember: false,
          );
        }
      });
    } catch (error) {
      lastError = '${lamp.name}: $error';
    }
  }

  Future<void> _serializeLamp(String id, Future<void> Function() action) {
    final previous = _writeChains[id] ?? Future<void>.value();
    final gate = Completer<void>();
    _writeChains[id] = gate.future;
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
    await AppPermissions.ensureStartup();
    return AppPermissions.bluetooth();
  }

  bool get _bleSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  void _syncKeepAlive() {
    final kept = _remembered.isNotEmpty ? _remembered.length : _connected.length;
    unawaited(LampKeepAlive.sync(kept));
  }

  String _statusAfterLinkChange() {
    if (_waiting.isNotEmpty) {
      if (bluetoothOff) {
        return 'Bluetooth is off. Garlands stay saved and reconnect when it is back.';
      }
      return _waiting.length == 1
          ? 'Waiting for a garland to come back in range'
          : 'Waiting for garlands to come back in range';
    }
    if (_connected.isEmpty) return 'No garlands connected';
    return 'Connected: ${_connected.length}';
  }

  void _onBluetoothOff() {
    bluetoothOff = true;
    for (final lamp in _connected.values.toList()) {
      if (lamp.link == LampLink.bluetooth) {
        _markWaiting(lamp.id, lamp.name);
      }
    }
    status = _remembered.isEmpty
        ? 'Turn on Bluetooth'
        : 'Bluetooth is off. Garlands stay saved and reconnect when it is back.';
    lastError = null;
    _syncKeepAlive();
    _ensureRetry();
    notifyListeners();
  }

  void _markWaiting(String id, String name) {
    final lamp = _connected[id];
    if (lamp == null) {
      final saved = _remembered[id];
      if (saved == null) return;
      _holdPlaceholder(saved);
    }
    final held = _connected[id];
    if (held == null) return;
    final pattern = _sessions[id]?.pattern ?? _heldPatterns[id];
    if (pattern != null) _heldPatterns[id] = pattern;
    _stopSession(id);
    held.reachable = false;
    _waiting.add(id);
    _remembered[id] = _snapshot(held);
    unawaited(_persistRemembered());
    status = bluetoothOff
        ? 'Bluetooth is off. Garlands stay saved and reconnect when it is back.'
        : 'Waiting for $name';
    lastError = null;
    _ensureRetry();
    notifyListeners();
  }

  void _holdRememberedPlaceholders() {
    for (final saved in _remembered.values) {
      _holdPlaceholder(saved);
    }
    if (_waiting.isNotEmpty) {
      status = _statusAfterLinkChange();
    }
  }

  void _holdPlaceholder(SavedLamp saved) {
    _rememberOrder(saved.id);
    _visible.putIfAbsent(
      saved.id,
      () => VisibleLamp(
        id: saved.id,
        name: saved.name,
        link: saved.link,
        family: saved.family,
        likelyLamp: true,
        ip: saved.ip,
        bleDevice: saved.link == LampLink.bluetooth && _bleSupported
            ? BluetoothDevice.fromId(saved.id)
            : null,
      ),
    );
    if (_connected.containsKey(saved.id)) {
      _waiting.add(saved.id);
      _connected[saved.id]!.reachable = false;
      return;
    }
    final lamp = ConnectedLamp(
      id: saved.id,
      name: saved.name,
      link: saved.link,
      family: saved.family,
    );
    _copySavedOnto(lamp, saved);
    lamp.reachable = false;
    _connected[saved.id] = lamp;
    _waiting.add(saved.id);
    if (activeId == null) selectLamp(saved.id);
  }

  void _copySavedOnto(ConnectedLamp lamp, SavedLamp saved) {
    lamp.color = saved.color;
    lamp.paceColors = List<RgbColor>.from(saved.paceColors);
    lamp.brightness = saved.brightness;
    lamp.white = saved.white;
    lamp.speed = saved.speed;
    lamp.powerOn = saved.powerOn;
    lamp.activeModeId = saved.modeId;
    lamp.colorOrder = saved.colorOrder;
    lamp.applyLedCountOverride(saved.ledCountOverride);
    if (saved.pattern != null) {
      lamp.colorNeeded = saved.pattern!.needsColor;
      _heldPatterns[saved.id] = saved.pattern!;
    } else if (saved.modeId != null) {
      lamp.colorNeeded = false;
    } else {
      lamp.colorNeeded = true;
    }
  }

  void _ensureRetry() {
    if (_waiting.isEmpty) {
      _retryTimer?.cancel();
      _retryTimer = null;
      return;
    }
    _retryTimer ??= Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(retryHeld());
    });
  }

  Future<void> retryHeld() async {
    if (_retrying || connecting || scanning || _waiting.isEmpty) return;
    _retrying = true;
    try {
      final needsBle = _waiting.any((id) => _connected[id]?.link != LampLink.wifi);
      if (needsBle && _bleSupported) {
        try {
          final adapter = await FlutterBluePlus.adapterState
              .where((state) => state != BluetoothAdapterState.unknown)
              .first
              .timeout(const Duration(seconds: 2));
          if (adapter != BluetoothAdapterState.on) {
            _onBluetoothOff();
            return;
          }
          bluetoothOff = false;
        } catch (_) {
          return;
        }
        if (!scanning) {
          await _scanBle();
        }
      }
      await _reconnectRemembered();
    } finally {
      _retrying = false;
      _ensureRetry();
    }
  }

  bool _isIp(String value) {
    final parts = value.split('.');
    if (parts.length != 4) return false;
    for (final part in parts) {
      final number = int.tryParse(part);
      if (number == null || number < 0 || number > 255) return false;
    }
    return true;
  }

  Future<void> _loadRemembered() async {
    _remembered
      ..clear()
      ..addEntries([
        for (final lamp in await _store.load()) MapEntry(lamp.id, lamp),
      ]);
  }

  Future<void> _rememberConnected(ConnectedLamp lamp) async {
    _remembered[lamp.id] = _snapshot(lamp);
    await _persistRemembered();
  }

  SavedLamp _snapshot(ConnectedLamp lamp) {
    return SavedLamp(
      id: lamp.id,
      name: lamp.name,
      link: lamp.link,
      family: lamp.family,
      ip: lamp.link == LampLink.wifi ? lamp.id : null,
      color: lamp.color,
      paceColors: List<RgbColor>.from(lamp.paceColors),
      brightness: lamp.brightness,
      white: lamp.white,
      speed: lamp.speed,
      powerOn: lamp.powerOn,
      modeId: lamp.activeModeId,
      pattern: _sessions[lamp.id]?.pattern ?? _heldPatterns[lamp.id],
      colorOrder: lamp.colorOrder,
      ledCountOverride: lamp.ledCountOverride,
    );
  }

  Future<void> _persistRemembered() async {
    for (final lamp in _connected.values) {
      _remembered[lamp.id] = _snapshot(lamp);
    }
    await _store.save(_remembered.values.toList());
  }

  bool _allRememberedBleVisible() {
    final pending = _remembered.values.where(
      (lamp) =>
          lamp.link == LampLink.bluetooth &&
          (_waiting.contains(lamp.id) || !_connected.containsKey(lamp.id)),
    );
    return pending.isNotEmpty &&
        pending.every((lamp) => _visible.containsKey(lamp.id));
  }

  Future<void> _reconnectRemembered() async {
    if (_remembered.isEmpty || connecting) return;
    final missing = _remembered.values
        .where((lamp) => _waiting.contains(lamp.id) || !_connected.containsKey(lamp.id))
        .toList();
    if (missing.isEmpty) return;

    status = missing.length == 1
        ? 'Reconnecting to ${missing.first.name}'
        : 'Reconnecting to garlands';
    notifyListeners();

    final targets = <VisibleLamp>[];
    for (final saved in missing) {
      final visible = _visible[saved.id];
      if (visible != null) {
        targets.add(visible);
        continue;
      }
      if (saved.link == LampLink.wifi) {
        targets.add(
          VisibleLamp(
            id: saved.id,
            name: saved.name,
            link: LampLink.wifi,
            family: saved.family,
            likelyLamp: true,
            ip: saved.ip ?? saved.id,
          ),
        );
        continue;
      }
      if (!_bleSupported) continue;
      targets.add(
        VisibleLamp(
          id: saved.id,
          name: saved.name,
          link: LampLink.bluetooth,
          family: saved.family,
          likelyLamp: true,
          bleDevice: BluetoothDevice.fromId(saved.id),
        ),
      );
    }
    if (targets.isEmpty) return;
    await connectMany(targets);
  }

  Future<void> _applySavedState(SavedLamp saved) async {
    final lamp = _connected[saved.id];
    if (lamp == null) return;
    lamp.color = saved.color;
    lamp.paceColors = List<RgbColor>.from(saved.paceColors);
    lamp.brightness = saved.brightness;
    lamp.white = saved.white;
    lamp.speed = saved.speed;
    lamp.powerOn = saved.powerOn;
    try {
      if (!saved.powerOn) {
        await lamp.setPower(false);
      } else if (saved.pattern != null) {
        lamp.colorNeeded = saved.pattern!.needsColor;
        _startPatternFor(saved.id, saved.pattern!);
      } else if (saved.modeId != null) {
        lamp.colorNeeded = false;
        lamp.activeModeId = saved.modeId;
        await lamp.setSpeed(saved.speed);
        await lamp.setBrightness(saved.brightness);
        await lamp.setMode(saved.modeId!);
      } else if (saved.white > 0 && lamp.supportsWhite) {
        lamp.colorNeeded = true;
        await lamp.setWhite(saved.white);
      } else {
        lamp.colorNeeded = true;
        await lamp.setColor(saved.color);
        await lamp.setBrightness(saved.brightness);
      }
      lastError = null;
    } catch (error) {
      lastError = '${lamp.name}: $error';
    }
    notifyListeners();
    await _persistRemembered();
  }

  @visibleForTesting
  int patternIntervalMsForTest(
    int speed,
    SoftwarePattern pattern, {
    bool wifi = false,
  }) {
    final lamp = ConnectedLamp(
      id: 'interval',
      name: 'interval',
      link: wifi ? LampLink.wifi : LampLink.bluetooth,
      family: wifi ? ProtocolFamily.magicHome : ProtocolFamily.elk,
    );
    return _patternInterval(speed, pattern, lamp).inMilliseconds;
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

  @visibleForTesting
  Future<void> holdRememberedForTest() async {
    await _loadRemembered();
    _holdRememberedPlaceholders();
    notifyListeners();
  }

  @override
  void dispose() {
    for (final id in _sessions.keys.toList()) {
      _stopSession(id);
    }
    _colorTimer?.cancel();
    _scanUiTimer?.cancel();
    _retryTimer?.cancel();
    _paceTimer?.cancel();
    _watchdog?.cancel();
    _adapterSub?.cancel();
    for (final link in _links.values) {
      unawaited(link.cancel());
    }
    unawaited(_scanner.stop());
    for (final lamp in _connected.values) {
      unawaited(lamp.disconnect());
    }
    unawaited(LampKeepAlive.sync(0));
    super.dispose();
  }
}

class _LampSession {
  SoftwarePattern? pattern;
  SoftwarePatternEngine? engine;
  Timer? timer;
  int epoch = 0;
  bool busy = false;
  DateTime? busySince;
  RgbColor? pendingColor;
}
