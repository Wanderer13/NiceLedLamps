import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../patterns/software_patterns.dart';
import '../protocol/elk_protocol.dart';
import '../protocol/lamp_models.dart';
import '../protocol/lednet_protocol.dart';
import '../protocol/magic_home_protocol.dart';
import '../protocol/mrstar_protocol.dart';
import '../protocol/protocol_detector.dart';
import '../protocol/zengge_ble_protocol.dart';
import '../wifi/magic_home_client.dart';

class ConnectedLamp {
  ConnectedLamp({
    required this.id,
    required this.name,
    required this.link,
    required this.family,
  });

  final String id;
  final String name;
  final LampLink link;
  ProtocolFamily family;

  BluetoothDevice? bleDevice;
  BluetoothCharacteristic? writeCharacteristic;
  BluetoothCharacteristic? notifyCharacteristic;
  MagicHomeClient? wifiClient;
  int segmentCount = LednetProtocol.defaultSegments;
  int ledCount = LednetProtocol.defaultLedCount;
  bool ledCountReady = false;
  int? activeModeId;
  int _lednetSeq = 1;
  StreamSubscription<List<int>>? _notifySub;
  Completer<List<int>>? _stateWait;
  List<int>? _lastState;

  bool powerOn = true;
  RgbColor color = const RgbColor(255, 160, 40);
  List<RgbColor> paceColors = List<RgbColor>.from(SoftwarePatternEngine.defaultPaceColors);
  int paceSlot = 0;
  int brightness = 100;
  int white = 0;
  int speed = 60;
  bool colorNeeded = true;
  bool reachable = true;
  bool lampPaintActive = false;
  DateTime _lastWrite = DateTime.fromMillisecondsSinceEpoch(0);

  bool get supportsWhite {
    return family == ProtocolFamily.triones ||
        family == ProtocolFamily.magicBlue ||
        family == ProtocolFamily.magicHome ||
        family == ProtocolFamily.lednet;
  }

  Future<void> setPower(bool on) async {
    powerOn = on;
    activeModeId = null;
    switch (family) {
      case ProtocolFamily.elk:
        await _writeBle(ElkProtocol.power(on));
        if (on) {
          await _writeBle(ElkProtocol.color(color.r, color.g, color.b));
          await _writeBle(ElkProtocol.brightness(brightness));
        }
      case ProtocolFamily.triones:
      case ProtocolFamily.magicBlue:
        await _writeBle(ZenggeBleProtocol.power(on));
        if (on) await _writeBle(_scaledBleColor());
      case ProtocolFamily.magicHome:
        await _writeWifi(MagicHomeProtocol.power(on));
        if (on) await _writeWifi(_wifiColor());
      case ProtocolFamily.mrStar:
        await _writeBle(MrStarProtocol.power(on));
        if (on) {
          await _writeBle(MrStarProtocol.color(color.r, color.g, color.b));
          await _writeBle(MrStarProtocol.brightness(brightness));
        }
      case ProtocolFamily.lednet:
        await _writeBle(LednetProtocol.power(on, seq: _nextLednetSeq()));
        if (on) await _writeBle(_lednetColor());
      case ProtocolFamily.unknown:
        throw StateError('Lamp protocol is unknown');
    }
  }

  Future<void> setColor(
    RgbColor next, {
    bool ensurePower = true,
    bool remember = true,
  }) async {
    if (remember) {
      color = next;
      white = 0;
      powerOn = true;
      activeModeId = null;
    }
    switch (family) {
      case ProtocolFamily.elk:
        await _writeBle(ElkProtocol.color(next.r, next.g, next.b));
      case ProtocolFamily.triones:
      case ProtocolFamily.magicBlue:
        await _writeBle(_scaledBleColor(next));
      case ProtocolFamily.magicHome:
        await _writeWifi(_wifiColor(next));
      case ProtocolFamily.mrStar:
        if (ensurePower) await _writeBle(MrStarProtocol.power(true));
        await _writeBle(MrStarProtocol.color(next.r, next.g, next.b));
        if (ensurePower) await _writeBle(MrStarProtocol.brightness(brightness));
      case ProtocolFamily.lednet:
        if (ensurePower) {
          await _writeBle(LednetProtocol.power(true, seq: _nextLednetSeq()));
        }
        await _writeBle(_lednetColor(next));
      case ProtocolFamily.unknown:
        throw StateError('Lamp protocol is unknown');
    }
  }

  Future<void> setSegmentColors(List<RgbColor> colors) async {
    if (family != ProtocolFamily.lednet) {
      if (colors.isEmpty) return;
      await setColor(colors.first, ensurePower: false, remember: false);
      return;
    }
    powerOn = true;
    activeModeId = null;
    final count = segmentCount.clamp(1, LednetProtocol.defaultSegments);
    await _writeBle(
      LednetProtocol.segmentColors(
        colors,
        brightness: brightness,
        segments: count,
        seq: _nextLednetSeq(),
      ),
    );
  }

