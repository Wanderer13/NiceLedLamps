enum LampLink { bluetooth, wifi }

enum ProtocolFamily { elk, triones, magicBlue, magicHome, mrStar, lednet, unknown }

enum ColorOrder { rgb, rbg, grb, gbr, brg, bgr }

extension ColorOrderLabel on ColorOrder {
  String get label {
    switch (this) {
      case ColorOrder.rgb:
        return 'RGB';
      case ColorOrder.rbg:
        return 'RBG';
      case ColorOrder.grb:
        return 'GRB';
      case ColorOrder.gbr:
        return 'GBR';
      case ColorOrder.brg:
        return 'BRG';
      case ColorOrder.bgr:
        return 'BGR';
    }
  }

  /// Remap an app RGB color onto the wire order of this strip.
  RgbColor apply(RgbColor color) {
    switch (this) {
      case ColorOrder.rgb:
        return color;
      case ColorOrder.rbg:
        return RgbColor(color.r, color.b, color.g);
      case ColorOrder.grb:
        return RgbColor(color.g, color.r, color.b);
      case ColorOrder.gbr:
        return RgbColor(color.g, color.b, color.r);
      case ColorOrder.brg:
        return RgbColor(color.b, color.r, color.g);
      case ColorOrder.bgr:
        return RgbColor(color.b, color.g, color.r);
    }
  }
}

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
