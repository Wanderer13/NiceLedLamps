import 'package:flutter_test/flutter_test.dart';
import 'package:led_control/ble/lamp_registry.dart';
import 'package:led_control/ble/lamp_store.dart';
import 'package:led_control/patterns/builtin_modes.dart';
import 'package:led_control/patterns/software_patterns.dart';
import 'package:led_control/protocol/elk_protocol.dart';
import 'package:led_control/protocol/lamp_models.dart';
import 'package:led_control/protocol/lednet_protocol.dart';
import 'package:led_control/protocol/magic_home_protocol.dart';
import 'package:led_control/protocol/mrstar_protocol.dart';
import 'package:led_control/protocol/protocol_detector.dart';
import 'package:led_control/protocol/zengge_ble_protocol.dart';

void main() {
  test('ELK frames match the Lotus Lantern layout', () {
    expect(ElkProtocol.power(true), [0x7E, 0x04, 0x04, 0x01, 0x00, 0x01, 0xFF, 0x00, 0xEF]);
    expect(ElkProtocol.power(false), [0x7E, 0x04, 0x04, 0x00, 0x00, 0x00, 0xFF, 0x00, 0xEF]);
    expect(ElkProtocol.color(255, 16, 0), [0x7E, 0x07, 0x05, 0x03, 255, 16, 0, 0x10, 0xEF]);
    expect(ElkProtocol.color(180, 0, 255), [0x7E, 0x07, 0x05, 0x03, 180, 0, 255, 0x10, 0xEF]);
    expect(ElkProtocol.brightness(40), [0x7E, 0x04, 0x01, 40, 0xFF, 0xFF, 0xFF, 0x00, 0xEF]);
    expect(ElkProtocol.melkBrightness(40), [0x7E, 0x04, 0x01, 40, 0xFF, 0x00, 0xFF, 0x00, 0xEF]);
    expect(ElkProtocol.elkBrightness(40), [0x7E, 0x00, 0x01, 40, 0xFF, 0xFF, 0x00, 0x00, 0xEF]);
    expect(ElkProtocol.mode(0x80), [0x7E, 0x05, 0x03, 0x80, 0x03, 0xFF, 0xFF, 0x00, 0xEF]);
    expect(elkModes, hasLength(29));
  });

  test('ELK encryption is used only for names with the ELK-* marker', () {
    final frame = ElkProtocol.power(true);
    expect(ElkProtocol.prepareWrite(frame, 'ELK-BLEDOM'), frame);

    final encrypted = ElkProtocol.prepareWrite(
      frame,
      'ELK-*BLEDOM',
      random: null,
    );
    expect(encrypted, hasLength(21));

    final fixed = ElkProtocol.encrypt(
      ElkProtocol.power(true),
      fixedRandom: List<int>.generate(12, (index) => index),
    );
    final again = ElkProtocol.encrypt(
      ElkProtocol.power(true),
      fixedRandom: List<int>.generate(12, (index) => index),
    );
    expect(fixed, again);
    expect(fixed, hasLength(21));
  });

  test('Triones and Magic Blue share Zengge command bytes', () {
    expect(ZenggeBleProtocol.power(true), [0xCC, 0x23, 0x33]);
    expect(ZenggeBleProtocol.color(1, 2, 3), [0x56, 1, 2, 3, 0x00, 0xF0, 0xAA]);
    expect(ZenggeBleProtocol.color(180, 0, 255), [0x56, 180, 0, 255, 0x00, 0xF0, 0xAA]);
    expect(ZenggeBleProtocol.white(20), [0x56, 0x00, 0x00, 0x00, 20, 0x0F, 0xAA]);
    expect(ZenggeBleProtocol.mode(0x25, 100), [0xBB, 0x25, 0x01, 0x44]);
    expect(zenggeModes, hasLength(20));
  });

  test('Magic Home frames include a checksum and choose color length by model', () {
    final on = MagicHomeProtocol.power(true);
    expect(on.sublist(0, 3), [0x71, 0x23, 0x0F]);
    expect(MagicHomeProtocol.checksumOk(on), isTrue);

    final purple = MagicHomeProtocol.color(r: 180, g: 0, b: 255, nineByte: false);
    expect(purple.sublist(1, 4), [180, 0, 255]);
    expect(MagicHomeProtocol.checksumOk(purple), isTrue);
    final custom = MagicHomeProtocol.customPattern(
      const [RgbColor(0, 255, 0), RgbColor(0, 0, 255)],
      speed: 100,
    );
    expect(custom.first, 0x51);
    expect(custom.sublist(1, 4), [0, 255, 0]);
    expect(MagicHomeProtocol.checksumOk(custom), isTrue);
    expect(MagicHomeProtocol.isAddressable(0xA1), isTrue);

    final shortColor = MagicHomeProtocol.color(r: 10, g: 20, b: 30, nineByte: false);
    expect(shortColor, hasLength(8));
    expect(MagicHomeProtocol.checksumOk(shortColor), isTrue);

    final longColor = MagicHomeProtocol.color(r: 10, g: 20, b: 30, nineByte: true);
    expect(longColor, hasLength(9));
    expect(MagicHomeProtocol.usesNineByteColor(0x35), isTrue);
    expect(MagicHomeProtocol.usesNineByteColor(0x06), isFalse);

    final state = MagicHomeProtocol.parseState([
      0x81, 0x06, 0x23, 0x61, 0x00, 0x00, 10, 20, 30, 0, 4, 0, 0xF0,
      _checksum([0x81, 0x06, 0x23, 0x61, 0x00, 0x00, 10, 20, 30, 0, 4, 0, 0xF0]),
    ]);
    expect(state, isNotNull);
    expect(state!.model, 0x06);
    expect(state.powerOn, isTrue);
    expect(state.r, 10);
  });

  test('discovery reply and protocol detection', () {
    final device = MagicHomeDiscovery.parseReply('192.168.1.50,806A34112233,AK001-ZJ21413,uuid');
    expect(device, isNotNull);
    expect(device!.ip, '192.168.1.50');
    expect(device.name, contains('112233'));
    expect(
      MagicHomeDiscovery.parseReply(
        MagicHomeProtocol.discoveryProbe,
        fallbackIp: '100.84.177.137',
      ),
      isNull,
    );
    expect(
      MagicHomeDiscovery.parseReply('not-a-lamp', fallbackIp: '100.84.177.137'),
      isNull,
    );

    expect(ProtocolDetector.familyFromName('ELK-BLEDOM'), ProtocolFamily.elk);
    expect(ProtocolDetector.familyFromName('LED LIGHT STRIP'), ProtocolFamily.elk);
    expect(ProtocolDetector.familyFromName('Triones-AB'), ProtocolFamily.triones);
    expect(ProtocolDetector.familyFromName('QHM-1234'), ProtocolFamily.triones);
    expect(ProtocolDetector.familyFromName('ld-20'), ProtocolFamily.triones);
    expect(ProtocolDetector.familyFromName('LD-20'), ProtocolFamily.triones);
    expect(
      ProtocolDetector.looksLikeLamp(name: 'ld-20', serviceUuids: const []),
      isTrue,
    );
    expect(ProtocolDetector.familyFromName('LEDBLE-99'), ProtocolFamily.magicBlue);
    expect(ProtocolDetector.familyFromName('IOTBTE41'), ProtocolFamily.lednet);
    expect(ProtocolDetector.familyFromName('LEDNETWF02001D'), ProtocolFamily.lednet);
    expect(
      ProtocolDetector.looksLikeLamp(name: 'IOTBTE41', serviceUuids: const []),
      isTrue,
    );
    expect(
      ProtocolDetector.looksLikeLamp(
        name: '',
        serviceUuids: const [],
        manufacturerIds: const [0x5A00],
      ),
      isTrue,
    );
    expect(
      ProtocolDetector.resolve(
        name: 'IOTBTE41',
        serviceUuids: ['0000ffff-0000-1000-8000-00805f9b34fb'],
        characteristicUuids: ['ff01'],
      ),
      ProtocolFamily.lednet,
    );
    expect(ProtocolDetector.familyFromName('GATT--DEMO'), ProtocolFamily.mrStar);
    expect(ProtocolDetector.familyFromName('GATT-DEMO'), ProtocolFamily.mrStar);
    expect(
      ProtocolDetector.looksLikeLamp(name: 'GATT--DEMO', serviceUuids: const []),
      isTrue,
    );
    expect(
      ProtocolDetector.resolve(
        name: 'GATT--DEMO',
        serviceUuids: ['0000fff0-0000-1000-8000-00805f9b34fb'],
        characteristicUuids: ['fff3'],
      ),
      ProtocolFamily.mrStar,
    );

    expect(
      ProtocolDetector.resolve(
        name: 'LEDBLE-99',
        serviceUuids: ['0000fff0-0000-1000-8000-00805f9b34fb'],
        characteristicUuids: ['fff3'],
      ),
      ProtocolFamily.elk,
    );
    expect(
      ProtocolDetector.familyFromServices(['ffd5']),
      ProtocolFamily.triones,
    );
  });

  test('LEDnet frames wrap segment color and power commands', () {
    final power = LednetProtocol.power(true);
    expect(power.sublist(0, 8), [0x00, 0x00, 0x80, 0x00, 0x00, 0x0D, 0x0E, 0x0B]);
    expect(power.sublist(8, 10), [0x3B, 0x23]);
    expect(power.last, 0x90);

    final blue = LednetProtocol.color(0, 0, 255, brightness: 100, segments: 20);
    expect(blue.length, 95);
    expect(blue.sublist(7, 15), [0x0B, 0xE1, 0x03, 0x00, 0x14, 0x00, 0x00, 0x14]);
    expect(blue.sublist(15, 19), [0xA1, 0x78, 0x64, 0x64]);
    final purple = LednetProtocol.color(180, 0, 255, brightness: 100, segments: 20);
    expect(purple.sublist(15, 19), [0xA1, 0x8D, 0x64, 0x64]);
    expect(LednetProtocol.color(0, 0, 255, seq: 4)[1], 4);
    expect(LednetProtocol.power(true, seq: 3)[1], 3);
    expect(LednetProtocol.segmentsForMtu(23), 20);
    expect(LednetProtocol.segmentsForMtu(185), 20);
    expect(LednetProtocol.frameLengthForSegments(20), 95);
    expect(LednetProtocol.needsLongWrite(23, 95), isTrue);
    expect(LednetProtocol.needsLongWrite(185, 95), isFalse);
    expect(lednetModes, hasLength(46));
  });

  test('MR Star frames use HSV color and the BC packet layout', () {
    expect(MrStarProtocol.power(true), [0xBC, 0x01, 0x01, 0x01, 0x55]);
    expect(MrStarProtocol.power(false), [0xBC, 0x01, 0x01, 0x00, 0x55]);
    expect(MrStarProtocol.color(255, 0, 0), [0xBC, 0x04, 0x06, 0x00, 0x00, 0x03, 0xE8, 0x00, 0x00, 0x55]);
    expect(MrStarProtocol.color(180, 0, 255), [0xBC, 0x04, 0x06, 0x01, 0x1A, 0x03, 0xE8, 0x00, 0x00, 0x55]);
    expect(MrStarProtocol.brightness(100), [0xBC, 0x05, 0x06, 0x03, 0xE8, 0x00, 0x00, 0x00, 0x00, 0x55]);
    expect(MrStarProtocol.mode(91), [0xBC, 0x06, 0x02, 0x00, 0x5B, 0x55]);
    expect(MrStarProtocol.speed(40), [0xBC, 0x08, 0x01, 0x28, 0x55]);
    expect(MrStarProtocol.rgbValue(180, 0, 255), 100);
    expect(MrStarProtocol.rgbValue(90, 0, 128), 50);
    expect(MrStarProtocol.brightness(50)[3], 0x01);
    expect(MrStarProtocol.brightness(50)[4], 0xF4);
    expect(MrStarProtocol.paceModeFor(6), 91);
    expect(MrStarProtocol.paceModeFor(2), 0x54);
  });

  test('color order remaps app red onto a GRB strip', () {
    expect(ColorOrder.grb.apply(const RgbColor(255, 0, 0)).hex, '#00FF00');
    expect(ColorOrder.rgb.apply(const RgbColor(180, 0, 255)).hex, '#B400FF');
    expect(ColorOrder.bgr.apply(const RgbColor(255, 0, 0)).hex, '#0000FF');
  });

  test('color hex uses two digits per channel', () {
    expect(const RgbColor(255, 0, 16).hex, '#FF0010');
  });

  test('own rhythms ask for a color only when the effect uses it', () {
    expect(SoftwarePattern.breath.needsColor, isTrue);
    expect(SoftwarePattern.sparkle.needsColor, isTrue);
    expect(SoftwarePattern.twinkle.needsColor, isTrue);
    expect(SoftwarePattern.rainbow.needsColor, isFalse);
    expect(SoftwarePattern.candle.needsColor, isFalse);
    expect(SoftwarePattern.rush.needsColor, isFalse);
    expect(SoftwarePattern.wave.needsColor, isFalse);
    expect(SoftwarePattern.pace.needsColor, isTrue);
    expect(SoftwarePattern.pace.usesSegments, isTrue);
    expect(visiblePatterns, contains(SoftwarePattern.wave));
    expect(SoftwarePattern.tree.needsColor, isFalse);
    expect(SoftwarePattern.snow.needsColor, isFalse);
    expect(SoftwarePattern.holly.needsColor, isFalse);
    expect(SoftwarePattern.tree.usesLampPaint, isTrue);
    expect(SoftwarePattern.snow.lampMotion, LednetProtocol.paintTwinkleBreathe);
    expect(SoftwarePattern.holly.lampMotion, LednetProtocol.paintFlowingWater);
    expect(visiblePatterns, containsAll([
      SoftwarePattern.rush,
      SoftwarePattern.disco,
      SoftwarePattern.twinkle,
      SoftwarePattern.comet,
      SoftwarePattern.neon,
      SoftwarePattern.pace,
      SoftwarePattern.tree,
      SoftwarePattern.snow,
      SoftwarePattern.holly,
    ]));
  });

  test('pace walks more than three colors from one segment to the next', () {
    expect(SoftwarePatternEngine.defaultPaceColors.length, greaterThan(3));
    final engine = SoftwarePatternEngine(SoftwarePattern.pace);
    expect(engine.next(const RgbColor(0, 0, 0)).hex, '#00FF00');
    expect(engine.next(const RgbColor(0, 0, 0)).hex, '#FFFF00');
    expect(engine.next(const RgbColor(0, 0, 0)).hex, '#FF7800');
    expect(engine.next(const RgbColor(0, 0, 0)).hex, '#FF0000');

    final first = SoftwarePatternEngine(SoftwarePattern.pace).nextSegments(6);
    expect(first.map((color) => color.hex), [
      '#00FF00',
      '#FFFF00',
      '#FF7800',
      '#FF0000',
      '#B400FF',
      '#283CFF',
    ]);
    final frame = LednetProtocol.segmentColors(first, brightness: 100, segments: 6);
    expect(frame.sublist(15, 19), [0xA1, 0x3C, 0x64, 0x64]);
    expect(frame.sublist(19, 23), [0xA1, 0x1E, 0x64, 0x64]);
    expect(
      frame.sublist(23, 27),
      LednetProtocol.color(255, 120, 0, brightness: 100, segments: 6).sublist(15, 19),
    );

    final custom = SoftwarePatternEngine(SoftwarePattern.pace).nextSegments(
      3,
      paceColors: const [
        RgbColor(0, 0, 255),
        RgbColor(180, 0, 255),
        RgbColor(255, 80, 160),
      ],
    );
    expect(custom.map((color) => color.hex), ['#0000FF', '#B400FF', '#FF50A0']);

    final line = SoftwarePatternEngine.paceSegments(
      3,
      paceColors: const [
        RgbColor(0, 255, 0),
        RgbColor(0, 0, 255),
        RgbColor(255, 0, 0),
      ],
    );
    expect(line.map((color) => color.hex), ['#00FF00', '#0000FF', '#FF0000']);
    final shifted = SoftwarePatternEngine.paceSegments(
      3,
      paceColors: const [
        RgbColor(0, 255, 0),
        RgbColor(0, 0, 255),
        RgbColor(255, 0, 0),
      ],
      tick: 1,
    );
    expect(shifted.map((color) => color.hex), ['#0000FF', '#FF0000', '#00FF00']);
    expect(
      SoftwarePatternEngine.paceLampColor(
        paceColors: const [
          RgbColor(0, 255, 0),
          RgbColor(0, 0, 255),
          RgbColor(255, 0, 0),
        ],
        lampIndex: 1,
        tick: 1,
      ).hex,
      '#FF0000',
    );
    final mtuFrame = LednetProtocol.segmentColors(line, brightness: 100, segments: 20);
    expect(mtuFrame.length, 95);

    final ledLine = SoftwarePatternEngine.paceLedLine(
      6,
      paceColors: const [
        RgbColor(0, 255, 0),
        RgbColor(0, 0, 255),
      ],
    );
    expect(ledLine, hasLength(6));
    expect(ledLine.first.hex, '#00FF00');
    expect(ledLine[1].hex, '#00FF00');
    expect(ledLine[3].hex, '#0000FF');
    final longLine = SoftwarePatternEngine.paceLedLine(60);
    expect(LednetProtocol.groupPaintLeds(longLine).length, lessThan(20));
  });

  test('LEDnet paint, state query, and LED count parse', () {
    final query = LednetProtocol.stateQuery(seq: 2);
    expect(query.sublist(0, 8), [0x00, 0x02, 0x80, 0x00, 0x00, 0x04, 0x05, 0x0A]);
    expect(query.sublist(8), [0xEA, 0x81, 0x8A, 0x8B]);

    final state = List<int>.filled(24, 0);
    state[0] = 0xEA;
    state[1] = 0x81;
    state[17] = 0x00;
    state[18] = 60;
    state[23] = 2;
    expect(LednetProtocol.parseLedCount(state), 120);
    expect(
      LednetProtocol.extractStatePayload([0x00, 0x01, 0x80, ...state])!.sublist(0, 2),
      [0xEA, 0x81],
    );

    final paint = LednetProtocol.paint(
      leds: const [1, 2],
      ledCount: 8,
      r: 0,
      g: 255,
      b: 0,
      brightness: 100,
      motion: LednetProtocol.paintFlowingWater,
      speed: 80,
    );
    expect(paint.sublist(7, 10), [0x0A, 0xE1, 0x0D]);
    expect(paint[10], LednetProtocol.paintFlowingWater);
    final still = LednetProtocol.paint(
      leds: const [1, 2],
      ledCount: 8,
      r: 0,
      g: 255,
      b: 0,
      brightness: 100,
      motion: LednetProtocol.paintStill,
      speed: 80,
    );
    expect(still[10], LednetProtocol.paintStill);
    expect(paint[13], 80);
    expect(paint.last, 0xC0);

    final tree = SoftwarePatternEngine.treeLedPicture(14);
    expect(tree.first.hex, SoftwarePatternEngine.treeRed.hex);
    expect(tree[1].hex, SoftwarePatternEngine.treeGreen.hex);
    final snow = SoftwarePatternEngine.snowLedPicture(8);
    expect(snow.first.hex, SoftwarePatternEngine.snowWhite.hex);
    final holly = SoftwarePatternEngine.hollyLedPicture(6);
    expect(holly.map((color) => color.hex), [
      SoftwarePatternEngine.hollyRed.hex,
      SoftwarePatternEngine.hollyRed.hex,
      SoftwarePatternEngine.hollyRed.hex,
      SoftwarePatternEngine.hollyGreen.hex,
      SoftwarePatternEngine.hollyGreen.hex,
      SoftwarePatternEngine.hollyGreen.hex,
    ]);
    expect(
      LednetProtocol.groupPaintLeds(holly).length,
      2,
    );
  });

  test('visible phone rhythms are grouped into calm and fun', () {
    final phone = phoneRhythmCategories.expand((group) => group.patterns).toSet();
    expect(phone, visiblePatterns.toSet());
    expect(phoneRhythmCategories.map((group) => group.name), ['Calm', 'Fun']);
  });

  test('saved garland state survives a round trip', () {
    const saved = SavedLamp(
      id: '08:65:F0:BF:5E:41',
      name: 'IOTBTE41',
      link: LampLink.bluetooth,
      family: ProtocolFamily.lednet,
      color: RgbColor(255, 0, 0),
      brightness: 80,
      white: 0,
      speed: 40,
      powerOn: true,
      modeId: 15,
      pattern: SoftwarePattern.rainbow,
      colorOrder: ColorOrder.grb,
      ledCountOverride: 120,
    );
    final restored = SavedLamp.fromJson(saved.toJson());
    expect(restored, isNotNull);
    expect(restored!.id, saved.id);
    expect(restored.family, ProtocolFamily.lednet);
    expect(restored.color.hex, '#FF0000');
    expect(restored.modeId, 15);
    expect(restored.pattern, SoftwarePattern.rainbow);
    expect(restored.colorOrder, ColorOrder.grb);
    expect(restored.ledCountOverride, 120);

    final legacy = SavedLamp.fromJson({
      'id': 'old',
      'name': 'IOTBT',
      'link': 'bluetooth',
      'family': 'lednet',
      'color': [255, 0, 0],
    });
    expect(legacy!.colorOrder, ColorOrder.rgb);
    expect(legacy.ledCountOverride, isNull);
  });

  test('phone rhythm ticks stay at or above the Bluetooth write gap', () {
    final registry = LampRegistry(store: MemoryLampStore());
    addTearDown(registry.dispose);
    expect(
      registry.patternIntervalMsForTest(100, SoftwarePattern.pace),
      greaterThanOrEqualTo(50),
    );
    expect(
      registry.patternIntervalMsForTest(100, SoftwarePattern.rainbow),
      greaterThanOrEqualTo(50),
    );
    expect(
      registry.patternIntervalMsForTest(100, SoftwarePattern.pace, wifi: true),
      greaterThanOrEqualTo(20),
    );
  });
}

int _checksum(List<int> payload) {
  var sum = 0;
  for (final byte in payload) {
    sum = (sum + byte) & 0xFF;
  }
  return sum;
}
