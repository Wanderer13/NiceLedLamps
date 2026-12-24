import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:led_control/ble/lamp_connection.dart';
import 'package:led_control/ble/lamp_registry.dart';
import 'package:led_control/ble/lamp_store.dart';
import 'package:led_control/patterns/lamp_modes.dart';
import 'package:led_control/patterns/mode_settings.dart';
import 'package:led_control/patterns/software_patterns.dart';
import 'package:led_control/protocol/lamp_models.dart';
import 'package:led_control/protocol/magic_home_protocol.dart';
import 'package:led_control/ui/control_page.dart';
import 'package:material_ui/material_ui.dart';

const _red = RgbColor(255, 0, 0);
const _blue = RgbColor(0, 0, 255);

void main() {
  test('each mode brings back its own brightness and speed', () async {
    final rig = _Rig(ProtocolFamily.lednet);
    addTearDown(rig.close);
    final registry = rig.registry;
    await registry.startPattern(SoftwarePattern.rainbow);
    await registry.applyBrightness(30);
    await registry.applySpeed(20);
    await registry.startPattern(SoftwarePattern.fade);
    expect(registry.brightness, 30, reason: 'an unadjusted mode keeps the level');
    await registry.applyBrightness(80);
    await registry.applySpeed(90);
    await registry.startPattern(SoftwarePattern.rainbow);
    expect(registry.brightness, 30);
    expect(registry.speed, 20);
    expect(rig.frames.last[11], 30);
    expect(rig.frames.last[16], 20);
    await registry.applySolidColor();
    await registry.applyBrightness(60);
    await registry.startPattern(SoftwarePattern.fade);
    expect(registry.brightness, 80);
    await registry.stopPattern();
    expect(registry.brightness, 60);
  });

  test('an ELK lamp gets the brightness of the mode it switches to', () async {
    final rig = _Rig(ProtocolFamily.elk, name: 'MELK-OC21');
    addTearDown(rig.close);
    await rig.registry.startPattern(SoftwarePattern.rainbow);
    await rig.registry.applyBrightness(30);
    await rig.registry.startPattern(SoftwarePattern.fade);
    await rig.registry.applyBrightness(80);
    rig.frames.clear();
    await rig.registry.startPattern(SoftwarePattern.rainbow);
    expect(rig.frames.map((frame) => frame[2]), [0x03, 0x01, 0x01]);
    expect(rig.frames.last[3], 30);
  });

  test('colors belong to one mode and leave the others alone', () async {
    final rig = _Rig(ProtocolFamily.lednet);
    addTearDown(rig.close);
    final registry = rig.registry;
    await registry.applyColor(_red);
    await registry.startPattern(SoftwarePattern.fade);
    expect(registry.modeColors, hasLength(7));
    while (registry.modeColors.length > registry.minColors) {
      await registry.removeModeColor();
    }
    registry.selectColorSlot(1);
    await registry.applyColor(_blue);
    expect(rig.frames.last[22], 2);
    expect(rig.frames.last.sublist(27, 31), [0xA1, 0x78, 0x64, 0x64]);

    await registry.startPattern(SoftwarePattern.breath);
    expect(registry.modeColors.single.hex, _red.hex, reason: 'follows Steady');
    await registry.applyColor(_blue);
    await registry.addModeColor();
    expect(rig.frames.last[22], 2);
    await registry.startPattern(SoftwarePattern.rainbow);
    expect(rig.frames.last[22], 7);
    await registry.applySolidColor();
    expect(registry.color.hex, _red.hex);
    await registry.startPattern(SoftwarePattern.fade);
    expect(rig.frames.last[22], 2);
  });

  test('direction, style, and density reach an IOTBT lamp', () async {
    final rig = _Rig(ProtocolFamily.lednet);
    addTearDown(rig.close);
    final registry = rig.registry;
    await registry.startPattern(SoftwarePattern.wave);
    await registry.applyModeReverse(true);
    expect(rig.frames.last[14], 2);
    await registry.startPattern(SoftwarePattern.sparkle);
    expect(rig.frames.last.sublist(13, 16), [1, 1, 100]);
    await registry.applyModeStyle(0);
    await registry.applyModeDensity(40);
    expect(rig.frames.last.sublist(13, 16), [0, 1, 40]);
    await registry.resetMode();
    expect(registry.modeChanged, isFalse);
    expect(rig.frames.last.sublist(13, 16), [1, 1, 100]);
    await registry.startPattern(SoftwarePattern.wave);
    expect(rig.frames.last[14], 2);
  });

  test('Holly keeps its blocks within the palette limit', () {
    for (var count = 2; count <= maxPaletteColors; count++) {
      final colors = List.filled(count, _red);
      final palette = segmentEffectFor(SoftwarePattern.holly, colors).palette;
      expect(palette.length, inInclusiveRange(count, maxPaletteColors));
    }
  });

  test('Magic Home uses a palette once a numbered mode is adjusted', () async {
    final rig = _Rig(ProtocolFamily.magicHome);
    addTearDown(rig.close);
    final registry = rig.registry;
    await registry.startPattern(SoftwarePattern.rainbow);
    expect(rig.frames.last.first, 0x61);
    await registry.applyBrightness(50);
    expect(rig.frames.last.first, 0x51);
    expect(rig.frames.last.sublist(1, 4), [128, 0, 0]);
    expect(rig.frames.last[66], PaletteStep.gradual.code);
    await registry.applyModeStep(PaletteStep.strobe);
    expect(rig.frames.last[66], PaletteStep.strobe.code);
    expect(MagicHomeProtocol.checksumOk(rig.frames.last), isTrue);
    await registry.resetMode();
    expect(rig.frames.last.first, 0x61);

    await registry.startPattern(SoftwarePattern.strobe);
    while (registry.modeColors.length < registry.maxColors) {
      await registry.addModeColor();
    }
    expect(registry.modeColors, hasLength(8));
    expect(rig.frames.last, hasLength(70));
  });

  test('MR Star direction is sent only after reverse was asked for', () async {
    final rig = _Rig(ProtocolFamily.mrStar);
    addTearDown(rig.close);
    int directions() => rig.frames.where((frame) => frame[1] == 0x07).length;
    await rig.registry.startPattern(SoftwarePattern.wave);
    expect(directions(), 0);
    await rig.registry.applyModeReverse(true);
    expect(directions(), 2); // Each MR Star frame is repeated once.
    rig.frames.clear();
    await rig.registry.startPattern(SoftwarePattern.rush);
    expect(rig.frames.where((frame) => frame[1] == 0x07).map((frame) => frame[3]), [0, 0]);
  });

  test('only settings the lamp can carry are offered', () {
    for (final pattern in visiblePatterns) {
      expect(maxModeColors(ProtocolFamily.elk, pattern, melk: true), 0);
      expect(modeOptionsFor(ProtocolFamily.elk, pattern), isEmpty);
      expect(modeOptionsFor(ProtocolFamily.triones, pattern), isEmpty);
      expect(maxModeColors(ProtocolFamily.lednet, pattern), maxPaletteColors);
      final colors = defaultModeColors(pattern, color: _red);
      expect(colors.length, inInclusiveRange(minModeColors(pattern), maxPaletteColors));
    }
    expect(lampDimsModes(ProtocolFamily.triones), isFalse);
  });

  test('mode settings are saved and come back after a restart', () async {
    final store = _JsonStore();
    final rig = _Rig(ProtocolFamily.lednet, store: store);
    addTearDown(rig.close);
    await rig.registry.startPattern(SoftwarePattern.snow);
    await rig.registry.applyBrightness(25);
    await rig.registry.applyColor(_blue);
    await rig.registry.applyModeStyle(0);
    await rig.registry.applySolidColor();
    await rig.registry.applyBrightness(70);

    final next = LampRegistry(store: store);
    addTearDown(next.dispose);
    await next.holdRememberedForTest();
    expect(next.brightness, 70);
    await next.startPattern(SoftwarePattern.snow);
    expect(next.brightness, 25);
    expect(next.modeColors.first.hex, _blue.hex);
    expect(next.modeSettings.style, 0);
    await next.stopPattern();
    expect(next.brightness, 70);
  });

  test('unreadable mode settings do not lose the garland', () {
    final modes = modeSettingsFromJson({
      'rainbow': {'brightness': 900, 'speed': 'fast', 'colors': [[1, 2], 'x'], 'step': 7},
      'steady': {'brightness': 40},
      'unknown mode': {'brightness': 10},
      'fade': 3,
    });
    expect(modes.keys, [SoftwarePattern.rainbow, null]);
    expect(modes[SoftwarePattern.rainbow]!.brightness, 100);
    expect(modes[SoftwarePattern.rainbow]!.speed, isNull);
    expect(modes[SoftwarePattern.rainbow]!.colors, isNull);
    expect(modes[null]!.brightness, 40);
    expect(modeSettingsFromJson('broken'), isEmpty);
  });

  testWidgets('the mode page shows the settings of the active mode', (tester) async {
    tester.view.physicalSize = const Size(360, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rig = _Rig(ProtocolFamily.lednet);
    addTearDown(rig.close);
    await tester.pumpWidget(MaterialApp(home: ControlPage(registry: rig.registry)));
    expect(find.text('Reset'), findsNothing);

    await tester.tap(find.text('Sparkle'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.text('Sparkle settings'), findsOneWidget);
    expect(find.text('Sparkle colors'), findsOneWidget);
    expect(find.text('Density 100%'), findsOneWidget);
    expect(find.text('Direction'), findsNothing);
    await tester.tap(find.text('Style 1'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(rig.registry.modeSettings.style, 0);
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(rig.registry.modeChanged, isFalse);

    await tester.tap(find.text('Wave'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    await tester.tap(find.text('Reverse'));
    await tester.tap(find.text('Add color'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(rig.registry.modeSettings.reverse, isTrue);
    expect(find.text('Color 8'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a lamp with fixed colors says so', (tester) async {
    tester.view.physicalSize = const Size(360, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rig = _Rig(ProtocolFamily.elk, name: 'MELK-OC21');
    addTearDown(rig.close);
    await tester.pumpWidget(MaterialApp(home: ControlPage(registry: rig.registry)));
    await tester.tap(find.text('Rainbow'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.text('This lamp plays Rainbow in its own colors.'), findsOneWidget);
    expect(find.text('Add color'), findsNothing);
    expect(find.text('Direction'), findsNothing);
  });
}

class _Rig {
  _Rig(ProtocolFamily family, {String name = 'Lamp', LampStore? store})
    : registry = LampRegistry(store: store ?? MemoryLampStore()) {
    registry.attachConnectedForTest(
      ConnectedLamp(
        id: 'lamp',
        name: name,
        link: family == ProtocolFamily.magicHome ? LampLink.wifi : LampLink.bluetooth,
        family: family,
      )..debugWrite = (frame) async => frames.add(Uint8List.fromList(frame)),
    );
  }

  final LampRegistry registry;
  final List<Uint8List> frames = [];

  void close() => registry.dispose();
}

/// Saves through JSON text, like the phone does.
class _JsonStore implements LampStore {
  String _raw = '[]';

  @override
  Future<List<SavedLamp>> load() async => [
    for (final item in jsonDecode(_raw) as List)
      SavedLamp.fromJson((item as Map).cast<String, Object?>())!,
  ];

  @override
  Future<void> save(List<SavedLamp> lamps) async =>
      _raw = jsonEncode([for (final lamp in lamps) lamp.toJson()]);
}
