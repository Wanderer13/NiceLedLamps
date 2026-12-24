import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:led_control/ble/lamp_connection.dart';
import 'package:led_control/ble/lamp_registry.dart';
import 'package:led_control/ble/lamp_store.dart';
import 'package:led_control/patterns/lamp_modes.dart';
import 'package:led_control/patterns/software_patterns.dart';
import 'package:led_control/protocol/lamp_models.dart';
import 'package:led_control/protocol/magic_home_protocol.dart';
import 'package:led_control/wifi/magic_home_client.dart';

void main() {
  group('one command per mode', () {
    test('IOTBT gets a single effect frame for every mode', () async {
      final rig = _Rig(_lednet());
      addTearDown(rig.close);
      await rig.registry.applyPower(true);
      for (final pattern in visiblePatterns) {
        rig.frames.clear();
        await rig.registry.startPattern(pattern);
        expect(rig.frames, hasLength(1), reason: pattern.label);
        expect(_effectId(rig.frames.single), isNotNull, reason: pattern.label);
      }
    });

    test('MELK gets a single effect or scene frame for every mode', () async {
      final rig = _Rig(_melk());
      addTearDown(rig.close);
      await rig.registry.startPattern(SoftwarePattern.pace); // Also sends speed.
      for (final pattern in visiblePatterns) {
        rig.frames.clear();
        await rig.registry.startPattern(pattern);
        expect(rig.frames, hasLength(1), reason: pattern.label);
        final effect = melkEffectFor(pattern);
        expect(rig.frames.single[2], effect.scene ? 0x31 : 0x03);
        expect(rig.frames.single[3], effect.id);
      }
    });

    test('nothing is sent while a mode plays', () async {
      final rig = _Rig(_melk());
      addTearDown(rig.close);
      await rig.registry.startPattern(SoftwarePattern.rainbow);
      rig.frames.clear();
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(rig.frames, isEmpty);
    });

    test('Pace carries the chosen colors in the lamp color order', () async {
      final lamp = _lednet()
        ..colorOrder = ColorOrder.grb
        ..paceColors = const [RgbColor(255, 0, 0), RgbColor(0, 0, 255)].toList();
      final rig = _Rig(lamp);
      addTearDown(rig.close);
      await rig.registry.startPattern(SoftwarePattern.pace);
      final frame = rig.frames.last;
      expect(_effectId(frame), 7);
      expect(frame[22], 2); // Number of colors.
      expect(frame.sublist(23, 27), [0xA1, 0x3C, 0x64, 0x64]); // Green on the wire.
    });
  });

  group('latest wanted state', () {
    test('brightness during Pace does not block the next mode', () async {
      final rig = _Rig(_lednet());
      addTearDown(rig.close);
      await rig.registry.startPattern(SoftwarePattern.pace);
      await rig.registry
          .applyBrightness(40)
          .timeout(const Duration(seconds: 2));
      expect(_effectId(rig.frames.last), 7);
      expect(rig.frames.last[11], 40);
      await rig.registry
          .startPattern(SoftwarePattern.rainbow)
          .timeout(const Duration(seconds: 2));
      expect(rig.registry.activePattern, SoftwarePattern.rainbow);
      expect(_effectId(rig.frames.last), 3);
    });

    test('rapid mode taps end on the last one', () async {
      final rig = _Rig(_lednet(), writeTime: const Duration(milliseconds: 80));
      addTearDown(rig.close);
      final taps = <Future<void>>[];
      for (final pattern in visiblePatterns) {
        taps.add(rig.registry.startPattern(pattern));
        expect(rig.registry.activePattern, pattern); // The chip never lags.
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await Future.wait(taps);
      expect(visiblePatterns.last, SoftwarePattern.holly);
      expect(_effectId(rig.frames.last), 7);
      expect(rig.frames.last[22], 6);
      expect(rig.frames.length, lessThan(visiblePatterns.length));
    });

    test('a failed write shows an error and the next tap still works', () async {
      final rig = _Rig(_melk());
      addTearDown(rig.close);
      rig.fail = true;
      await rig.registry.startPattern(SoftwarePattern.rainbow);
      expect(rig.registry.lastError, contains('MELK-OC21'));
      rig.fail = false;
      await rig.registry.startPattern(SoftwarePattern.strobe);
      expect(rig.registry.lastError, isNull);
      expect(rig.frames.last[3], 196);
    });

    test('a brightness drag sends a few updates and the final value', () async {
      final rig = _Rig(_melk());
      addTearDown(rig.close);
      final drag = <Future<void>>[];
      for (var level = 99; level >= 40; level--) {
        drag.add(rig.registry.previewBrightness(level));
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      drag.add(rig.registry.applyBrightness(40));
      await Future.wait(drag);
      expect(rig.frames.last[3], 40);
      expect(rig.frames.length, lessThan(20));
    });

    test('switching off during a mode keeps it for switching on', () async {
      final rig = _Rig(_lednet());
      addTearDown(rig.close);
      await rig.registry.startPattern(SoftwarePattern.snow);
      final off = rig.registry.applyPower(false);
      expect(rig.registry.powerOn, isFalse);
      await off;
      rig.frames.clear();
      await rig.registry.applyBrightness(30);
      expect(rig.registry.powerOn, isFalse);
      expect(rig.frames, isEmpty);
      await rig.registry.applyPower(true);
      expect(rig.registry.activePattern, SoftwarePattern.snow);
      expect(_effectId(rig.frames.last), 13);
      expect(rig.frames.last[11], 30);
    });
  });

  group('steady light', () {
    test('Steady after Pace sends one plain color', () async {
      final rig = _Rig(_lednet());
      addTearDown(rig.close);
      await rig.registry.startPattern(SoftwarePattern.pace);
      rig.frames.clear();
      await rig.registry.applySolidColor();
      expect(rig.frames, hasLength(1));
      expect(_isSteadyColor(rig.frames.single), isTrue);
      await rig.registry.applyColor(const RgbColor(0, 0, 255));
      expect(rig.registry.activePattern, isNull);
      expect(rig.registry.colorNeeded, isTrue);
      expect(rig.registry.color.hex, '#0000FF');
    });

    test('a color tap during Breath keeps Breath where the lamp can', () async {
      final rig = _Rig(_lednet());
      addTearDown(rig.close);
      await rig.registry.startPattern(SoftwarePattern.breath);
      await rig.registry.applyColor(const RgbColor(255, 0, 0));
      expect(rig.registry.activePattern, SoftwarePattern.breath);
      expect(_effectId(rig.frames.last), 9);

      final melk = _Rig(_melk());
      addTearDown(melk.close);
      await melk.registry.startPattern(SoftwarePattern.breath);
      await melk.registry.applyColor(const RgbColor(255, 0, 0));
      expect(melk.registry.activePattern, isNull);
    });

    test('White is one frame and returns to the color at zero', () async {
      final rig = _Rig(_lednet());
      addTearDown(rig.close);
      await rig.registry.applyColor(const RgbColor(255, 0, 0));
      rig.frames.clear();
      await rig.registry.applyWhite(180);
      expect(rig.registry.white, 180);
      expect(rig.frames, hasLength(1));
      expect(_isSteadyColor(rig.frames.single), isTrue);
      await rig.registry.applyWhite(0);
      expect(rig.registry.color.hex, '#FF0000');
      expect(rig.frames.last.sublist(15, 19), [0xA1, 0x00, 0x64, 0x64]);
    });

    test('ending a mode returns to Steady with color controls', () async {
      final rig = _Rig(_melk());
      addTearDown(rig.close);
      await rig.registry.startPattern(SoftwarePattern.rainbow);
      expect(rig.registry.colorNeeded, isFalse);
      await rig.registry.stopPattern();
      expect(rig.registry.activePattern, isNull);
      expect(rig.registry.colorNeeded, isTrue);
    });
  });

  test('Magic Home white frame uses the W channel', () {
    final white = MagicHomeProtocol.white(40, nineByte: false);
    expect(white.sublist(1, 5), [0, 0, 0, 40]);
    expect(MagicHomeProtocol.checksumOk(white), isTrue);
  });

  test('an addressable Wi-Fi lamp connects and takes a Pace palette', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final received = <int>[];
    server.listen((socket) {
      socket.listen((data) {
        received.addAll(data);
        if (data.first == 0x81) {
          socket.add(
            MagicHomeProtocol.frame(
              [0x81, 0xA3, 0x23, 0x61, 0x05, 0x10, 255, 0, 0, 0, 1, 0, 0],
            ),
          );
        } else if (data.first == 0x63) {
          socket.add(
            MagicHomeProtocol.frame([0x63, 0x00, 0x3C, 0, 0, 0, 0, 0, 0, 0, 0]),
          );
        }
      });
    });

    final client = MagicHomeClient();
    addTearDown(client.disconnect);
    await client.connect('127.0.0.1', port: server.port);
    expect(client.isConnected, isTrue);
    expect(client.model, 0xA3);
    expect(client.pixelCount, 60);

    final lamp = ConnectedLamp(
      id: '127.0.0.1',
      name: 'Wi-Fi',
      link: LampLink.wifi,
      family: ProtocolFamily.magicHome,
    )..wifiClient = client;
    received.clear();
    await lamp.playPattern(SoftwarePattern.pace);
    await _until(() => received.length >= 69);
    expect(received.first, 0x51);
    expect(received.sublist(1, 4), [0, 255, 0]);
  });

  test('a closed Wi-Fi lamp is reported once', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((socket) async {
      socket.listen((_) {}, onError: (_) {});
      await Future<void>.delayed(const Duration(milliseconds: 100));
      socket.destroy();
    });
    var closed = 0;
    final client = MagicHomeClient()..onClosed = () => closed++;
    await client.connect('127.0.0.1', port: server.port);
    await _until(() => closed > 0);
    expect(client.isConnected, isFalse);
    expect(closed, 1);
  });
}

