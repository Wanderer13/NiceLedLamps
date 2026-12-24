import 'dart:math';
import 'dart:typed_data';

class MrStarProtocol {
  static const String advertisedServiceUuid = '2022';
  static const String serviceUuid = 'fff0';
  static const String writeUuid = 'fff3';

  static Uint8List frame(int opcode, List<int> args) {
    return Uint8List.fromList([0xBC, opcode & 0xFF, args.length & 0xFF, ...args, 0x55]);
  }

  static Uint8List power(bool on) => frame(0x01, [on ? 0x01 : 0x00]);

  static Uint8List color(int r, int g, int b) {
    final hsv = rgbToHs(r, g, b);
    return frame(0x04, [
      (hsv.hue >> 8) & 0xFF,
      hsv.hue & 0xFF,
      (hsv.saturation >> 8) & 0xFF,
      hsv.saturation & 0xFF,
      0x00,
      0x00,
    ]);
  }

  static Uint8List brightness(int percent) {
    final level = (percent.clamp(0, 100) * 10).clamp(0, 1000);
    return frame(0x05, [
      (level >> 8) & 0xFF,
      level & 0xFF,
      0x00,
      0x00,
      0x00,
      0x00,
    ]);
  }

  static Uint8List mode(int modeId) {
    return frame(0x06, [(modeId >> 8) & 0xFF, modeId & 0xFF]);
  }

  static Uint8List speed(int percent) {
    return frame(0x08, [percent.clamp(1, 100)]);
  }

  static Uint8List direction(bool reverse) {
    return frame(0x07, [reverse ? 0x01 : 0x00]);
  }

  /// Firmware chase that matches a Pace palette size.
  static int paceModeFor(int colorCount) {
    if (colorCount >= 6) return 91;
    if (colorCount >= 3) return 55;
    return 0x54;
  }

  static int rgbValue(int r, int g, int b) {
    final peak = [r, g, b].map((channel) => channel.clamp(0, 255)).reduce(
          (left, right) => left > right ? left : right,
        );
    return ((peak * 100) / 255).round().clamp(0, 100);
  }

  static bool isMrStarName(String? name) {
    final upper = (name ?? '').toUpperCase().replaceAll(' ', '');
    return upper.contains('GATT') && upper.contains('DEMO');
  }

  static ({int hue, int saturation}) rgbToHs(int r, int g, int b) {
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
      saturation: (saturation * 1000).round().clamp(0, 1000),
    );
  }
}
