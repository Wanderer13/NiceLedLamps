import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'lamp_models.dart';

class LednetScene {
  const LednetScene({
    required this.performMode,
    required this.otherMode,
    required this.direction,
    required this.palette,
    this.speed = 80,
    this.density = 100,
  });

  final int performMode;
  final int otherMode;
  final int direction;
  final int speed;
  final int density;
  final List<(int, int, int)> palette;
}

/// Zengge / LEDnetWF Bluetooth framing used by IOTBT, IOTWF, and LEDnetWF lamps.
class LednetProtocol {
  static const String serviceUuid = 'ffff';
  static const String writeUuid = 'ff01';
  static const String notifyUuid = 'ff02';
  static const int defaultSegments = 20;
  static const int defaultLedCount = 60;
  static const int paintStill = 0;
  static const int paintFlowingWater = 1;
  static const int paintTwinkleFlicker = 3;
  static const int paintTwinkleBreathe = 4;
  static const int paintDirection = 1;
  static const int paintDensity = 80;
  static const int paintMaxLeds = (254 - 11) * 8;

  static bool isLednetName(String? name) {
    final upper = (name ?? '').trim().toUpperCase();
    return upper.startsWith('IOTB') ||
        upper.startsWith('IOTWF') ||
        upper.startsWith('LEDNETWF');
  }

  static bool isZenggeAdvertisement(int manufacturerId) {
    final high = (manufacturerId >> 8) & 0xFF;
    return high >= 0x5A && high <= 0x5E;
  }

  static Uint8List wrap(List<int> payload, {int family = 0x0B, int seq = 0}) {
    final packet = Uint8List(8 + payload.length);
    packet[0] = 0x00;
    packet[1] = seq & 0xFF;
    packet[2] = 0x80;
    packet[3] = 0x00;
    packet[4] = (payload.length >> 8) & 0xFF;
    packet[5] = payload.length & 0xFF;
    packet[6] = (payload.length + 1) & 0xFF;
    packet[7] = family & 0xFF;
    packet.setRange(8, packet.length, payload);
    return packet;
  }

  static Uint8List power(bool on, {int seq = 0}) {
    final payload = <int>[
      0x3B,
      on ? 0x23 : 0x24,
      0x00,
      0x00,
      0x00,
      0x00,
      0x00,
      0x00,
      0x00,
      0x32,
      0x00,
      0x00,
    ];
    payload.add(_checksum(payload));
    return wrap(payload, seq: seq);
  }

  static Uint8List color(
    int r,
    int g,
    int b, {
    int brightness = 100,
    int segments = defaultSegments,
    int seq = 0,
  }) {
    final hsv = _rgbToHsv(r, g, b);
    final packed = packHueSaturation(hsv.hue, hsv.saturation);
    final level = max(1, min(100, ((brightness.clamp(0, 100) * hsv.value) / 100).round()));
    final count = segments.clamp(1, defaultSegments);
    final payload = <int>[0xE1, 0x03, 0x00, count, 0x00, 0x00, count];
    for (var i = 0; i < count; i++) {
      payload.addAll([0xA1, packed.hi, packed.lo, level]);
    }
    return wrap(payload, seq: seq);
  }

  static Uint8List segmentColors(
    List<RgbColor> colors, {
    int brightness = 100,
    int segments = defaultSegments,
    int seq = 0,
  }) {
    final count = segments.clamp(1, defaultSegments);
    final payload = <int>[0xE1, 0x03, 0x00, count, 0x00, 0x00, count];
    for (var i = 0; i < count; i++) {
      final color = colors.isEmpty
          ? const RgbColor(0, 0, 0)
          : colors[i % colors.length];
      final hsv = _rgbToHsv(color.r, color.g, color.b);
      final packed = packHueSaturation(hsv.hue, hsv.saturation);
      final level = max(1, min(100, ((brightness.clamp(0, 100) * hsv.value) / 100).round()));
      payload.addAll([0xA1, packed.hi, packed.lo, level]);
    }
    return wrap(payload, seq: seq);
  }