  Future<void> listenLednetNotify() async {
    if (family != ProtocolFamily.lednet) return;
    final notify = notifyCharacteristic;
    if (notify == null) return;
    try {
      await notify.setNotifyValue(true);
    } catch (_) {
      return;
    }
    await _notifySub?.cancel();
    _notifySub = notify.onValueReceived.listen(_onLednetNotify);
  }

  void _onLednetNotify(List<int> value) {
    final payload = LednetProtocol.extractStatePayload(value);
    if (payload == null) return;
    _lastState = payload;
    final pending = _stateWait;
    if (pending != null && !pending.isCompleted) {
      pending.complete(payload);
    }
  }

  Future<int> queryLedCount() async {
    if (family != ProtocolFamily.lednet) return ledCount;
    await listenLednetNotify();
    final waiter = Completer<List<int>>();
    _stateWait = waiter;
    try {
      await _writeBle(LednetProtocol.stateQuery(seq: _nextLednetSeq()));
      final payload = await waiter.future.timeout(const Duration(seconds: 3));
      final parsed = LednetProtocol.parseLedCount(payload);
      if (parsed != null) {
        ledCount = parsed;
        ledCountReady = true;
      }
    } catch (_) {
      final cached = _lastState;
      final parsed = cached == null ? null : LednetProtocol.parseLedCount(cached);
      if (parsed != null) {
        ledCount = parsed;
        ledCountReady = true;
      }
    } finally {
      if (identical(_stateWait, waiter)) _stateWait = null;
    }
    return ledCount;
  }

  Future<void> paintLedPicture(
    List<RgbColor> colors, {
    required int motion,
    int speed = 60,
  }) async {
    if (family != ProtocolFamily.lednet) {
      if (colors.isEmpty) return;
      await setColor(colors.first, ensurePower: false, remember: false);
      return;
    }
    powerOn = true;
    activeModeId = null;
    if (!ledCountReady) {
      await queryLedCount();
    }
    final picture = colors.isEmpty
        ? List<RgbColor>.filled(ledCount, color)
        : [
            for (var i = 0; i < ledCount; i++) colors[i % colors.length],
          ];
    final groups = LednetProtocol.groupPaintLeds(picture);
    final motionSpeed = lampMotionSpeed(speed);
    for (final group in groups) {
      await _writeBle(
        LednetProtocol.paint(
          leds: group.leds,
          ledCount: ledCount,
          r: group.color.r,
          g: group.color.g,
          b: group.color.b,
          brightness: brightness,
          motion: motion,
          speed: motionSpeed,
          seq: _nextLednetSeq(),
        ),
      );
    }
    lampPaintActive = motion != LednetProtocol.paintStill;
  }

  Future<void> stopLedPaint() async {
    if (family != ProtocolFamily.lednet) return;
    await paintLedPicture(
      List<RgbColor>.filled(ledCount, color),
      motion: LednetProtocol.paintStill,
      speed: speed,
    );
  }

  Future<void> setBrightness(int percent) async {
    brightness = percent.clamp(0, 100);
    switch (family) {
      case ProtocolFamily.elk:
        await _writeBle(ElkProtocol.brightness(brightness));
      case ProtocolFamily.triones:
      case ProtocolFamily.magicBlue:
        if (white > 0) {
          await _writeBle(ZenggeBleProtocol.white(_scaledWhite()));
        } else {
          await _writeBle(_scaledBleColor());
        }
      case ProtocolFamily.magicHome:
        if (white > 0) {
          await _writeWifi(
            MagicHomeProtocol.white(_scaledWhite(), nineByte: wifiClient?.nineByte ?? false),
          );
        } else {
          await _writeWifi(_wifiColor());
        }
      case ProtocolFamily.mrStar:
        await _writeBle(MrStarProtocol.brightness(brightness));
      case ProtocolFamily.lednet:
        if (activeModeId != null) {
          await _writeBle(
            LednetProtocol.scene(
              activeModeId!,
              speed: speed,
              brightness: brightness,
              seq: _nextLednetSeq(),
            ),
          );
        } else if (white > 0) {
          await setWhite(white);
        } else {
          await _writeBle(_lednetColor());
        }
      case ProtocolFamily.unknown:
        throw StateError('Lamp protocol is unknown');
    }
  }

