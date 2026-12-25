import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:led_control/ble/lamp_connection.dart';
import 'package:led_control/ble/lamp_registry.dart';
import 'package:led_control/ble/lamp_store.dart';
import 'package:led_control/patterns/mode_settings.dart';
import 'package:led_control/patterns/own_mode.dart';
import 'package:led_control/patterns/software_patterns.dart';
import 'package:led_control/protocol/lamp_models.dart';
import 'package:led_control/ui/control_page.dart';
import 'package:material_ui/material_ui.dart';

const _red = RgbColor(255, 0, 0);
const _green = RgbColor(0, 255, 0);
const _blue = RgbColor(0, 0, 255);

OwnMode _picture({
  LedMotion motion = LedMotion.run,
  int groupSize = 1,
  List<int> cells = const [0, 1, OwnMode.dark, 0],
  bool? reverse,
}) => OwnMode(
  id: 'p',
  name: 'Picture',
  settings: ModeSettings(
    brightness: 80,
    speed: 35,
    colors: const [_red, _blue],
    reverse: reverse,
  ),
  cells: cells,
  groupSize: groupSize,
  motion: motion,
);

const _whole = OwnMode(
  id: 'w',
  name: 'Whole',
  base: SoftwarePattern.wave,
  settings: ModeSettings(brightness: 50, speed: 70, colors: [_red, _green], reverse: true),
);