  static Uint8List stateQuery({int seq = 0}) {
    return wrap(const [0xEA, 0x81, 0x8A, 0x8B], family: 0x0A, seq: seq);
  }

  static List<int>? extractStatePayload(List<int> raw) {
    if (raw.isEmpty) return null;
    if (raw.first == 0x7B) {
      try {
        final decoded = jsonDecode(utf8.decode(raw));
        if (decoded is Map && decoded['payload'] is String) {
          return extractStatePayload(_hexBytes(decoded['payload'] as String));
        }
      } catch (_) {
        // Fall through to a raw EA 81 search.
      }
    }
    for (var i = 0; i + 1 < raw.length; i++) {
      if (raw[i] == 0xEA && raw[i + 1] == 0x81) {
        return raw.sublist(i);
      }
    }
    return null;
  }

  static int? parseLedCount(List<int> data) {
    if (data.length < 19 || data[0] != 0xEA || data[1] != 0x81) return null;
    final perSegment = ((data[17] & 0xFF) << 8) | (data[18] & 0xFF);
    if (perSegment <= 0) return null;
    final segments = parseSegmentCount(data) ?? 1;
    final total = perSegment * segments;
    return total.clamp(1, paintMaxLeds);
  }

  static int? parseSegmentCount(List<int> data) {
    if (data.length < 24 || data[0] != 0xEA || data[1] != 0x81) return null;
    final segments = data[23] & 0xFF;
    return segments <= 0 ? 1 : segments;
  }

  static bool isPaintMode(List<int> data) {
    return data.length > 7 &&
        data[0] == 0xEA &&
        data[1] == 0x81 &&
        (data[7] & 0xFF) == 0x66;
  }

  static Uint8List paint({
    required List<int> leds,
    required int ledCount,
    required int r,
    required int g,
    required int b,
    int brightness = 100,
    int motion = paintStill,
    int direction = paintDirection,
    int density = paintDensity,
    int speed = 100,
    int seq = 0,
  }) {
    final count = ledCount.clamp(1, paintMaxLeds);
    final hsv = _rgbToHsv(r, g, b);
    final packed = packHueSaturation(hsv.hue, hsv.saturation);
    final level = max(1, min(100, ((brightness.clamp(0, 100) * hsv.value) / 100).round()));
    final mask = Uint8List((count + 7) ~/ 8);
    for (final led in leds) {
      if (led < 1 || led > count) continue;
      mask[(led - 1) ~/ 8] |= 0x80 >> ((led - 1) % 8);
    }
    final payload = <int>[
      0xE1,
      0x0D,
      motion.clamp(0, 8),
      direction.clamp(1, 2),
      density.clamp(1, 100),
      speed.clamp(1, 100),
      0x00,
      packed.hi,
      packed.lo,
      level,
      0x64,
      ...mask,
    ];
    return wrap(payload, family: 0x0A, seq: seq);
  }

  static List<({RgbColor color, List<int> leds})> groupPaintLeds(
    List<RgbColor> colors,
  ) {
    final groups = <String, ({RgbColor color, List<int> leds})>{};
    for (var i = 0; i < colors.length; i++) {
      final color = colors[i];
      final hsv = _rgbToHsv(color.r, color.g, color.b);
      final key = '${hsv.hue}:${hsv.saturation}:${hsv.value}';
      final existing = groups[key];
      if (existing == null) {
        groups[key] = (color: color, leds: [i + 1]);
      } else {
        existing.leds.add(i + 1);
      }
    }
    return groups.values.toList();
  }

  static int frameLengthForPaint(int ledCount) {
    final count = ledCount.clamp(1, paintMaxLeds);
    return 8 + 11 + ((count + 7) ~/ 8);
  }

