import 'dart:typed_data';

/// Shared command bytes for Triones and Magic Blue lamps.
class ZenggeBleProtocol {
  static Uint8List power(bool on) {
    return Uint8List.fromList([0xCC, on ? 0x23 : 0x24, 0x33]);
  }

  static Uint8List color(int r, int g, int b) {
    return Uint8List.fromList([0x56, r & 0xFF, g & 0xFF, b & 0xFF, 0x00, 0xF0, 0xAA]);
  }

  static Uint8List white(int level) {
    return Uint8List.fromList([0x56, 0x00, 0x00, 0x00, level.clamp(0, 255), 0x0F, 0xAA]);
  }

  static Uint8List mode(int modeId, int speedPercent) {
    return Uint8List.fromList([0xBB, modeId & 0xFF, delayFromSpeed(speedPercent), 0x44]);
  }

  /// 1 is fastest, 31 is slowest.
  static int delayFromSpeed(int speedPercent) {
    final speed = speedPercent.clamp(0, 100);
    return (((100 - speed) * 30) / 100).round() + 1;
  }
}

class TrionesProtocol {
  static const String serviceUuid = 'ffd5';
  static const String writeUuid = 'ffd9';
  static const String notifyUuid = 'ffd4';
}

class MagicBlueProtocol {
  static const String serviceUuid = 'ffe5';
  static const String writeUuid = 'ffe9';
  static const String notifyUuid = 'ffe4';
}