class _Rig {
  _Rig(ConnectedLamp lamp, {Duration writeTime = Duration.zero}) {
    lamp.debugWrite = (frame) async {
      if (writeTime > Duration.zero) await Future<void>.delayed(writeTime);
      if (fail) throw StateError('write failed');
      frames.add(Uint8List.fromList(frame));
    };
    registry.attachConnectedForTest(lamp);
  }

  final LampRegistry registry = LampRegistry(store: MemoryLampStore());
  final List<Uint8List> frames = [];
  bool fail = false;

  void close() => registry.dispose();
}

ConnectedLamp _lednet() => ConnectedLamp(
  id: '08:65:F0:BF:5E:41',
  name: 'IOTBTE41',
  link: LampLink.bluetooth,
  family: ProtocolFamily.lednet,
);

ConnectedLamp _melk() => ConnectedLamp(
  id: 'melk',
  name: 'MELK-OC21   51',
  link: LampLink.bluetooth,
  family: ProtocolFamily.elk,
);

/// The effect number of an IOTBT `E1 01` frame, or null for other frames.
int? _effectId(Uint8List frame) {
  if (frame.length < 23 || frame[8] != 0xE1 || frame[9] != 0x01) return null;
  return frame[12];
}

bool _isSteadyColor(Uint8List frame) =>
    frame.length > 9 && frame[7] == 0x0B && frame[8] == 0xE1 && frame[9] == 0x03;

Future<void> _until(bool Function() ready) async {
  for (var i = 0; i < 80; i++) {
    if (ready()) return;
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  fail('timed out');
}