  static Uint8List scene(
    int modeId, {
    int speed = 80,
    int brightness = 100,
    int seq = 0,
  }) {
    final scene = scenes[modeId] ?? scenes[2]!;
    final payload = <int>[
      0xE1,
      0x01,
      0x00,
      brightness.clamp(1, 100),
      scene.performMode,
      scene.otherMode,
      scene.direction,
      scene.density,
      speed.clamp(1, 100),
      0x00,
      0xA1,
      0x00,
      0x00,
      0x00,
      scene.palette.length,
    ];
    for (final entry in scene.palette) {
      payload.addAll([0xA1, entry.$1, entry.$2, entry.$3]);
    }
    return wrap(payload, seq: seq);
  }

  /// A lamp-run animation with any palette. The lamp keeps playing it alone.
  static Uint8List effect({
    required int performMode,
    required List<RgbColor> palette,
    int otherMode = 0,
    int direction = 1,
    int density = 100,
    int speed = 80,
    int brightness = 100,
    int seq = 0,
  }) {
    final payload = <int>[
      0xE1,
      0x01,
      0x00,
      brightness.clamp(1, 100),
      performMode,
      otherMode,
      direction,
      density.clamp(1, 100),
      speed.clamp(1, 100),
      0x00,
      0xA1,
      0x00,
      0x00,
      0x00,
      palette.length,
    ];
    for (final color in palette) {
      final hsv = _rgbToHsv(color.r, color.g, color.b);
      final packed = packHueSaturation(hsv.hue, hsv.saturation);
      payload.addAll([0xA1, packed.hi, packed.lo, hsv.value]);
    }
    return wrap(payload, seq: seq);
  }

  static bool? parsePower(List<int> data) {
    if (data.length < 7 || data[0] != 0xEA || data[1] != 0x81) return null;
    if (data[6] == 0x23) return true;
    if (data[6] == 0x24) return false;
    return null;
  }

  static int frameLengthForSegments(int segments) {
    final count = segments.clamp(1, defaultSegments);
    return 8 + 7 + (count * 4);
  }

  static bool needsLongWrite(int mtu, int frameLength) {
    final payloadLimit = max(20, mtu - 3);
    return frameLength > payloadLimit;
  }

  /// Keep the full segment line even when the ATT MTU is still the default 23.
  /// Long writes carry the 95-byte color frame until a larger MTU is negotiated.
  static int segmentsForMtu(int mtu) {
    if (mtu <= 0) return defaultSegments;
    return defaultSegments;
  }

  static ({int hi, int lo}) packHueSaturation(int hue, int saturation) {
    final packed = ((hue & 0x1FF) << 7) | saturation.clamp(0, 100);
    return (hi: (packed >> 8) & 0xFF, lo: packed & 0xFF);
  }

  static int _checksum(List<int> payload) {
    var sum = 0;
    for (final byte in payload) {
      sum = (sum + byte) & 0xFF;
    }
    return sum;
  }

  static List<int> _hexBytes(String hex) {
    final cleaned = hex.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
    final bytes = <int>[];
    for (var i = 0; i + 1 < cleaned.length; i += 2) {
      bytes.add(int.parse(cleaned.substring(i, i + 2), radix: 16));
    }
    return bytes;
  }

  static ({int hue, int saturation, int value}) _rgbToHsv(int r, int g, int b) {
    final red = r.clamp(0, 255) / 255;
    final green = g.clamp(0, 255) / 255;
    final blue = b.clamp(0, 255) / 255;
    final maxChannel = max(red, max(green, blue));
    final minChannel = min(red, min(green, blue));
    final delta = maxChannel - minChannel;
    var hue = 0.0;
    if (delta != 0) {
      if (maxChannel == red) {
        hue = 60 * (((green - blue) / delta) % 6);
      } else if (maxChannel == green) {
        hue = 60 * (((blue - red) / delta) + 2);
      } else {
        hue = 60 * (((red - green) / delta) + 4);
      }
    }
    if (hue < 0) hue += 360;
    final saturation = maxChannel == 0 ? 0.0 : delta / maxChannel;
    return (
      hue: hue.round() % 360,
      saturation: (saturation * 100).round().clamp(0, 100),
      value: (maxChannel * 100).round().clamp(0, 100),
    );
  }

