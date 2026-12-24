import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../patterns/lamp_modes.dart';
import '../patterns/software_patterns.dart';
import '../permissions/app_permissions.dart';
import '../protocol/lamp_models.dart';
import '../protocol/lednet_protocol.dart';
import '../protocol/magic_home_protocol.dart';
import '../wifi/discovery.dart';
import '../wifi/magic_home_client.dart';
import '../wifi/wifi_link.dart';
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

  /// Shortest pause between two updates of one lamp while a slider moves.
  static const Duration _updateGap = Duration(milliseconds: 150);

  final LampStore _store;
  final BleScanner _scanner = BleScanner();
  final BleLampConnector _bleConnector = BleLampConnector();
  final WifiLampDiscovery _wifiDiscovery = WifiLampDiscovery();
  final Map<String, SavedLamp> _remembered = {};
  final Set<String> _waiting = <String>{};

  final Map<String, VisibleLamp> _visible = {};
  final Map<String, ConnectedLamp> _connected = {};
  final Map<String, int> _seenOrder = {};
  final Map<String, StreamSubscription<BluetoothConnectionState>> _links = {};
  final Set<String> _intentionalDisconnect = <String>{};
  final Map<String, _Outbox> _outboxes = {};

  /// Bluetooth devices heard during the current or latest scan.
  final Set<String> _heard = <String>{};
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

  Timer? _scanUiTimer;
  Timer? _retryTimer;
  StreamSubscription<BluetoothAdapterState>? _adapterSub;
  bool _autoSearchStarted = false;
  bool _retrying = false;
  bool _scannedForMore = false;
  Future<void>? _bleScan;
  bool _disposed = false;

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
  SoftwarePattern? get activePattern => activeLamp?.pattern;
  int? get activeModeId => activeLamp?.activeModeId;

  String get paceLineHint {
    final lamp = activeLamp;
    if (lamp == null) return 'Pace walks the chosen colors along a line.';
    if (!lamp.usesColor(SoftwarePattern.pace)) {
      return 'This lamp plays Pace with its own built-in colors, not the colors below.';
    }
    switch (lamp.family) {
      case ProtocolFamily.lednet:
        return 'Pace walks the chosen colors LED by LED along this garland.';
      case ProtocolFamily.mrStar:
        return 'The number of colors picks one of the chases built into this lamp.';
      case ProtocolFamily.magicHome:
      case ProtocolFamily.elk:
      case ProtocolFamily.triones:
      case ProtocolFamily.magicBlue:
      case ProtocolFamily.unknown:
        return 'Pace steps through the chosen colors on this lamp.';
    }
  }

  /// Lamps play modes on their own, so only lost links need attention here.
  Future<void> handleAppResumed() async {
    if (_waiting.isNotEmpty) await retryHeld();
    notifyListeners();
  }

  void handleKeepAliveHeartbeat() {
    if (_waiting.isNotEmpty) unawaited(retryHeld());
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
        status = _statusAfterLinkChange();
      } else {
        final count = visible.length;
        status = count == 0 ? 'No garlands found yet' : 'Found: $count';
      }
    }
    notifyListeners();
    await _reconnectRemembered();
  }

  /// A search started during another one joins it, so neither cuts the other off.
  Future<void> _scanBle() {
    return _bleScan ??= _runBleScan().whenComplete(() => _bleScan = null);
  }

  Future<void> _runBleScan() async {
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
      _heard.clear();
      await _scanner.start(
        onHit: (hit) {
          _heard.add(hit.id);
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
          if (_allWaitingBleHeard()) {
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
            if (waiting && !_waiting.contains(lamp.id)) {
              await connected.disconnect(); // Released while it was connecting.
              continue;
            }
            await _adopt(connected);
            _watchConnection(connected);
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
            if (error is WifiBlocked) lastError = '$error';
          } else if (error is WifiBlocked) {
            lastError = '$error';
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

  /// Looks once for further garlands. Later searches start with a tap.
  Future<void> _scanForMore() async {
    if (_scannedForMore || scanning || connecting || !_bleSupported) return;
    _scannedForMore = true;
    scanning = true;
    notifyListeners();
    try {
      await _scanBle();
    } finally {
      scanning = false;
      if (_connected.isNotEmpty) status = _statusAfterLinkChange();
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
    if (_connected.containsKey(ip) && !_waiting.contains(ip)) {
      selectLamp(ip);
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
      lastError = error is WifiBlocked ? '$error' : 'Wi-Fi $ip: $error';
      status = 'Could not connect';
    } finally {
      connecting = false;
      _syncKeepAlive();
      notifyListeners();
    }
  }

  Future<void> _connectWifi(String ip, {String? name}) async {
    final client = MagicHomeClient();
    final waiting = _waiting.contains(ip);
    try {
      await WifiLink.run(() => client.connect(ip));
    } catch (_) {
      await client.disconnect();
      if (await WifiLink.vpnBlocksWifi()) throw const WifiBlocked();
      rethrow;
    }
    if (waiting && !_waiting.contains(ip)) {
      await client.disconnect(); // Released while it was connecting.
      return;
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
    client.onClosed = () {
      if (identical(_connected[ip], lamp)) _markWaiting(ip, lamp.name);
    };
    await _adopt(lamp);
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

  /// Puts a fresh link in place of the held lamp and sends it the wanted light.
  Future<void> _adopt(ConnectedLamp lamp) async {
    final previous = _connected[lamp.id];
    if (previous != null) {
      _remembered[lamp.id] = _snapshot(previous);
      unawaited(previous.release());
    }
    final saved = _remembered[lamp.id];
    if (saved != null) {
      if (previous != null && previous.ledCountFromLamp && !lamp.ledCountFromLamp) {
        lamp.queriedLedCount = previous.queriedLedCount;
        lamp.ledCountFromLamp = true;
        lamp.ledCountReady = true;
      }
      _copySavedOnto(lamp, saved);
      lamp.paceSlot = previous?.paceSlot ?? 0;
    }
    lamp.reachable = true;
    _waiting.remove(lamp.id);
    _connected[lamp.id] = lamp;
    if (saved == null || activeId == null) selectLamp(lamp.id);
    if (saved != null) unawaited(_push(lamp, _Change.values));
    await _persistRemembered();
  }

  /// Lists a Wi-Fi lamp found by the network scan on the Garlands tab.
  void addFoundWifiLamp(String ip, {String name = ''}) {
    if (_visible.containsKey(ip)) return;
    _rememberOrder(ip);
    _visible[ip] = VisibleLamp(
      id: ip,
      name: name.isEmpty ? 'Wi-Fi lamp $ip' : name,
      link: LampLink.wifi,
      family: ProtocolFamily.magicHome,
      likelyLamp: true,
      ip: ip,
    );
    notifyListeners();
  }

  Future<void> disconnect(String id) async {
    _intentionalDisconnect.add(id);
    await _links.remove(id)?.cancel();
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
    await _persistRemembered();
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

  /// One quick attempt after a drop. The retry timer takes over if it fails.
  Future<void> _restoreConnection(String id) async {
    final lamp = _connected[id];
    if (lamp == null || _intentionalDisconnect.contains(id)) return;
    _markWaiting(id, lamp.name);
    final saved = _remembered[id];
    if (bluetoothOff || saved == null) return;
    await connectMany([_visible[id] ?? _targetFor(saved)]);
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

  /// Records what changed and sends the lamp's current state.
  ///
  /// Only the latest wanted state matters, so taps made while a command is on
  /// its way are merged instead of queued.
  Future<void> _push(ConnectedLamp lamp, Iterable<_Change> changes) {
    if (!lamp.reachable) return Future<void>.value(); // Sent on reconnect.
    final outbox = _outboxes.putIfAbsent(lamp.id, _Outbox.new);
    outbox.pending.addAll(changes);
    return outbox.running ??= _drain(lamp.id, outbox);
  }

  Future<void> _drain(String id, _Outbox outbox) async {
    await Future<void>.value(); // Lets changes from one tap travel together.
    while (outbox.pending.isNotEmpty) {
      final work = {...outbox.pending};
      outbox.pending.clear();
      final lamp = _connected[id];
      if (_disposed || lamp == null || !lamp.reachable) continue;
      try {
        await _send(lamp, work);
        lastError = null;
      } catch (error) {
        if (lamp.reachable) lastError = '${lamp.name}: $error';
      }
      notifyListeners();
      if (outbox.pending.isNotEmpty) await Future<void>.delayed(_updateGap);
    }
    outbox.running = null;
  }

  Future<void> _send(ConnectedLamp lamp, Set<_Change> work) async {
    if (work.contains(_Change.power)) await lamp.setPower(lamp.powerOn);
    // A lamp that is off keeps its settings and gets them when it is turned on.
    if (!lamp.powerOn) return;
    final look = work.contains(_Change.look);
    if (look) {
      await _sendLook(lamp);
    } else if (work.contains(_Change.speed)) {
      await lamp.setSpeed(lamp.speed);
    }
    if (!lamp.powerOn || !work.contains(_Change.brightness)) return;
    if (look && lamp.lookSetsBrightness) return;
    await lamp.setBrightness(lamp.brightness);
  }

  Future<void> _sendLook(ConnectedLamp lamp) {
    final pattern = lamp.pattern;
    if (pattern != null) return lamp.playPattern(pattern);
    final modeId = lamp.activeModeId;
    if (modeId != null) return lamp.setMode(modeId);
    if (lamp.white > 0 && lamp.supportsWhite) return lamp.setWhite(lamp.white);
    return lamp.setColor(lamp.color);
  }

  /// Shows the change at once, sends it, and saves it unless a drag goes on.
  Future<void> _apply(
    ConnectedLamp lamp,
    Iterable<_Change> changes, {
    bool save = true,
  }) async {
    notifyListeners();
    final sending = _push(lamp, changes);
    if (save) await _persistRemembered();
    await sending;
  }

  /// A new look also turns the lamp on.
  Future<void> _applyLook(ConnectedLamp lamp, {bool save = true}) {
    final wasOff = !lamp.powerOn;
    lamp.powerOn = true;
    return _apply(
      lamp,
      wasOff ? _Change.values : const [_Change.look],
      save: save,
    );
  }

  void _setSteady(ConnectedLamp lamp) {
    lamp.pattern = null;
    lamp.activeModeId = null;
    lamp.colorNeeded = true;
  }

  Future<void> applyPower(bool on) async {
    final lamp = activeLamp;
    if (lamp == null) return;
    lamp.powerOn = on;
    await _apply(lamp, on ? _Change.values : const [_Change.power]);
  }

  Future<void> applySolidColor() async {
    final lamp = activeLamp;
    if (lamp == null) return;
    _setSteady(lamp);
    lamp.white = 0;
    await _applyLook(lamp);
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
    await _applyPacePalette(lamp);
  }

  Future<void> removePaceColor() async {
    final lamp = activeLamp;
    if (lamp == null) return;
    if (lamp.paceColors.length <= SoftwarePatternEngine.minPaceColors) return;
    final slot = lamp.paceSlot.clamp(0, lamp.paceColors.length - 1);
    lamp.paceColors.removeAt(slot);
    lamp.paceSlot = slot.clamp(0, lamp.paceColors.length - 1);
    await _applyPacePalette(lamp);
  }

  Future<void> _applyPacePalette(ConnectedLamp lamp, {bool save = true}) {
    final played = lamp.pattern == SoftwarePattern.pace &&
        lamp.usesColor(SoftwarePattern.pace);
    if (played) return _applyLook(lamp, save: save);
    return _apply(lamp, const [], save: save);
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

  /// Uses [next] for the selected lamp. Pass `immediate: false` while dragging.
  Future<void> applyColor(RgbColor next, {bool immediate = true}) async {
    final lamp = activeLamp;
    if (lamp == null) return;
    final pattern = lamp.pattern;
    if (pattern == SoftwarePattern.pace) {
      final slot = lamp.paceSlot.clamp(0, lamp.paceColors.length - 1);
      lamp.paceColors[slot] = next;
      await _applyPacePalette(lamp, save: immediate);
      return;
    }
    lamp.color = next;
    lamp.white = 0;
    if (pattern == null || !lamp.usesColor(pattern)) _setSteady(lamp);
    await _applyLook(lamp, save: immediate);
  }

  ColorOrder get colorOrder => activeLamp?.colorOrder ?? ColorOrder.rgb;

  int get ledCount => activeLamp?.ledCount ?? LednetProtocol.defaultLedCount;

  String get ledCountSource => activeLamp?.ledCountSource ?? 'fallback';

  bool get showLedCount =>
      activeLamp?.family == ProtocolFamily.lednet ||
      (activeLamp?.isAddressableMagicHome ?? false);

  /// The colors this lamp gets for the active mode, repeated along the strip.
  List<RgbColor> get paintPreview {
    final lamp = activeLamp;
    final pattern = activePattern;
    if (lamp == null || pattern == null || !pattern.usesLampPaint) {
      return const [];
    }
    final palette = switch (lamp.family) {
      ProtocolFamily.lednet => segmentEffectFor(
        pattern,
        color: lamp.color,
        paceColors: lamp.paceColors,
      ).palette,
      ProtocolFamily.magicHome => paletteEffectFor(
        pattern,
        color: lamp.color,
        paceColors: lamp.paceColors,
      )?.palette,
      _ => null,
    };
    if (palette == null || palette.isEmpty) return const [];
    final count = showLedCount ? lamp.ledCount : palette.length;
    return [
      for (var i = 0; i < count; i++) palette[i % palette.length],
    ];
  }

  Future<void> applyColorOrder(ColorOrder order) async {
    final lamp = activeLamp;
    if (lamp == null) return;
    lamp.colorOrder = order;
    await _applyLook(lamp);
  }

  Future<void> testColorChannel(RgbColor color) async {
    final lamp = activeLamp;
    if (lamp == null || !lamp.reachable) return;
    _setSteady(lamp);
    await applyColor(color);
  }

  Future<void> applyLedCountOverride(int count) async {
    final lamp = activeLamp;
    if (lamp == null) return;
    lamp.applyLedCountOverride(count);
    await _apply(lamp, const []);
  }

  Future<void> useLampLedCount() async {
    final lamp = activeLamp;
    if (lamp == null) return;
    lamp.applyLedCountOverride(null);
    if (lamp.reachable && lamp.family == ProtocolFamily.lednet) {
      await lamp.queryLedCount();
    }
    await _apply(lamp, const []);
  }

  Future<void> previewBrightness(int value) => _setBrightness(value, save: false);

  Future<void> applyBrightness(int value) => _setBrightness(value);

  Future<void> _setBrightness(int value, {bool save = true}) async {
    final lamp = activeLamp;
    if (lamp == null) return;
    final next = value.clamp(0, 100);
    final changed = lamp.brightness != next;
    lamp.brightness = next;
    await _apply(lamp, [if (changed) _Change.brightness], save: save);
  }

  Future<void> previewSpeed(int value) => _setSpeed(value, save: false);

  Future<void> applySpeed(int value) => _setSpeed(value);

  Future<void> _setSpeed(int value, {bool save = true}) async {
    final lamp = activeLamp;
    if (lamp == null) return;
    final next = value.clamp(0, 100);
    final changed = lamp.speed != next;
    lamp.speed = next;
    await _apply(lamp, [if (changed) _Change.speed], save: save);
  }

  /// Sets the white level. Pass `immediate: false` while dragging.
  Future<void> applyWhite(int value, {bool immediate = true}) async {
    final lamp = activeLamp;
    if (lamp == null) return;
    _setSteady(lamp);
    lamp.white = value.clamp(0, 255);
    await _applyLook(lamp, save: immediate);
  }

  Future<void> applyMode(int modeId) async {
    final lamp = activeLamp;
    if (lamp == null) return;
    lamp.pattern = null;
    lamp.activeModeId = modeId;
    lamp.colorNeeded = false;
    await _applyLook(lamp);
  }

  /// Starts a mode on the selected lamp. The lamp then plays it by itself.
  Future<void> startPattern(SoftwarePattern pattern) async {
    final lamp = activeLamp;
    if (lamp == null) return;
    lamp.pattern = pattern;
    lamp.activeModeId = null;
    lamp.colorNeeded = pattern.needsColor;
    await _applyLook(lamp);
  }

  /// Ends the mode and returns to the steady light.
  Future<void> stopPattern() async {
    final lamp = activeLamp;
    if (lamp == null || lamp.pattern == null) return;
    _setSteady(lamp);
    await _applyLook(lamp);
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
    lamp.pattern = saved.pattern;
    lamp.colorOrder = saved.colorOrder;
    lamp.applyLedCountOverride(saved.ledCountOverride);
    if (saved.pattern != null) {
      lamp.colorNeeded = saved.pattern!.needsColor;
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
    _retryTimer ??= Timer.periodic(const Duration(seconds: 30), (_) {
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
      pattern: lamp.pattern,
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

  bool _allWaitingBleHeard() {
    final pending = _remembered.values.where(
      (lamp) => lamp.link == LampLink.bluetooth && _waiting.contains(lamp.id),
    );
    return pending.isNotEmpty && pending.every((lamp) => _heard.contains(lamp.id));
  }

  VisibleLamp _targetFor(SavedLamp saved) {
    final bluetooth = saved.link == LampLink.bluetooth;
    return VisibleLamp(
      id: saved.id,
      name: saved.name,
      link: saved.link,
      family: saved.family,
      likelyLamp: true,
      ip: bluetooth ? null : saved.ip ?? saved.id,
      bleDevice: bluetooth && _bleSupported ? BluetoothDevice.fromId(saved.id) : null,
    );
  }

  Future<void> _reconnectRemembered() async {
    if (_remembered.isEmpty || connecting) return;
    // A garland that is off or away would block the list for a whole timeout,
    // so only garlands heard in the last scan are tried.
    final targets = [
      for (final saved in _remembered.values)
        if (_waiting.contains(saved.id) || !_connected.containsKey(saved.id))
          if (saved.link == LampLink.wifi || _heard.contains(saved.id))
            _visible[saved.id] ?? _targetFor(saved),
    ];
    if (targets.isEmpty) return;
    status = targets.length == 1
        ? 'Reconnecting to ${targets.first.name}'
        : 'Reconnecting to garlands';
    notifyListeners();
    await connectMany(targets);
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
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _scanUiTimer?.cancel();
    _retryTimer?.cancel();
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

/// A part of the lamp's wanted state that still has to be sent.
enum _Change { power, look, brightness, speed }

class _Outbox {
  final Set<_Change> pending = <_Change>{};
  Future<void>? running;
}
