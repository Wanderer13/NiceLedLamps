import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../patterns/lamp_modes.dart';
import '../patterns/mode_settings.dart';
import '../patterns/own_mode.dart';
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

  /// The mode the lamp is playing, or should play once it is reachable again.
  SoftwarePattern? pattern;

  /// The mode made in the app that plays instead of [pattern].
  OwnMode? own;
  bool? _lampOn;
  bool _painted = false;

  /// The still picture the lamp already holds.
  String? _paintedPicture;
  int? _sentElkSpeed;
  bool? _sentReverse;
  int _lednetSeq = 1;
  StreamSubscription<List<int>>? _notifySub;
  Completer<List<int>>? _stateWait;
  List<int> _notifyBuffer = <int>[];
  List<int>? _lastState;

  bool powerOn = true;
  RgbColor color = const RgbColor(255, 160, 40);
  List<RgbColor> paceColors = List<RgbColor>.from(SoftwarePatternEngine.defaultPaceColors);

  /// Settings kept for each mode. The null key is the steady light.
  Map<SoftwarePattern?, ModeSettings> modes = {};

  /// The color being edited in the active mode.
  int colorSlot = 0;
  int brightness = 100;
  int white = 0;
  int speed = 60;
  bool colorNeeded = true;
  bool reachable = true;
  DateTime _lastWrite = DateTime.fromMillisecondsSinceEpoch(0);

  bool get ledCountIsFallback =>
      family == ProtocolFamily.lednet && ledCountOverride == null && !ledCountFromLamp;

  String get ledCountSource {
    if (ledCountOverride != null) return 'manual';
    if (ledCountFromLamp) return 'lamp';
    return 'fallback';
  }

  bool get supportsWhite => family != ProtocolFamily.unknown;

  bool get isMelk => family == ProtocolFamily.elk && ElkProtocol.isMelkName(name);

  /// ELK effects take brightness in a separate command.
  bool get lookSetsBrightness =>
      family != ProtocolFamily.elk || !_animated;

  bool get _animated => pattern != null || activeModeId != null || own != null;

  bool usesColor(SoftwarePattern pattern) => lampUsesColor(family, pattern, melk: isMelk);

  /// The colors of [pattern] on this lamp: its own, or the usual ones.
  List<RgbColor> colorsFor(SoftwarePattern pattern) {
    if (pattern == SoftwarePattern.pace) return SoftwarePatternEngine.pacePalette(paceColors);
    return modes[pattern]?.colors ?? defaultModeColors(pattern, color: color);
  }

  void setColorsFor(SoftwarePattern pattern, List<RgbColor> colors) {
    if (pattern == SoftwarePattern.pace) {
      paceColors = colors;
    } else {
      modes[pattern] = (modes[pattern] ?? const ModeSettings()).copyWith(colors: colors);
    }
  }

  PaletteEffect? _magicHomePalette(
    SoftwarePattern pattern,
    ModeSettings set,
    List<RgbColor> colors,
  ) {
    final effect = paletteEffectFor(
      pattern,
      colors,
      // The numbered modes ignore these settings, so a palette carries them.
      custom: set.colors != null || set.brightness != null || set.step != null,
    );
    if (effect == null) return null;
    return PaletteEffect(set.step ?? effect.step, effect.palette);
  }

  /// The colors sent for [pattern], or null when the lamp uses its own.
  List<RgbColor>? sentPalette(SoftwarePattern pattern) {
    return switch (family) {
      ProtocolFamily.lednet => segmentEffectFor(pattern, colorsFor(pattern)).palette,
      ProtocolFamily.magicHome => _magicHomePalette(
        pattern,
        modes[pattern] ?? const ModeSettings(),
        colorsFor(pattern),
      )?.palette,      _ => null,
    };
  }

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
    _paintedPicture = null;
    switch (family) {
      case ProtocolFamily.elk:
        await _writeBle(ElkProtocol.power(on));
      case ProtocolFamily.triones:
      case ProtocolFamily.magicBlue:
        await _writeBle(ZenggeBleProtocol.power(on));
      case ProtocolFamily.magicHome:
        await _writeWifi(MagicHomeProtocol.power(on));
      case ProtocolFamily.mrStar:
        await _writeBle(MrStarProtocol.power(on));
      case ProtocolFamily.lednet:
        await _writeBle(LednetProtocol.power(on, seq: _nextLednetSeq()));
        _lampOn = on;
      case ProtocolFamily.unknown:
        throw StateError('Lamp protocol is unknown');
    }
  }

  Future<void> _ensureLednetOn() async {
    if (_lampOn == true) return;
    await _writeBle(LednetProtocol.power(true, seq: _nextLednetSeq()));
    _lampOn = true;
  }

  /// Starts a mode. The lamp animates it, so this is sent once.
  Future<void> playPattern(SoftwarePattern next) async {
    pattern = next;
    own = null;
    await _playAnimation(next, modes[next] ?? const ModeSettings(), colorsFor(next));
  }

  /// Starts a mode made in the app.
  Future<void> playOwn(OwnMode mode) async {
    own = mode;
    pattern = null;
    if (mode.isPicture) {
      await _paintPicture(mode);
      return;
    }
    await _playAnimation(
      mode.base,
      mode.settings,
      mode.settings.colors ?? defaultModeColors(mode.base, color: color),
    );
  }

  /// Paints every LED while the picture stands still and then starts the motion.
  /// Starting it earlier would move the strip before the last color is there.
  Future<void> _paintPicture(OwnMode mode) async {
    if (family != ProtocolFamily.lednet) {
      throw StateError('This lamp cannot color single LEDs');
    }
    activeModeId = null;
    powerOn = true;
    final groups = LednetProtocol.groupPaintLeds([
      for (final color in mode.picture(ledCount)) wireColor(color),
    ]);
    Future<void> paint(LedMotion motion) async {
      for (final group in groups) {
        await _writeBle(
          LednetProtocol.paint(
            leds: group.leds,
            ledCount: ledCount,
            r: group.color.r,
            g: group.color.g,
            b: group.color.b,
            brightness: brightness,
            motion: motion.code,
            direction: mode.settings.reverse == true ? 2 : 1,
            speed: speed,
            seq: _nextLednetSeq(),
          ),
        );
      }
    }

    await _ensureLednetOn();
    final still = '$ledCount $brightness ${[
      for (final group in groups) '${group.color.hex}${group.leds}',
    ]}';
    _painted = true;
    if (_paintedPicture != still || mode.motion == LedMotion.still) {
      _paintedPicture = null;
      await paint(LedMotion.still);
      _paintedPicture = still;
    }
    if (mode.motion != LedMotion.still) await paint(mode.motion);
  }

  Future<void> _playAnimation(
    SoftwarePattern next,
    ModeSettings set,
    List<RgbColor> colors,
  ) async {
    activeModeId = null;
    powerOn = true;
    switch (family) {
      case ProtocolFamily.lednet:
        final effect = segmentEffectFor(next, colors);
        await _ensureLednetOn();
        await _writeBle(
          LednetProtocol.effect(
            performMode: effect.performMode,
            otherMode: set.style ?? effect.otherMode,
            direction: set.reverse == true ? 2 : 1,
            density: set.density ?? 100,
            palette: [for (final color in effect.palette) wireColor(color)],
            speed: speed,
            brightness: brightness,
            seq: _nextLednetSeq(),
          ),
        );
        _painted = false;
        _paintedPicture = null;
      case ProtocolFamily.elk:
        await _writeElkSpeed();
        if (isMelk) {
          final effect = melkEffectFor(next);
          await _writeBle(
            effect.scene
                ? ElkProtocol.melkScene(effect.id)
                : ElkProtocol.melkEffect(effect.id),
          );
        } else {
          await _writeBle(ElkProtocol.mode(elkModeFor(next, colors.first)));
        }
      case ProtocolFamily.triones:
      case ProtocolFamily.magicBlue:
        await _writeBle(
          ZenggeBleProtocol.mode(zenggeModeFor(next, colors.first), speed),
        );
      case ProtocolFamily.magicHome:
        final effect = _magicHomePalette(next, set, colors);
        await _writeWifi(
          effect == null
              ? MagicHomeProtocol.mode(zenggeModeFor(next, colors.first), speed)
              : MagicHomeProtocol.customPattern(
                  [
                    for (final color in effect.palette) wireColor(color).scaled(brightness),
                  ],
                  speed: speed,
                  transition: effect.step.code,
                ),
        );
      case ProtocolFamily.mrStar:
        await _writeMrStar(MrStarProtocol.speed(speed.clamp(1, 100)));
        await _writeMrStar(
          MrStarProtocol.mode(
            mrStarModeFor(next, paceMode: MrStarProtocol.paceModeFor(colors.length)),
          ),
        );
        await _writeMrStarDirection(set.reverse ?? false);
        await _writeMrStar(MrStarProtocol.brightness(brightness));
      case ProtocolFamily.unknown:
        throw StateError('Lamp protocol is unknown');
    }
  }

  /// The lamp keeps its direction, so forward is sent only once some mode has
  /// asked for reverse. Lamps that never use it get the same frames as before.
  Future<void> _writeMrStarDirection(bool reverse) async {
    final used =
        reverse || _sentReverse != null || modes.values.any((mode) => mode.reverse == true);
    if (!used || _sentReverse == reverse) return;
    await _writeMrStar(MrStarProtocol.direction(reverse));
    _sentReverse = reverse;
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
      pattern = null;
      own = null;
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
        await _ensureLednetOn();
        if (_painted) {
          // Older versions painted single LEDs, which a plain color does not
          // replace. Any effect takes the lamp out of that mode.
          await _writeBle(
            LednetProtocol.effect(
              performMode: 9,
              palette: [wired],
              brightness: brightness,
              seq: _nextLednetSeq(),
            ),
          );
          _painted = false;
          _paintedPicture = null;
        }
        await _writeBle(_lednetColor(next));
      case ProtocolFamily.unknown:
        throw StateError('Lamp protocol is unknown');
    }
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
    _lampOn = LednetProtocol.parsePower(payload) ?? _lampOn;
    _painted = LednetProtocol.isPaintMode(payload);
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

  Future<void> setBrightness(int percent) async {
    brightness = percent.clamp(0, 100);
    switch (family) {
      case ProtocolFamily.elk:
        await _writeElkBrightness();
      case ProtocolFamily.mrStar:
        await _writeMrStar(
          MrStarProtocol.brightness(_animated ? brightness : _mrStarLevel(color)),
        );
      case ProtocolFamily.triones:
      case ProtocolFamily.magicBlue:
        // The built-in effects of these lamps have no brightness setting.
        if (_animated) return;
        await _resendSteady();
      case ProtocolFamily.magicHome:
        if (!_animated) {
          await _resendSteady();
        } else if (activeModeId == null) {
          await _replay();
        }
      case ProtocolFamily.lednet:
        await (_animated ? _replay() : _resendSteady());
      case ProtocolFamily.unknown:
        throw StateError('Lamp protocol is unknown');
    }
  }

  /// Sends the playing mode again, with its present brightness and speed.
  Future<void> _replay() async {
    if (own != null) {
      await playOwn(own!);
    } else if (pattern != null) {
      await playPattern(pattern!);
    } else if (activeModeId != null) {
      await setMode(activeModeId!);
    }
  }

  Future<void> _resendSteady() => white > 0 ? setWhite(white) : setColor(color);

  Future<void> setWhite(int level) async {
    white = level.clamp(0, 255);
    powerOn = true;
    activeModeId = null;
    pattern = null;
    own = null;
    switch (family) {
      case ProtocolFamily.triones:
      case ProtocolFamily.magicBlue:
        await _writeBle(ZenggeBleProtocol.white(_scaledWhite()));
      case ProtocolFamily.magicHome:
        await _writeWifi(
          MagicHomeProtocol.white(_scaledWhite(), nineByte: wifiClient?.nineByte ?? false),
        );
      case ProtocolFamily.lednet:
        await setColor(RgbColor(white, white, white), remember: false);
      case ProtocolFamily.elk:
      case ProtocolFamily.mrStar:
        final scaled = _scaledWhite();
        await setColor(
          RgbColor(scaled, scaled, scaled),
          ensurePower: true,
          remember: false,
        );
      case ProtocolFamily.unknown:
        throw StateError('This lamp has no separate white channel');
    }
  }

  Future<void> setMode(int modeId) async {
    powerOn = true;
    activeModeId = modeId;
    pattern = null;
    own = null;
    switch (family) {
      case ProtocolFamily.elk:
        await _writeElkSpeed();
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
        await _ensureLednetOn();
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
      await _writeElkSpeed();
    } else if (family == ProtocolFamily.mrStar) {
      await _writeMrStar(MrStarProtocol.speed(speed.clamp(1, 100)));
    } else {
      await _replay();
    }
  }

  /// Lets go of this object's listeners after a fresh link has replaced it.
  Future<void> release() async {
    await _notifySub?.cancel();
    _notifySub = null;
    await wifiClient?.disconnect();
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

  Future<void> _writeElkSpeed() async {
    if (_sentElkSpeed == speed) return;
    final next = speed;
    await _writeBle(ElkProtocol.speed(next));
    _sentElkSpeed = next;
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
