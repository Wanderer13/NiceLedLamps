import 'dart:math';
import 'dart:typed_data';

class ElkProtocol {
  static const String serviceUuid = 'fff0';
  static const String writeUuid = 'fff3';

  static const List<int> _presetKey = [
    0x2A, 0x7F, 0xC1, 0x94, 0x33, 0xDE, 0x45, 0xE0,
    0x8B, 0x11, 0x5C, 0xA6, 0x09, 0xF2, 0x7D, 0xB8,
  ];

  static bool isEncryptedName(String name) => name.contains('ELK-*');

  static Uint8List power(bool on) {
    final value = on ? 1 : 0;
    return Uint8List.fromList([0x7E, 0x04, 0x04, value, 0x00, value, 0xFF, 0x00, 0xEF]);
  }

  static Uint8List color(int r, int g, int b) {
    return Uint8List.fromList([
      0x7E, 0x07, 0x05, 0x03, r & 0xFF, g & 0xFF, b & 0xFF, 0x10, 0xEF,
    ]);
  }

  static Uint8List brightness(int percent) {
    return Uint8List.fromList([
      0x7E, 0x04, 0x01, percent.clamp(0, 100), 0xFF, 0xFF, 0xFF, 0x00, 0xEF,
    ]);
  }

  /// MELK units ignore the ELK brightness padding. Send both forms.
  static Uint8List melkBrightness(int percent) {
    return Uint8List.fromList([
      0x7E, 0x04, 0x01, percent.clamp(0, 100), 0xFF, 0x00, 0xFF, 0x00, 0xEF,
    ]);
  }

  static Uint8List elkBrightness(int percent) {
    return Uint8List.fromList([
      0x7E, 0x00, 0x01, percent.clamp(0, 100), 0xFF, 0xFF, 0x00, 0x00, 0xEF,
    ]);
  }

  static Uint8List speed(int percent) {
    return Uint8List.fromList([
      0x7E, 0x04, 0x02, percent.clamp(0, 100), 0xFF, 0xFF, 0xFF, 0x00, 0xEF,
    ]);
  }

  static Uint8List mode(int modeId) {
    final opcode = modeId >= 0x80 ? modeId : (modeId + 0x80);
    return Uint8List.fromList([0x7E, 0x05, 0x03, opcode & 0xFF, 0x03, 0xFF, 0xFF, 0x00, 0xEF]);
  }

  /// MELK controllers number their effects differently from ELK-BLEDOM.
  static bool isMelkName(String name) => name.trim().toUpperCase().startsWith('MELK');

  static Uint8List melkEffect(int id) {
    return Uint8List.fromList([0x7E, 0x05, 0x03, id & 0xFF, 0x06, 0xFF, 0xFF, 0x00, 0xEF]);
  }

  static Uint8List melkScene(int id) {
    return Uint8List.fromList([0x7E, 0x05, 0x31, id & 0xFF, 0x07, 0xFF, 0xFF, 0x01, 0xEF]);
  }

  static Uint8List prepareWrite(Uint8List frame, String deviceName, {Random? random}) {
    if (!isEncryptedName(deviceName)) return frame;
    if (frame.length != 9) return frame;
    final cmd = frame[2];
    if (cmd != 0x01 && cmd != 0x03 && cmd != 0x04) return frame;
    final swapped = Uint8List.fromList(frame);
    swapped[0] = 0xAA;
    swapped[8] = 0x55;
    return encrypt(swapped, random: random);
  }

  static Uint8List encrypt(Uint8List plaintext, {Random? random, List<int>? fixedRandom}) {
    final rnd = List<int>.filled(12, 0);
    if (fixedRandom != null) {
      for (var i = 0; i < 12; i++) {
        rnd[i] = fixedRandom[i] & 0xFF;
      }
    } else {
      final source = random ?? Random.secure();
      for (var i = 0; i < 12; i++) {
        rnd[i] = source.nextInt(256);
      }
    }

    final out = Uint8List(21);
    for (var i = 0; i < 9; i++) {
      final a = (rnd[i] * 27) & 0xFF;
      final b = (rnd[(i + 3) % 12] + 55) & 0xFF;
      final c = (rnd[(i + 7) % 12] >> 2) & 0xFF;
      final d = (i * 85) & 0xFF;
      final keystream = a ^ b ^ c ^ d;
      out[i] = plaintext[i] ^ keystream;
    }
    for (var i = 0; i < 12; i++) {
      out[9 + i] = rnd[i] ^ _presetKey[i % _presetKey.length];
    }
    return out;
  }
}