  Future<void> setWhite(int level) async {
    white = level.clamp(0, 255);
    powerOn = true;
    activeModeId = null;
    switch (family) {
      case ProtocolFamily.triones:
      case ProtocolFamily.magicBlue:
        await _writeBle(ZenggeBleProtocol.white(_scaledWhite()));
      case ProtocolFamily.magicHome:
        await _writeWifi(
          MagicHomeProtocol.white(_scaledWhite(), nineByte: wifiClient?.nineByte ?? false),
        );
      case ProtocolFamily.lednet:
        final scaled = _scaledWhite();
        await _writeBle(
          LednetProtocol.color(
            scaled,
            scaled,
            scaled,
            brightness: 100,
            segments: segmentCount,
            seq: _nextLednetSeq(),
          ),
        );
      case ProtocolFamily.elk:
      case ProtocolFamily.mrStar:
      case ProtocolFamily.unknown:
        throw StateError('This lamp has no separate white channel');
    }
  }

  Future<void> setMode(int modeId) async {
    powerOn = true;
    activeModeId = modeId;
    switch (family) {
      case ProtocolFamily.elk:
        await _writeBle(ElkProtocol.speed(speed));
        await _writeBle(ElkProtocol.mode(modeId));
      case ProtocolFamily.triones:
      case ProtocolFamily.magicBlue:
        await _writeBle(ZenggeBleProtocol.mode(modeId, speed));
      case ProtocolFamily.magicHome:
        await _writeWifi(MagicHomeProtocol.mode(modeId, speed));
      case ProtocolFamily.mrStar:
        await _writeBle(MrStarProtocol.power(true));
        await _writeBle(MrStarProtocol.speed(speed));
        await _writeBle(MrStarProtocol.mode(modeId));
      case ProtocolFamily.lednet:
        await _writeBle(LednetProtocol.power(true, seq: _nextLednetSeq()));
        await _writeBle(
          LednetProtocol.scene(
            modeId,
            speed: speed,
            brightness: brightness,
            seq: _nextLednetSeq(),
          ),
        );
      case ProtocolFamily.unknown:
        throw StateError('Lamp protocol is unknown');
    }
  }

  Future<void> setSpeed(int percent) async {
    speed = percent.clamp(0, 100);
    if (family == ProtocolFamily.elk) {
      await _writeBle(ElkProtocol.speed(speed));
    } else if (family == ProtocolFamily.mrStar) {
      await _writeBle(MrStarProtocol.speed(speed));
    } else if (family == ProtocolFamily.lednet && activeModeId != null) {
      await _writeBle(
        LednetProtocol.scene(
          activeModeId!,
          speed: speed,
          brightness: brightness,
          seq: _nextLednetSeq(),
        ),
      );
    }
  }

  Future<void> disconnect() async {
    await _notifySub?.cancel();
    _notifySub = null;
    final pending = _stateWait;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(StateError('Lamp disconnected'));
    }
    _stateWait = null;
    final notify = notifyCharacteristic;
    if (notify != null) {
      try {
        await notify.setNotifyValue(false);
      } catch (_) {
        // The lamp may already be gone.
      }
    }
    if (bleDevice != null) {
      try {
        await bleDevice!.disconnect();
      } catch (_) {
        // The lamp may already be gone.
      }
    }
    await wifiClient?.disconnect();
  }

  Uint8List _scaledBleColor([RgbColor? value]) {
    final scaled = (value ?? color).scaled(brightness);
    return ZenggeBleProtocol.color(scaled.r, scaled.g, scaled.b);
  }

  Uint8List _lednetColor([RgbColor? value]) {
    final next = value ?? color;
    return LednetProtocol.color(
      next.r,
      next.g,
      next.b,
      brightness: brightness,
      segments: segmentCount,
      seq: _nextLednetSeq(),
    );
  }

  int _nextLednetSeq() {
    final seq = _lednetSeq;
    _lednetSeq = (_lednetSeq + 1) & 0xFF;
    if (_lednetSeq == 0) _lednetSeq = 1;
    return seq;
  }

  Uint8List _wifiColor([RgbColor? value]) {
    final scaled = (value ?? color).scaled(brightness);
    return MagicHomeProtocol.color(
      r: scaled.r,
      g: scaled.g,
      b: scaled.b,
      nineByte: wifiClient?.nineByte ?? false,
    );
  }

  int _scaledWhite() => ((white * brightness) / 100).round().clamp(0, 255);

  static int lampMotionSpeed(int speed) {
    return ((speed.clamp(0, 100) * 1.5).round()).clamp(1, 100);
  }

  Future<void> _writeWifi(Uint8List frame) async {
    final client = wifiClient;
    if (client == null) throw StateError('Wi-Fi lamp is not connected');
    await _pace();
    await client.send(frame);
  }

  Future<void> ensureLednetMtu() async {
    if (family != ProtocolFamily.lednet) return;
    final device = bleDevice;
    if (device == null) return;
    final needed = max(
          LednetProtocol.frameLengthForSegments(segmentCount),
          LednetProtocol.frameLengthForPaint(ledCount),
        ) +
        3;
    if (device.mtuNow >= needed) return;
    try {
      await device.requestMtu(512);
    } catch (_) {
      try {
        await device.requestMtu(185);
      } catch (_) {
        // Long writes still carry the segment frame at the default MTU.
      }
    }
  }

  Future<void> _writeBle(Uint8List frame) async {
    final characteristic = writeCharacteristic;
    if (characteristic == null) throw StateError('Lamp is not connected');
    final payload = family == ProtocolFamily.elk
        ? ElkProtocol.prepareWrite(frame, name)
        : frame;
    await _pace();
    final mtu = bleDevice?.mtuNow ?? 23;
    final longWrite = family == ProtocolFamily.lednet &&
        LednetProtocol.needsLongWrite(mtu, payload.length);
    // LEDnet accepts both write modes. A response makes failed commands visible.
    try {
      await characteristic.write(
        payload,
        withoutResponse: false,
        allowLongWrite: longWrite,
      );
    } catch (_) {
      if (family == ProtocolFamily.lednet) {
        await ensureLednetMtu();
        final retryMtu = bleDevice?.mtuNow ?? 23;
        final retryLong = LednetProtocol.needsLongWrite(retryMtu, payload.length);
        try {
          await characteristic.write(
            payload,
            withoutResponse: false,
            allowLongWrite: retryLong,
          );
          return;
        } catch (_) {
          // Fall through to the opposite write type.
        }
      }
      await characteristic.write(
        payload,
        withoutResponse: true,
      );
    }
  }

  Future<void> _pace() async {
    final elapsed = DateTime.now().difference(_lastWrite);
    const minGap = Duration(milliseconds: 50);
    if (elapsed < minGap) {
      await Future<void>.delayed(minGap - elapsed);
    }
    _lastWrite = DateTime.now();
  }
}

