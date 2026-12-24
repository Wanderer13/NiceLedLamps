import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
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
  int reportedSegments = 1;
  int ledCount = LednetProtocol.defaultLedCount;
  int queriedLedCount = LednetProtocol.defaultLedCount;
  int? ledCountOverride;
  bool ledCountReady = false;
  bool ledCountFromLamp = false;
  ColorOrder colorOrder = ColorOrder.rgb;
  int? activeModeId;
  int _lednetSeq = 1;
  StreamSubscription<List<int>>? _notifySub;
  Completer<List<int>>? _stateWait;
  List<int> _notifyBuffer = <int>[];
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

  bool get ledCountIsFallback =>
      family == ProtocolFamily.lednet && ledCountOverride == null && !ledCountFromLamp;

  String get ledCountSource {
    if (ledCountOverride != null) return 'manual';
    if (ledCountFromLamp) return 'lamp';
    return 'fallback';
  }

  bool get supportsWhite => family != ProtocolFamily.unknown;

  bool get hasWhiteChannel {
    return family == ProtocolFamily.triones ||
        family == ProtocolFamily.magicBlue ||
        family == ProtocolFamily.magicHome;
  }

  @visibleForTesting
  Future<void> Function(Uint8List frame)? debugWrite;

  bool get isAddressableMagicHome {
    return family == ProtocolFamily.magicHome &&
        MagicHomeProtocol.isAddressable(wifiClient?.model ?? 0);
  }

  RgbColor wireColor(RgbColor value) => colorOrder.apply(value);

  void applyLedCountOverride(int? count) {
    ledCountOverride = count?.clamp(1, LednetProtocol.paintMaxLeds);
    _syncLedCount();
  }

  void _syncLedCount() {
    if (ledCountOverride != null) {
      ledCount = ledCountOverride!;
      return;
    }
    if (ledCountFromLamp) {
      ledCount = queriedLedCount;
      return;
    }
    ledCount = LednetProtocol.defaultLedCount;
  }

  Future<void> setPower(bool on) async {
    powerOn = on;
    activeModeId = null;
    lampPaintActive = false;
    final wired = wireColor(color);
    switch (family) {
      case ProtocolFamily.elk:
        await _writeBle(ElkProtocol.power(on));
        if (on) {
          if (white > 0) {
            await setWhite(white);
          } else {
            await _writeBle(ElkProtocol.color(wired.r, wired.g, wired.b));
            await _writeElkBrightness();
          }
        }
      case ProtocolFamily.triones:
      case ProtocolFamily.magicBlue:
        await _writeBle(ZenggeBleProtocol.power(on));
        if (on) {
          if (white > 0) {
            await setWhite(white);
          } else {
            await _writeBle(_scaledBleColor());
          }
        }
      case ProtocolFamily.magicHome:
        await _writeWifi(MagicHomeProtocol.power(on));
        if (on) {
          if (white > 0) {
            await setWhite(white);
          } else {
            await _writeWifi(_wifiColor());
          }
        }
      case ProtocolFamily.mrStar:
        await _writeBle(MrStarProtocol.power(on));
        if (on) {
          if (white > 0) {
            await setWhite(white);
          } else {
            await _writeMrStar(MrStarProtocol.color(wired.r, wired.g, wired.b));
            await _writeMrStar(MrStarProtocol.brightness(_mrStarLevel(color)));
          }
        }
      case ProtocolFamily.lednet:
        await _writeBle(LednetProtocol.power(on, seq: _nextLednetSeq()));
        if (on) {
          if (white > 0) {
            await setWhite(white);
          } else {
            await _paintSolidStill(color);
          }
        }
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
    final wired = wireColor(next);
    switch (family) {
      case ProtocolFamily.elk:
        await _writeBle(ElkProtocol.color(wired.r, wired.g, wired.b));
        await _writeElkBrightness();
      case ProtocolFamily.triones:
      case ProtocolFamily.magicBlue:
        await _writeBle(_scaledBleColor(next));
      case ProtocolFamily.magicHome:
        await _writeWifi(_wifiColor(next));
      case ProtocolFamily.mrStar:
        if (ensurePower) await _writeBle(MrStarProtocol.power(true));
        await _writeMrStar(MrStarProtocol.color(wired.r, wired.g, wired.b));
        await _writeMrStar(MrStarProtocol.brightness(_mrStarLevel(next)));
      case ProtocolFamily.lednet:
        if (ensurePower) {
          await _writeBle(LednetProtocol.power(true, seq: _nextLednetSeq()));
        }
        if (lampPaintActive || remember) {
          await _paintSolidStill(next);
        } else {
          await _writeBle(_lednetColor(next));
        }
        lampPaintActive = false;
      case ProtocolFamily.unknown:
        throw StateError('Lamp protocol is unknown');
    }
  }

  Future<void> _paintSolidStill(RgbColor next) async {
    await paintLedPicture(
      List<RgbColor>.filled(ledCount, next),
      motion: LednetProtocol.paintStill,
      speed: speed,
    );
    await _writeBle(_lednetColor(next));
    lampPaintActive = false;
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
        [for (final color in colors) wireColor(color)],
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
    _notifyBuffer.addAll(value);
    if (_notifyBuffer.length > 256) {
      _notifyBuffer = _notifyBuffer.sublist(_notifyBuffer.length - 256);
    }
    final payload = LednetProtocol.extractStatePayload(_notifyBuffer) ??
        LednetProtocol.extractStatePayload(value);
    if (payload == null) return;
    if (LednetProtocol.parseLedCount(payload) == null && payload.length < 24) {
      return;
    }
    _lastState = payload;
    _notifyBuffer = <int>[];
    final pending = _stateWait;
    if (pending != null && !pending.isCompleted) {
      pending.complete(payload);
    }
  }

  Future<int> queryLedCount({int attempts = 2}) async {
    if (family != ProtocolFamily.lednet) return ledCount;
    await listenLednetNotify();
    for (var attempt = 0; attempt < attempts; attempt++) {
      final waiter = Completer<List<int>>();
      _stateWait = waiter;
      try {
        await _writeBle(LednetProtocol.stateQuery(seq: _nextLednetSeq()));
        final payload = await waiter.future.timeout(const Duration(seconds: 3));
        _applyState(payload);
        if (ledCountFromLamp) break;
      } catch (_) {
        final cached = _lastState;
        if (cached != null) _applyState(cached);
        if (ledCountFromLamp) break;
      } finally {
        if (identical(_stateWait, waiter)) _stateWait = null;
      }
    }
    _syncLedCount();
    return ledCount;
  }

  void _applyState(List<int> payload) {
    final parsed = LednetProtocol.parseLedCount(payload);
    final segments = LednetProtocol.parseSegmentCount(payload);
    if (segments != null) {
      reportedSegments = segments;
      segmentCount = segments.clamp(1, LednetProtocol.defaultSegments);
    }
    if (parsed != null) {
      queriedLedCount = parsed;
      ledCountFromLamp = true;
      ledCountReady = true;
    }
    _syncLedCount();
  }

  Future<bool?> queryPaintMode() async {
    if (family != ProtocolFamily.lednet) return null;
    await listenLednetNotify();
    final waiter = Completer<List<int>>();
    _stateWait = waiter;
    try {
      await _writeBle(LednetProtocol.stateQuery(seq: _nextLednetSeq()));
      final payload = await waiter.future.timeout(const Duration(seconds: 2));
      _applyState(payload);
      return LednetProtocol.isPaintMode(payload);
    } catch (_) {
      final cached = _lastState;
      if (cached == null) return null;
      return LednetProtocol.isPaintMode(cached);
    } finally {
      if (identical(_stateWait, waiter)) _stateWait = null;
    }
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
    if (!ledCountReady && ledCountOverride == null) {
      await queryLedCount();
    }
    _syncLedCount();
    final picture = colors.isEmpty
        ? List<RgbColor>.filled(ledCount, color)
        : [
            for (var i = 0; i < ledCount; i++) colors[i % colors.length],
          ];
    final groups = LednetProtocol.groupPaintLeds([
      for (final color in picture) wireColor(color),
    ]);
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
          motion: LednetProtocol.paintStill,
          speed: motionSpeed,
          seq: _nextLednetSeq(),
        ),
      );
    }
    if (motion != LednetProtocol.paintStill && groups.isNotEmpty) {
      await _writePaintGroups(groups, motion: motion, speed: motionSpeed);
    }
    lampPaintActive = motion != LednetProtocol.paintStill;
  }

  Future<void> updatePaintMotion({
    required int motion,
    required int speed,
    required List<RgbColor> colors,
  }) async {
    if (family != ProtocolFamily.lednet) return;
    _syncLedCount();
    final picture = colors.isEmpty
        ? List<RgbColor>.filled(ledCount, color)
        : [
            for (var i = 0; i < ledCount; i++) colors[i % colors.length],
          ];
    final groups = LednetProtocol.groupPaintLeds([
      for (final color in picture) wireColor(color),
    ]);
    this.speed = speed.clamp(0, 100);
    await _writePaintGroups(
      groups,
      motion: motion,
      speed: lampMotionSpeed(this.speed),
    );
    lampPaintActive = motion != LednetProtocol.paintStill;
  }

  Future<void> _writePaintGroups(
    List<({RgbColor color, List<int> leds})> groups, {
    required int motion,
    required int speed,
  }) async {
    Object? lastError;
    for (final group in groups) {
      try {
        await _writeBle(
          LednetProtocol.paint(
            leds: group.leds,
            ledCount: ledCount,
            r: group.color.r,
            g: group.color.g,
            b: group.color.b,
            brightness: brightness,
            motion: motion,
            speed: speed,
            seq: _nextLednetSeq(),
          ),
        );
      } catch (error) {
        lastError = error;
      }
    }
    if (lastError == null) return;
    final stuck = await queryPaintMode();
    if (stuck == false && reportedSegments > 1) {
      await setSegmentColors(
        _segmentFallback([
          for (final group in groups) group.color,
        ]),
      );
      lampPaintActive = false;
      return;
    }
    throw lastError;
  }

  List<RgbColor> _segmentFallback(List<RgbColor> picture) {
    final count = segmentCount.clamp(1, LednetProtocol.defaultSegments);
    if (picture.isEmpty) {
      return List<RgbColor>.filled(count, color);
    }
    return [
      for (var i = 0; i < count; i++)
        picture[((i * picture.length) / count).floor().clamp(0, picture.length - 1)],
    ];
  }

  Future<void> stopLedPaint() async {
    if (family != ProtocolFamily.lednet) {
      lampPaintActive = false;
      return;
    }
    if (white > 0) {
      final scaled = _scaledWhite();
      await _paintSolidStill(RgbColor(scaled, scaled, scaled));
    } else {
      await _paintSolidStill(color);
    }
    lampPaintActive = false;
  }

  Future<void> setCustomPattern(
    List<RgbColor> colors, {
    int transition = 0x3B,
  }) async {
    if (family != ProtocolFamily.magicHome) return;
    powerOn = true;
    activeModeId = null;
    final wired = [
      for (final color in colors) wireColor(color).scaled(brightness),
    ];
    await _writeWifi(
      MagicHomeProtocol.customPattern(
        wired,
        speed: speed,
        transition: transition,
      ),
    );
    lampPaintActive = true;
  }

  Future<void> startMrStarChase(int colorCount) async {
    if (family != ProtocolFamily.mrStar) return;
    powerOn = true;
    activeModeId = null;
    await _writeBle(MrStarProtocol.power(true));
    await _writeMrStar(MrStarProtocol.speed(speed.clamp(1, 100)));
    await _writeMrStar(MrStarProtocol.brightness(brightness));
    await _writeMrStar(MrStarProtocol.mode(MrStarProtocol.paceModeFor(colorCount)));
    lampPaintActive = true;
  }

  Future<void> setBrightness(int percent) async {
    brightness = percent.clamp(0, 100);
    switch (family) {
      case ProtocolFamily.elk:
        await _writeElkBrightness();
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
        await _writeMrStar(
          MrStarProtocol.brightness(
            lampPaintActive ? brightness : _mrStarLevel(color),
          ),
        );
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
          await _paintSolidStill(color);
        }
      case ProtocolFamily.unknown:
        throw StateError('Lamp protocol is unknown');
    }
  }

  Future<void> setWhite(int level) async {
    white = level.clamp(0, 255);
    powerOn = true;
    activeModeId = null;
    lampPaintActive = false;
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
        await _paintSolidStill(RgbColor(scaled, scaled, scaled));
      case ProtocolFamily.elk:
      case ProtocolFamily.mrStar:
        final scaled = _scaledWhite();
        await setColor(
          RgbColor(scaled, scaled, scaled),
          ensurePower: true,
          remember: false,
        );
        white = level.clamp(0, 255);
        activeModeId = null;
      case ProtocolFamily.unknown:
        throw StateError('This lamp has no separate white channel');
    }
  }

  Future<void> setMode(int modeId) async {
    powerOn = true;
    activeModeId = modeId;
    lampPaintActive = false;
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
        await _writeMrStar(MrStarProtocol.speed(speed));
        await _writeMrStar(MrStarProtocol.mode(modeId));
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
      await _writeMrStar(MrStarProtocol.speed(speed.clamp(1, 100)));
    } else if (family == ProtocolFamily.triones ||
        family == ProtocolFamily.magicBlue) {
      if (activeModeId != null) {
        await _writeBle(ZenggeBleProtocol.mode(activeModeId!, speed));
      }
    } else if (family == ProtocolFamily.magicHome) {
      if (activeModeId != null) {
        await _writeWifi(MagicHomeProtocol.mode(activeModeId!, speed));
      }
    } else if (family == ProtocolFamily.lednet && activeModeId != null) {
      await _writeBle(
        LednetProtocol.scene(
          activeModeId!,
          speed: lampMotionSpeed(speed),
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

  Future<void> _writeElkBrightness() async {
    await _writeBle(ElkProtocol.melkBrightness(brightness));
    await _writeBle(ElkProtocol.elkBrightness(brightness));
  }

  int _mrStarLevel(RgbColor next) {
    final value = MrStarProtocol.rgbValue(next.r, next.g, next.b);
    return ((brightness * value) / 100).round().clamp(0, 100);
  }

  Uint8List _scaledBleColor([RgbColor? value]) {
    final ordered = wireColor(value ?? color);
    final scaled = ordered.scaled(brightness);
    return ZenggeBleProtocol.color(scaled.r, scaled.g, scaled.b);
  }

  Uint8List _lednetColor([RgbColor? value]) {
    final next = wireColor(value ?? color);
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
    final scaled = wireColor(value ?? color).scaled(brightness);
    return MagicHomeProtocol.color(
      r: scaled.r,
      g: scaled.g,
      b: scaled.b,
      nineByte: wifiClient?.nineByte ?? false,
    );
  }

  int _scaledWhite() => ((white * brightness) / 100).round().clamp(0, 255);

  static int lampMotionSpeed(int speed) {
    return speed.clamp(1, 100);
  }

  Future<void> _writeWifi(Uint8List frame) async {
    if (debugWrite != null) {
      await _pace();
      await debugWrite!(frame);
      return;
    }
    final client = wifiClient;
    if (client == null) throw StateError('Wi-Fi lamp is not connected');
    await _pace();
    await client.send(frame).timeout(const Duration(seconds: 2));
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

  Future<void> _writeMrStar(Uint8List frame) async {
    await _writeBle(frame);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    await _writeBle(frame);
  }

  Future<void> _writeBle(Uint8List frame) async {
    final payload = family == ProtocolFamily.elk
        ? ElkProtocol.prepareWrite(frame, name)
        : frame;
    if (debugWrite != null) {
      await _pace();
      await debugWrite!(payload);
      return;
    }
    final characteristic = writeCharacteristic;
    if (characteristic == null) throw StateError('Lamp is not connected');
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        await _pace();
        await _writeBleOnce(characteristic, payload, retry: attempt > 0)
            .timeout(const Duration(seconds: 2));
        return;
      } catch (error) {
        lastError = error;
      }
    }
    throw lastError ?? StateError('Lamp write failed');
  }

  Future<void> _writeBleOnce(
    BluetoothCharacteristic characteristic,
    Uint8List payload, {
    required bool retry,
  }) async {
    final mtu = bleDevice?.mtuNow ?? 23;
    final longWrite = family == ProtocolFamily.lednet &&
        (retry || LednetProtocol.needsLongWrite(mtu, payload.length));
    try {
      await characteristic.write(
        payload,
        withoutResponse: false,
        allowLongWrite: longWrite || family == ProtocolFamily.lednet,
      );
    } catch (_) {
      if (family == ProtocolFamily.lednet) {
        await ensureLednetMtu();
        await characteristic.write(
          payload,
          withoutResponse: false,
          allowLongWrite: true,
        );
        return;
      }
      await characteristic.write(
        payload,
        withoutResponse: true,
      );
    }
  }

  Future<void> _pace() async {
    final elapsed = DateTime.now().difference(_lastWrite);
    final minGap = link == LampLink.wifi
        ? const Duration(milliseconds: 20)
        : const Duration(milliseconds: 50);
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
      await lamp.ensureLednetMtu();
      await lamp.queryLedCount();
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