void main() {
  test('groups and single LEDs lay out along the garland', () {
    String hexes(OwnMode mode, int count) =>
        mode.picture(count).map((color) => color.hex.substring(1, 3)).join(' ');
    expect(hexes(_picture(), 6), 'FF 00 00 FF FF 00'); // The picture repeats.
    expect(hexes(_picture(groupSize: 2, cells: const [0, 1]), 6), 'FF FF 00 00 FF FF');
  });

  test('an LED picture is painted still before it moves', () async {
    final rig = _Rig(ProtocolFamily.lednet, leds: 8);
    addTearDown(rig.close);
    await rig.registry.startOwnMode(_picture(reverse: true));
    final paint = rig.paints;
    expect(paint, hasLength(6)); // Red, blue, dark, then the same in motion.
    expect(paint.map((frame) => frame[10]), [0, 0, 0, 1, 1, 1]);
    expect(paint.map((frame) => frame[11]).toSet(), {2});
    expect(paint.map((frame) => frame[13]).toSet(), {35});
    final masks = paint.take(3).map((frame) => frame.last).toList();
    expect(masks.first, 0x99); // LEDs 1, 4, 5 and 8.
    expect(masks.reduce((a, b) => a | b), 0xFF);
    expect(masks.fold(0, (sum, mask) => sum + mask), 0xFF, reason: 'no LED twice');
    expect(rig.registry.activePattern, isNull);
    expect(rig.registry.brightness, 80);
  });

  test('a speed change does not repaint the still picture', () async {
    final rig = _Rig(ProtocolFamily.lednet, leds: 8);
    addTearDown(rig.close);
    await rig.registry.startOwnMode(_picture());
    rig.frames.clear();
    await rig.registry.applySpeed(90);
    expect(rig.paints.map((frame) => frame[10]), [1, 1, 1]);
    rig.frames.clear();
    await rig.registry.applyBrightness(20);
    expect(rig.paints.map((frame) => frame[10]), [0, 0, 0, 1, 1, 1]);
    rig.frames.clear();
    await rig.registry.applyLedCountOverride(16);
    expect(rig.paints.first.length, 8 + 11 + 2);
  });

  test('Steady and other modes leave the picture', () async {
    final rig = _Rig(ProtocolFamily.lednet, leds: 8);
    addTearDown(rig.close);
    await rig.registry.startOwnMode(_picture());
    rig.frames.clear();
    await rig.registry.applySolidColor();
    // An effect takes the lamp out of paint mode, then comes the plain color.
    expect(rig.frames.map((frame) => frame[9]), [0x01, 0x03]);
    await rig.registry.startOwnMode(_picture());
    rig.frames.clear();
    await rig.registry.startPattern(SoftwarePattern.rainbow);
    expect(rig.frames.map((frame) => frame[9]), [0x01]);
    expect(rig.registry.activeOwnMode, isNull);
    rig.frames.clear();
    await rig.registry.startOwnMode(_picture());
    expect(rig.paints, hasLength(6), reason: 'the picture was replaced');
  });

  test('a whole-garland mode uses its own colors, speed, and direction', () async {
    final rig = _Rig(ProtocolFamily.lednet);
    addTearDown(rig.close);
    await rig.registry.startOwnMode(_whole);
    final frame = rig.frames.last;
    expect(frame.sublist(9, 17), [0x01, 0x00, 50, 1, 0, 2, 100, 70]);
    expect(frame[22], 2);

    final wifi = _Rig(ProtocolFamily.magicHome);
    addTearDown(wifi.close);
    await wifi.registry.startOwnMode(_whole);
    expect(wifi.frames.last.first, 0x51);
    expect(wifi.frames.last.sublist(1, 8), [128, 0, 0, 0, 0, 128, 0]);
  });

  test('modes are offered only where the lamp can play them', () async {
    const preset = OwnMode(id: 's', name: 'Slow', settings: ModeSettings(speed: 10));
    bool melk(OwnMode mode) => mode.fits(ProtocolFamily.elk, melk: true);
    expect(melk(_picture()), isFalse);
    expect(melk(_whole), isFalse);
    expect(melk(preset), isTrue);
    expect(_picture().fits(ProtocolFamily.magicHome), isFalse);
    expect(_whole.fits(ProtocolFamily.magicHome), isTrue);
    expect(_picture().fits(ProtocolFamily.lednet), isTrue);
  });

  test('own modes are saved, survive a release, and can be deleted', () async {
    final lamps = MemoryLampStore();
    final modes = MemoryOwnModeStore();
    final rig = _Rig(ProtocolFamily.lednet, lamps: lamps, modes: modes, leds: 8);
    addTearDown(rig.close);
    await rig.registry.saveOwnMode('lamp', _picture());
    await rig.registry.applySpeed(15);

    final next = LampRegistry(store: lamps, ownModeStore: modes);
    addTearDown(next.dispose);
    await next.holdRememberedForTest();
    expect(next.activeOwnMode!.name, 'Picture');
    expect(next.activeOwnMode!.cells, _picture().cells);
    expect(next.activeOwnMode!.motion, LedMotion.run);
    expect(next.speed, 15);
    expect(next.colorNeeded, isFalse);

    await rig.registry.disconnect('lamp');
    expect(await modes.load(), hasLength(1));
    await next.deleteOwnMode('p');
    expect(next.activeOwnMode, isNull);
    expect(next.colorNeeded, isTrue);
    expect(await modes.load(), isEmpty);
  });

  test('closing the editor brings the earlier light back', () async {
    final rig = _Rig(ProtocolFamily.lednet, leds: 8);
    addTearDown(rig.close);
    final registry = rig.registry;
    await registry.startPattern(SoftwarePattern.snow);
    await registry.applyBrightness(45);
    await registry.previewOwnMode('lamp', _picture());
    await registry.previewOwnMode('lamp', _whole);
    expect(registry.brightness, 50);
    await registry.cancelOwnPreview();
    expect(registry.activePattern, SoftwarePattern.snow);
    expect(registry.activeOwnMode, isNull);
    expect(registry.brightness, 45);
    expect(rig.frames.last.sublist(9, 13), [0x01, 0x00, 45, 13]);

    await registry.applyPower(false);
    await registry.previewOwnMode('lamp', _whole);
    await registry.cancelOwnPreview();
    expect(registry.powerOn, isFalse);
    expect(rig.frames.last.sublist(8, 10), [0x3B, 0x24]);
  });

  test('unreadable saved modes are skipped', () async {
    final store = MemoryOwnModeStore()
      ..raw = '[3, {"name": "x"}, {"id": "a", "name": "A", "cells": ["?", 1], "groupSize": 0}]';
    final modes = await store.load();
    expect(modes.single.cells, [OwnMode.dark, 1]);
    expect(modes.single.groupSize, 1);
  });

  testWidgets('a mode is painted LED by LED and saved in the editor', (tester) async {
    _phone(tester);
    final rig = _Rig(ProtocolFamily.lednet, leds: 10);
    addTearDown(rig.close);
    await tester.pumpWidget(MaterialApp(home: ControlPage(registry: rig.registry)));
    await tester.tap(find.text('New mode'));
    await _settle(tester);
    expect(find.text('Animation'), findsOneWidget);
    await tester.tap(find.text('Each LED'));
    await _settle(tester);
    expect(find.byKey(const ValueKey('cell-9')), findsOneWidget);
    expect(find.byKey(const ValueKey('cell-10')), findsNothing);
    expect(find.textContaining('This garland has 10 LEDs.'), findsOneWidget);
    expect(find.text('Speed 60%'), findsNothing, reason: 'a still picture has no speed');
    await tester.tap(find.text('Run'));
    await _settle(tester);
    expect(find.text('Speed 60%'), findsOneWidget);
    await tester.tap(find.text('Color 2'));
    await tester.pump();
    await tester.tap(find.text('Fill all'));
    await _settle(tester);
    await tester.tap(find.text('Dark'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('cell-0')));
    await _settle(tester);
    expect(rig.registry.activeOwnMode!.cells, [-1, 1, 1, 1, 1, 1, 1, 1, 1, 1]);

    await tester.tap(find.text('LED groups'));
    await _settle(tester);
    expect(find.text('LEDs in a group: 5'), findsOneWidget);
    expect(rig.registry.activeOwnMode!.cells, [-1, 1]);

    await tester.enterText(find.byType(TextField), 'Window');
    await tester.tap(find.text('Save'));
    await _settle(tester);
    expect(find.widgetWithText(FilterChip, 'Window'), findsOneWidget);
    expect(rig.registry.activeOwnMode!.name, 'Window');
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Delete'));
    await _settle(tester);
    await tester.tap(find.text('Delete').last);
    await _settle(tester);
    expect(find.text('Window'), findsNothing);
  });

  testWidgets('a lamp without LED control gets only what it supports', (tester) async {
    _phone(tester);
    final rig = _Rig(ProtocolFamily.elk, name: 'MELK-OC21');
    addTearDown(rig.close);
    await tester.pumpWidget(MaterialApp(home: ControlPage(registry: rig.registry)));
    await tester.tap(find.text('New mode'));
    await _settle(tester);
    expect(find.text('Lights'), findsNothing);
    expect(find.text('Each LED'), findsNothing);
    expect(find.text('Add color'), findsNothing);
    expect(find.text('This lamp plays Fade in its own colors.'), findsOneWidget);
    expect(find.text('Speed 60%'), findsOneWidget);
    await tester.pageBack();
    await _settle(tester);
    expect(rig.registry.activeOwnMode, isNull);
    expect(rig.registry.ownModes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the system back gesture leaves the editor and restores the light', (
    tester,
  ) async {
    _phone(tester);
    tester.view.padding = const FakeViewPadding(bottom: 48);
    final rig = _Rig(ProtocolFamily.lednet, leds: 10);
    addTearDown(rig.close);
    await tester.pumpWidget(MaterialApp(home: ControlPage(registry: rig.registry)));
    await tester.tap(find.text('Snow'));
    await _settle(tester);
    await tester.tap(find.text('New mode'));
    await _settle(tester);
    expect(rig.registry.activeOwnMode, isNotNull);
    final list = tester.widget<ListView>(find.byType(ListView));
    expect(list.padding!.resolve(TextDirection.ltr).bottom, 32 + 48);

    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.text('Modes'), findsOneWidget);
    expect(rig.registry.activeOwnMode, isNull);
    expect(rig.registry.activePattern, SoftwarePattern.snow);
    expect(rig.registry.ownModes, isEmpty);
  });
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _settle(WidgetTester tester) =>
    tester.pumpAndSettle(const Duration(milliseconds: 200));

class _Rig {
  _Rig(
    ProtocolFamily family, {
    String name = 'Lamp',
    int? leds,
    LampStore? lamps,
    OwnModeStore? modes,
  }) : registry = LampRegistry(store: lamps ?? MemoryLampStore(), ownModeStore: modes) {
    final lamp = ConnectedLamp(
      id: 'lamp',
      name: name,
      link: family == ProtocolFamily.magicHome ? LampLink.wifi : LampLink.bluetooth,
      family: family,
    )..debugWrite = (frame) async => frames.add(Uint8List.fromList(frame));
    if (leds != null) lamp.applyLedCountOverride(leds);
    registry.attachConnectedForTest(lamp);
  }

  final LampRegistry registry;
  final List<Uint8List> frames = [];

  /// The `E1 0D` frames.
  List<Uint8List> get paints =>
      frames.where((frame) => frame[8] == 0xE1 && frame[9] == 0x0D).toList();

  void close() => registry.dispose();
}