class BleLampConnector {
  Future<ConnectedLamp> connect({
    required BluetoothDevice device,
    required String name,
  }) async {
    await device.connect(
      license: License.nonprofit,
      timeout: const Duration(seconds: 20),
      mtu: null,
    );
    try {
      await device.requestMtu(512);
    } catch (_) {
      try {
        await device.requestMtu(185);
      } catch (_) {
        // Some controllers keep the default MTU and still accept long writes.
      }
    }

    if (name.toUpperCase().contains('ELK')) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
    }

    final services = await device.discoverServices();
    final serviceIds = services.map((service) => service.uuid.str);
    final characteristicIds = <String>[];
    for (final service in services) {
      for (final characteristic in service.characteristics) {
        characteristicIds.add(characteristic.uuid.str);
      }
    }

    final family = ProtocolDetector.resolve(
      name: name,
      serviceUuids: serviceIds,
      characteristicUuids: characteristicIds,
    );
    if (family == ProtocolFamily.unknown) {
      await device.disconnect();
      throw StateError('This device does not look like a supported lamp');
    }

    final write = _findWriteCharacteristic(services, family);
    if (write == null) {
      await device.disconnect();
      throw StateError('Write characteristic was not found');
    }

    final lamp = ConnectedLamp(
      id: device.remoteId.str,
      name: name,
      link: LampLink.bluetooth,
      family: family,
    )
      ..bleDevice = device
      ..writeCharacteristic = write
      ..segmentCount = LednetProtocol.defaultSegments;

    if (family == ProtocolFamily.lednet) {
      lamp.notifyCharacteristic = _findCharacteristic(services, LednetProtocol.notifyUuid);
      await lamp.listenLednetNotify();
      await lamp.queryLedCount();
      await lamp.ensureLednetMtu();
    }

    return lamp;
  }

  BluetoothCharacteristic? _findWriteCharacteristic(
    List<BluetoothService> services,
    ProtocolFamily family,
  ) {
    final wanted = switch (family) {
      ProtocolFamily.elk || ProtocolFamily.mrStar => ElkProtocol.writeUuid,
      ProtocolFamily.triones => TrionesProtocol.writeUuid,
      ProtocolFamily.magicBlue => MagicBlueProtocol.writeUuid,
      ProtocolFamily.lednet => LednetProtocol.writeUuid,
      ProtocolFamily.magicHome || ProtocolFamily.unknown => '',
    };
    return _findCharacteristic(services, wanted);
  }

  BluetoothCharacteristic? _findCharacteristic(
    List<BluetoothService> services,
    String shortUuid,
  ) {
    for (final service in services) {
      for (final characteristic in service.characteristics) {
        if (ProtocolDetector.shortUuid(characteristic.uuid.str) == shortUuid) {
          return characteristic;
        }
      }
    }
    return null;
  }
}
