enum LampLink { bluetooth, wifi }

enum ProtocolFamily { elk, triones, magicBlue, magicHome, mrStar, lednet, unknown }

extension ProtocolFamilyLabel on ProtocolFamily {
  String get label {
    switch (this) {
      case ProtocolFamily.elk:
        return 'ELK';
      case ProtocolFamily.triones:
        return 'Triones';
      case ProtocolFamily.magicBlue:
        return 'Magic Blue';
      case ProtocolFamily.magicHome:
        return 'Magic Home';
      case ProtocolFamily.mrStar:
        return 'MR Star';
      case ProtocolFamily.lednet:
        return 'LEDnet';
      case ProtocolFamily.unknown:
        return 'Unknown';
    }
  }
}

class LightMode {
  const LightMode({
    required this.id,
    required this.name,
    required this.category,
  });

  final int id;
  final String name;
  final String category;
}

class ModeCategory {
  const ModeCategory(this.name, this.modes);

  final String name;
  final List<LightMode> modes;
}

class RgbColor {
  const RgbColor(this.r, this.g, this.b);

  final int r;
  final int g;
  final int b;

  String get hex {
    String channel(int value) => value.toRadixString(16).padLeft(2, '0').toUpperCase();
    return '#${channel(r)}${channel(g)}${channel(b)}';
  }

  RgbColor scaled(int brightness) {
    final level = brightness.clamp(0, 100);
    int channel(int value) => ((value * level) / 100).round().clamp(0, 255);
    return RgbColor(channel(r), channel(g), channel(b));
  }

  RgbColor lerp(RgbColor other, double t) {
    final mix = t.clamp(0.0, 1.0);
    int channel(int from, int to) => (from + (to - from) * mix).round().clamp(0, 255);
    return RgbColor(channel(r, other.r), channel(g, other.g), channel(b, other.b));
  }
}