  /// Captured IOTBT segment scenes. Mode IDs match the vendor scene list.
  static const Map<int, LednetScene> scenes = {
    1: LednetScene(performMode: 0x01, otherMode: 0x00, direction: 0x01, palette: [(0x58, 0xDE, 0x61), (0x3C, 0x64, 0x64), (0x68, 0xE4, 0x64), (0x96, 0x64, 0x64)]),
    2: LednetScene(performMode: 0x03, otherMode: 0x00, direction: 0x01, palette: [(0x0C, 0x64, 0x64), (0x1E, 0x64, 0x64), (0x5A, 0x64, 0x64), (0x6C, 0xE4, 0x64), (0x96, 0x64, 0x64)]),
    3: LednetScene(performMode: 0x14, otherMode: 0x00, direction: 0x01, speed: 65, palette: [(0x50, 0x64, 0x64), (0x5D, 0x64, 0x64), (0x87, 0x64, 0x64)]),
    4: LednetScene(performMode: 0x05, otherMode: 0x00, direction: 0x01, palette: [(0x85, 0x64, 0x64), (0x96, 0xE4, 0x50), (0x6B, 0xD8, 0x64), (0x59, 0xE4, 0x64)]),
    5: LednetScene(performMode: 0x02, otherMode: 0x02, direction: 0x01, palette: [(0x00, 0x64, 0x64), (0x0F, 0x64, 0x64), (0x1E, 0x64, 0x64), (0x3C, 0x64, 0x64), (0x5A, 0x64, 0x64), (0x78, 0x64, 0x64), (0x88, 0xE4, 0x64)]),
    6: LednetScene(performMode: 0x09, otherMode: 0x00, direction: 0x01, palette: [(0x1C, 0xE4, 0x64), (0x9A, 0x63, 0x64), (0xAA, 0x64, 0x64), (0x64, 0xE4, 0x64)]),
    7: LednetScene(performMode: 0x02, otherMode: 0x00, direction: 0x01, palette: [(0x46, 0xE3, 0x64), (0x65, 0xE4, 0x64)]),
    8: LednetScene(performMode: 0x03, otherMode: 0x00, direction: 0x01, palette: [(0x5A, 0x37, 0x64), (0x00, 0x00, 0x64)]),
    9: LednetScene(performMode: 0x08, otherMode: 0x00, direction: 0x01, speed: 40, palette: [(0x00, 0x64, 0x64), (0x0F, 0xE4, 0x64), (0x1E, 0x64, 0x64)]),
    10: LednetScene(performMode: 0x06, otherMode: 0x00, direction: 0x01, palette: [(0x1C, 0x64, 0x64), (0x13, 0x64, 0x64), (0xA8, 0x64, 0x64)]),
    11: LednetScene(performMode: 0x03, otherMode: 0x00, direction: 0x01, palette: [(0x5A, 0xE4, 0x64), (0x67, 0x64, 0x64), (0x63, 0xAC, 0x64)]),
    12: LednetScene(performMode: 0x06, otherMode: 0x00, direction: 0x01, palette: [(0x5C, 0xE4, 0x64), (0x4C, 0xE4, 0x64)]),
    13: LednetScene(performMode: 0x0C, otherMode: 0x01, direction: 0x01, speed: 60, palette: [(0x67, 0xE4, 0x64), (0x82, 0xE4, 0x64)]),
    14: LednetScene(performMode: 0x09, otherMode: 0x00, direction: 0x01, palette: [(0x3C, 0xE4, 0x64), (0x2D, 0x64, 0x64)]),
    15: LednetScene(performMode: 0x02, otherMode: 0x00, direction: 0x01, palette: [(0x70, 0xE4, 0x64), (0x5F, 0xE4, 0x64), (0x47, 0xE4, 0x64)]),
    16: LednetScene(performMode: 0x12, otherMode: 0x01, direction: 0x01, palette: [(0x22, 0x64, 0x64), (0x09, 0xE4, 0x64), (0x5D, 0xE4, 0x64), (0x8C, 0x64, 0x64), (0x00, 0x00, 0x64)]),
    17: LednetScene(performMode: 0x16, otherMode: 0x00, direction: 0x01, palette: [(0x64, 0x64, 0x64), (0x4F, 0x64, 0x64), (0x3C, 0xE4, 0x64)]),
    18: LednetScene(performMode: 0x16, otherMode: 0x00, direction: 0x01, palette: [(0x10, 0xE2, 0x64), (0x1E, 0x64, 0x64), (0x01, 0x64, 0x64)]),
    19: LednetScene(performMode: 0x14, otherMode: 0x00, direction: 0x02, speed: 65, palette: [(0x18, 0xE4, 0x64), (0x03, 0xE3, 0x64), (0xA2, 0x64, 0x64), (0x86, 0xE4, 0x64)]),
    20: LednetScene(performMode: 0x13, otherMode: 0x00, direction: 0x01, palette: [(0x1D, 0xE3, 0x64), (0x10, 0x5F, 0x64), (0x00, 0x64, 0x64)]),
    21: LednetScene(performMode: 0x0D, otherMode: 0x02, direction: 0x01, speed: 60, palette: [(0x1E, 0x64, 0x64), (0x00, 0x00, 0x64)]),
    22: LednetScene(performMode: 0x0B, otherMode: 0x00, direction: 0x01, palette: [(0x00, 0x00, 0x64), (0x64, 0x64, 0x64)]),
    23: LednetScene(performMode: 0x11, otherMode: 0x01, direction: 0x01, palette: [(0x1A, 0x64, 0x64), (0x00, 0x00, 0x64)]),
    24: LednetScene(performMode: 0x10, otherMode: 0x00, direction: 0x01, palette: [(0x00, 0x64, 0x64), (0x1E, 0x64, 0x64), (0x3C, 0x64, 0x64), (0x5A, 0x64, 0x64), (0x94, 0x64, 0x64), (0x00, 0x00, 0x64)]),
    25: LednetScene(performMode: 0x03, otherMode: 0x00, direction: 0x01, palette: [(0x00, 0x64, 0x64), (0x19, 0xE4, 0x64), (0x3B, 0xE4, 0x64), (0x66, 0xE4, 0x64), (0x85, 0x64, 0x64)]),
    26: LednetScene(performMode: 0x66, otherMode: 0x00, direction: 0x01, palette: [(0x00, 0x64, 0x64), (0x00, 0x00, 0x64), (0x3C, 0x64, 0x64), (0x00, 0x00, 0x64)]),
    27: LednetScene(performMode: 0x15, otherMode: 0x00, direction: 0x01, palette: [(0x59, 0xE4, 0x64), (0x43, 0x64, 0x64), (0x0B, 0xE4, 0x64), (0x86, 0xE4, 0x64), (0x79, 0xE4, 0x64)]),
    28: LednetScene(performMode: 0x65, otherMode: 0x00, direction: 0x01, palette: [(0x00, 0x64, 0x64), (0x0C, 0x64, 0x64), (0x7C, 0xE4, 0x64), (0x45, 0xE4, 0x64)]),
    29: LednetScene(performMode: 0x08, otherMode: 0x00, direction: 0x01, speed: 40, palette: [(0xAA, 0x64, 0x64), (0x91, 0xE4, 0x64)]),
    30: LednetScene(performMode: 0x06, otherMode: 0x00, direction: 0x01, palette: [(0x1D, 0xE4, 0x64), (0x0D, 0xE4, 0x64), (0x61, 0xE4, 0x64), (0x8B, 0xE4, 0x64)]),
    31: LednetScene(performMode: 0x02, otherMode: 0x00, direction: 0x01, palette: [(0xA0, 0x64, 0x64), (0xA4, 0x15, 0x64), (0x88, 0xE4, 0x64)]),
    32: LednetScene(performMode: 0x09, otherMode: 0x00, direction: 0x01, palette: [(0x52, 0xE4, 0x64), (0x39, 0xE4, 0x64), (0x28, 0x64, 0x64)]),
    33: LednetScene(performMode: 0x0A, otherMode: 0x00, direction: 0x01, speed: 50, palette: [(0x68, 0x64, 0x64), (0x5E, 0xE4, 0x64)]),
    34: LednetScene(performMode: 0x03, otherMode: 0x00, direction: 0x01, palette: [(0x00, 0x64, 0x64), (0x1E, 0x64, 0x64), (0x9D, 0x64, 0x64)]),
    35: LednetScene(performMode: 0x07, otherMode: 0x00, direction: 0x01, palette: [(0x07, 0x64, 0x64), (0x07, 0x64, 0x64), (0x20, 0xE4, 0x64), (0x20, 0xE4, 0x64), (0x43, 0x64, 0x64), (0x43, 0x64, 0x64), (0x65, 0xE4, 0x64), (0x65, 0xE4, 0x64)]),
    36: LednetScene(performMode: 0x06, otherMode: 0x00, direction: 0x01, palette: [(0x3C, 0xE4, 0x64), (0x14, 0x64, 0x64), (0x00, 0x64, 0x64), (0x8E, 0x64, 0x64), (0x6C, 0xE4, 0x64)]),
    37: LednetScene(performMode: 0x09, otherMode: 0x00, direction: 0x01, palette: [(0x44, 0x64, 0x64), (0x57, 0xE4, 0x50), (0x1E, 0xE0, 0x64)]),
    38: LednetScene(performMode: 0x01, otherMode: 0x00, direction: 0x01, palette: [(0x90, 0xDF, 0x64), (0x9F, 0xDC, 0x64), (0x6C, 0x64, 0x64), (0x63, 0x64, 0x64)]),
    39: LednetScene(performMode: 0x0F, otherMode: 0x00, direction: 0x01, palette: [(0xA2, 0xE4, 0x64), (0x00, 0x64, 0x64), (0x8B, 0xE4, 0x64)]),
    40: LednetScene(performMode: 0x0A, otherMode: 0x00, direction: 0x01, speed: 50, palette: [(0x2F, 0x64, 0x64), (0x1A, 0xE4, 0x64), (0x0D, 0xE4, 0x64)]),
    41: LednetScene(performMode: 0x0F, otherMode: 0x00, direction: 0x01, palette: [(0x0E, 0x64, 0x64), (0x22, 0x64, 0x64), (0x50, 0x64, 0x64), (0x75, 0xE4, 0x64), (0x91, 0x64, 0x64)]),
    42: LednetScene(performMode: 0x0A, otherMode: 0x00, direction: 0x01, speed: 50, palette: [(0x1C, 0x64, 0x64), (0x0D, 0xE4, 0x64), (0xA6, 0xE4, 0x64), (0x93, 0x64, 0x64), (0x8A, 0x64, 0x64)]),
    43: LednetScene(performMode: 0x06, otherMode: 0x00, direction: 0x01, palette: [(0x23, 0x64, 0x64), (0x23, 0x64, 0x64), (0x3F, 0xE4, 0x64), (0x3F, 0xE4, 0x64), (0x3F, 0xE4, 0x64), (0x5B, 0xE4, 0x64), (0x5B, 0xE4, 0x64), (0x5B, 0xE4, 0x64)]),
    44: LednetScene(performMode: 0x12, otherMode: 0x00, direction: 0x01, palette: [(0x87, 0xE4, 0x64), (0x9A, 0xE4, 0x64), (0x5D, 0xE4, 0x64), (0x6E, 0x64, 0x64)]),
    45: LednetScene(performMode: 0x0E, otherMode: 0x00, direction: 0x01, speed: 50, palette: [(0x00, 0x64, 0x64), (0x73, 0xE4, 0x64)]),
    46: LednetScene(performMode: 0x04, otherMode: 0x01, direction: 0x01, palette: [(0x00, 0x64, 0x64), (0x73, 0xE4, 0x64)]),
  };
}
