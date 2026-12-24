import 'dart:typed_data';

import 'lamp_models.dart';

class MagicHomeProtocol {
  static const int discoveryPort = 48899;
  static const int controlPort = 5577;
  static const String discoveryProbe = 'HF-A11ASSISTHREAD';

  static const Set<int> nineByteModels = {0x07, 0x25, 0x27, 0x35};

  static bool usesNineByteColor(int model) => nineByteModels.contains(model);

  static const Set<int> addressableModels = {0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6, 0xA7};

  static bool isAddressable(int model) => addressableModels.contains(model);

  static Uint8List customPattern(
    List<RgbColor> colors, {
    required int speed,
    int transition = 0x3B,
  }) {
    final palette = colors.isEmpty
        ? const [RgbColor(255, 160, 40)]
        : colors.take(16).toList();
    final payload = <int>[];
    for (var i = 0; i < palette.length; i++) {
      payload.addAll([
        i == 0 ? 0x51 : 0x00,
        palette[i].r & 0xFF,
        palette[i].g & 0xFF,
        palette[i].b & 0xFF,
      ]);
    }
    for (var i = palette.length; i < 16; i++) {
      payload.addAll(const [0x00, 0x01, 0x02, 0x03]);
    }
    payload.addAll([
      0x00,
      delayFromSpeed(speed),
      transition & 0xFF,
      0xFF,
      0x0F,
    ]);
    return frame(payload);
  }

  static Uint8List requestStripSetting() =>
      Uint8List.fromList([0x63, 0x12, 0x21, 0x36]);

  static int? parsePixelCount(List<int> bytes) {
    for (var i = 0; i + 11 < bytes.length; i++) {
      if (bytes[i] != 0x63) continue;
      final slice = bytes.sublist(i, i + 12);
      if (!checksumOk(slice)) continue;
      final count = ((slice[1] & 0xFF) << 8) | (slice[2] & 0xFF);
      if (count > 0) return count.clamp(1, 1024);
    }
    return null;
  }

  static Uint8List frame(List<int> payload) {
    var sum = 0;
    for (final byte in payload) {
      sum = (sum + byte) & 0xFF;
    }
    return Uint8List.fromList([...payload.map((b) => b & 0xFF), sum]);
  }

  static Uint8List power(bool on) => frame([0x71, on ? 0x23 : 0x24, 0x0F]);

  static Uint8List color({
    required int r,
    required int g,
    required int b,
    int white = 0,
    int warmWhite = 0,
    required bool nineByte,
  }) {
    if (nineByte) {
      return frame([0x31, r & 0xFF, g & 0xFF, b & 0xFF, white & 0xFF, warmWhite & 0xFF, 0xF0, 0x0F]);
    }
    return frame([0x31, r & 0xFF, g & 0xFF, b & 0xFF, white & 0xFF, 0xF0, 0x0F]);
  }

  static Uint8List white(int level, {required bool nineByte}) {
    if (nineByte) {
      return frame([0x31, 0x00, 0x00, 0x00, level.clamp(0, 255), 0x00, 0x0F, 0x0F]);
    }
    return frame([0x31, 0x00, 0x00, 0x00, level.clamp(0, 255), 0x0F, 0x0F]);
  }

  static Uint8List mode(int modeId, int speedPercent) {
    return frame([0x61, modeId & 0xFF, delayFromSpeed(speedPercent), 0x0F]);
  }

  static Uint8List stateQuery() => Uint8List.fromList([0x81, 0x8A, 0x8B, 0x96]);

  static int delayFromSpeed(int speedPercent) {
    final speed = speedPercent.clamp(0, 100);
    return (((100 - speed) * 30) / 100).floor() + 1;
  }

  static bool checksumOk(List<int> bytes) {
    if (bytes.length < 2) return false;
    var sum = 0;
    for (var i = 0; i < bytes.length - 1; i++) {
      sum = (sum + bytes[i]) & 0xFF;
    }
    return sum == bytes.last;
  }

  static MagicHomeState? parseState(List<int> bytes) {
    for (var i = 0; i + 14 <= bytes.length; i++) {
      final slice = bytes.sublist(i, i + 14);
      if (slice[0] != 0x81 || !checksumOk(slice)) continue;
      return MagicHomeState(
        model: slice[1],
        powerOn: slice[2] == 0x23,
        mode: slice[3],
        r: slice[6],
        g: slice[7],
        b: slice[8],
        white: slice[9],
      );
    }
    return null;
  }
}

class MagicHomeState {
  const MagicHomeState({
    required this.model,
    required this.powerOn,
    required this.mode,
    required this.r,
    required this.g,
    required this.b,
    required this.white,
  });

  final int model;
  final bool powerOn;
  final int mode;
  final int r;
  final int g;
  final int b;
  final int white;
}

class MagicHomeDiscovery {
  static MagicHomeDevice? parseReply(String raw, {String? fallbackIp}) {
    final text = raw.trim();
    if (text.isEmpty || text == MagicHomeProtocol.discoveryProbe) return null;
    final parts = text.split(',');
    if (parts.length < 2) return null;
    final ip = _looksLikeIp(parts[0]) ? parts[0].trim() : fallbackIp;
    if (ip == null || !_looksLikeIp(ip)) return null;
    final mac = parts[1].trim();
    if (!_looksLikeMac(mac)) return null;
    final hardware = parts.length > 2 ? parts[2].trim() : '';
    final suffix = mac.length >= 6 ? mac.substring(mac.length - 6) : ip;
    return MagicHomeDevice(
      ip: ip,
      mac: mac,
      hardwareId: hardware,
      name: hardware.isEmpty ? 'Wi-Fi $suffix' : '$hardware $suffix',
    );
  }

  static bool _looksLikeMac(String value) {
    final hex = value.replaceAll(RegExp('[^0-9A-Fa-f]'), '');
    return hex.length >= 6;
  }

  static bool _looksLikeIp(String value) {
    final parts = value.trim().split('.');
    if (parts.length != 4) return false;
    for (final part in parts) {
      final n = int.tryParse(part);
      if (n == null || n < 0 || n > 255) return false;
    }
    return true;
  }
}

class MagicHomeDevice {
  const MagicHomeDevice({
    required this.ip,
    required this.mac,
    required this.hardwareId,
    required this.name,
  });

  final String ip;
  final String mac;
  final String hardwareId;
  final String name;
}
