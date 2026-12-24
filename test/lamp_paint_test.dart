import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:led_control/ble/lamp_connection.dart';
import 'package:led_control/ble/lamp_registry.dart';
import 'package:led_control/ble/lamp_store.dart';
import 'package:led_control/patterns/software_patterns.dart';
import 'package:led_control/protocol/lamp_models.dart';
import 'package:led_control/protocol/lednet_protocol.dart';
import 'package:led_control/protocol/magic_home_protocol.dart';

void main() {
  test('LEDnet still paint covers every LED in the count', () {
    final leds = [for (var i = 1; i <= 8; i++) i];
    final frame = LednetProtocol.paint(
      leds: leds,
      ledCount: 8,
      r: 0,
      g: 0,
      b: 255,
      brightness: 100,
      motion: LednetProtocol.paintStill,
    );
    expect(frame[10], LednetProtocol.paintStill);
    expect(frame[19], 0xFF);
  });

  test('Magic Home white frame uses the W channel', () {
    final white = MagicHomeProtocol.white(40, nineByte: false);
    expect(white.sublist(1, 5), [0, 0, 0, 40]);
    expect(MagicHomeProtocol.checksumOk(white), isTrue);
    final rgbw = MagicHomeProtocol.color(
      r: 10,
      g: 20,
      b: 30,
      white: 0,
      nineByte: false,
    );
    expect(rgbw[4], 0);
  });

  test('Snow keeps a visible base color', () {
    expect(SoftwarePatternEngine.snowDim.r, greaterThan(80));
    expect(SoftwarePatternEngine.snowDim.g, greaterThan(80));
    expect(SoftwarePatternEngine.snowDim.b, greaterThan(80));
    final snow = SoftwarePatternEngine.snowLedPicture(8);
    expect(snow.any((color) => color.hex == SoftwarePatternEngine.snowDim.hex), isTrue);
  });

  test('Speed still changes above half of the slider', () {
    final registry = LampRegistry(store: MemoryLampStore());
    addTearDown(registry.dispose);
    expect(
      registry.patternIntervalMsForTest(50, SoftwarePattern.pace),
      greaterThan(registry.patternIntervalMsForTest(100, SoftwarePattern.pace)),
    );
    expect(
      registry.patternIntervalMsForTest(80, SoftwarePattern.holly),
      greaterThan(registry.patternIntervalMsForTest(100, SoftwarePattern.holly)),
    );
    expect(
      registry.patternIntervalMsForTest(80, SoftwarePattern.rainbow),
      greaterThan(registry.patternIntervalMsForTest(100, SoftwarePattern.rainbow)),
    );
  });

  test('LEDnet Steady paints the whole strip then sends the new color', () async {
    final lamp = _lednetLamp();
    final frames = <Uint8List>[];
    lamp.debugWrite = (frame) async => frames.add(Uint8List.fromList(frame));
    await lamp.setColor(const RgbColor(0, 0, 255));
    expect(frames, isNotEmpty);
    expect(frames.any(_isStillPaint), isTrue);
    expect(frames.any(_isSegmentColor), isTrue);
    expect(_stillPaintMask(frames.firstWhere(_isStillPaint)), everyElement(0xFF));
    expect(lamp.lampPaintActive, isFalse);
  });

  test('LEDnet White uses full-strip still paint with no leftover motion', () async {
    final lamp = _lednetLamp();
    final frames = <Uint8List>[];
    lamp.debugWrite = (frame) async => frames.add(Uint8List.fromList(frame));
    await lamp.setWhite(180);
    expect(frames.any(_isStillPaint), isTrue);
    expect(frames.any(_isSegmentColor), isTrue);
    expect(lamp.lampPaintActive, isFalse);
    expect(lamp.white, 180);
  });

  test('IOTBT motion start keeps every Holly color group', () async {
    final lamp = _lednetLamp();
    final frames = <Uint8List>[];
    lamp.debugWrite = (frame) async => frames.add(Uint8List.fromList(frame));
    final picture = SoftwarePatternEngine.hollyLedPicture(8);
    await lamp.paintLedPicture(
      picture,
      motion: LednetProtocol.paintFlowingWater,
    );
    final paintFrames = frames.where(_isPaint).toList();
    final still = paintFrames.where((frame) => frame[10] == LednetProtocol.paintStill);
    final moving = paintFrames.where(
      (frame) => frame[10] == LednetProtocol.paintFlowingWater,
    );
    expect(still, hasLength(2));
    expect(moving, hasLength(2));
    expect(lamp.lampPaintActive, isTrue);
  });

  test('Steady after Pace sends the new color after paint stop', () async {
    final lamp = _lednetLamp();
    final frames = <Uint8List>[];
    lamp.debugWrite = (frame) async => frames.add(Uint8List.fromList(frame));
    final registry = LampRegistry(store: MemoryLampStore());
    addTearDown(registry.dispose);
    registry.attachConnectedForTest(lamp);

    await registry.startPattern(SoftwarePattern.pace);
    await _waitFor(() => frames.any((frame) => _isPaint(frame)));
    frames.clear();

    await registry.applySolidColor();
    await registry.applyColor(const RgbColor(0, 0, 255));
    expect(registry.activePattern, isNull);
    expect(registry.colorNeeded, isTrue);
    expect(frames.any(_isStillPaint), isTrue);
    expect(frames.any(_isSegmentColor), isTrue);
    expect(lamp.color.hex, '#0000FF');
    expect(lamp.lampPaintActive, isFalse);
  });

  test('a mode change is not left on the previous paint', () async {
    final lamp = _lednetLamp();
    final frames = <Uint8List>[];
    lamp.debugWrite = (frame) async => frames.add(Uint8List.fromList(frame));
    final registry = LampRegistry(store: MemoryLampStore());
    addTearDown(registry.dispose);
    registry.attachConnectedForTest(lamp);

    await registry.startPattern(SoftwarePattern.tree);
    await _waitFor(
      () => frames.any(
        (frame) => _isPaint(frame) && frame[10] == LednetProtocol.paintTwinkleFlicker,
      ),
    );
    frames.clear();
    await registry.startPattern(SoftwarePattern.holly);
    await _waitFor(
      () => frames.any(
        (frame) => _isPaint(frame) && frame[10] == LednetProtocol.paintFlowingWater,
      ),
    );
    expect(registry.activePattern, SoftwarePattern.holly);
    expect(lamp.lampPaintActive, isTrue);
  });

  test('stopping a phone rhythm returns to Steady with color controls', () async {
    final lamp = ConnectedLamp(
      id: 'elk',
      name: 'MELK-OC21',
      link: LampLink.bluetooth,
      family: ProtocolFamily.elk,
    );
    lamp.debugWrite = (frame) async {};
    final registry = LampRegistry(store: MemoryLampStore());
    addTearDown(registry.dispose);
    registry.attachConnectedForTest(lamp);

    await registry.startPattern(SoftwarePattern.rainbow);
    expect(registry.colorNeeded, isFalse);
    await registry.stopPattern();
    expect(registry.activePattern, isNull);
    expect(registry.colorNeeded, isTrue);
  });
}

ConnectedLamp _lednetLamp() {
  final lamp = ConnectedLamp(
    id: '08:65:F0:BF:5E:41',
    name: 'IOTBTE41',
    link: LampLink.bluetooth,
    family: ProtocolFamily.lednet,
  );
  lamp.applyLedCountOverride(8);
  return lamp;
}

bool _isPaint(Uint8List frame) =>
    frame.length > 10 && frame[7] == 0x0A && frame[8] == 0xE1 && frame[9] == 0x0D;

bool _isStillPaint(Uint8List frame) =>
    _isPaint(frame) && frame[10] == LednetProtocol.paintStill;

bool _isSegmentColor(Uint8List frame) =>
    frame.length > 9 && frame[7] == 0x0B && frame[8] == 0xE1 && frame[9] == 0x03;

List<int> _stillPaintMask(Uint8List frame) {
  final count = 8;
  final maskBytes = (count + 7) ~/ 8;
  return frame.sublist(19, 19 + maskBytes);
}

Future<void> _waitFor(bool Function() ready) async {
  for (var i = 0; i < 40; i++) {
    if (ready()) return;
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  fail('timed out waiting for lamp writes');
}
