import '../protocol/lamp_models.dart';

enum SoftwarePattern {
  rainbow,
  breath,
  strobe,
  candle,
  fade,
  wave,
  sparkle,
  heartbeat,
  chase,
  rush,
  disco,
  twinkle,
  comet,
  neon,
  pace,
  tree,
  snow,
  holly,
}

class RhythmCategory {
  const RhythmCategory(this.name, this.patterns);

  final String name;
  final List<SoftwarePattern> patterns;
}

const List<SoftwarePattern> visiblePatterns = [
  SoftwarePattern.rainbow,
  SoftwarePattern.fade,
  SoftwarePattern.wave,
  SoftwarePattern.breath,
  SoftwarePattern.candle,
  SoftwarePattern.strobe,
  SoftwarePattern.sparkle,
  SoftwarePattern.rush,
  SoftwarePattern.disco,
  SoftwarePattern.twinkle,
  SoftwarePattern.comet,
  SoftwarePattern.neon,
  SoftwarePattern.pace,
  SoftwarePattern.tree,
  SoftwarePattern.snow,
  SoftwarePattern.holly,
];

const List<RhythmCategory> phoneRhythmCategories = [
  RhythmCategory('Calm', [
    SoftwarePattern.rainbow,
    SoftwarePattern.fade,
    SoftwarePattern.wave,
    SoftwarePattern.breath,
    SoftwarePattern.candle,
  ]),
  RhythmCategory('Fun', [
    SoftwarePattern.strobe,
    SoftwarePattern.sparkle,
    SoftwarePattern.rush,
    SoftwarePattern.disco,
    SoftwarePattern.twinkle,
    SoftwarePattern.comet,
    SoftwarePattern.neon,
    SoftwarePattern.pace,
    SoftwarePattern.tree,
    SoftwarePattern.snow,
    SoftwarePattern.holly,
  ]),
];

extension SoftwarePatternLabel on SoftwarePattern {
  String get label {
    switch (this) {
      case SoftwarePattern.rainbow:
        return 'Rainbow';
      case SoftwarePattern.breath:
        return 'Breath';
      case SoftwarePattern.strobe:
        return 'Strobe';
      case SoftwarePattern.candle:
        return 'Candle';
      case SoftwarePattern.fade:
        return 'Fade';
      case SoftwarePattern.wave:
        return 'Wave';
      case SoftwarePattern.sparkle:
        return 'Sparkle';
      case SoftwarePattern.heartbeat:
        return 'Heartbeat';
      case SoftwarePattern.chase:
        return 'Chase';
      case SoftwarePattern.rush:
        return 'Rush';
      case SoftwarePattern.disco:
        return 'Disco';
      case SoftwarePattern.twinkle:
        return 'Twinkle';
      case SoftwarePattern.comet:
        return 'Comet';
      case SoftwarePattern.neon:
        return 'Neon';
      case SoftwarePattern.pace:
        return 'Pace';
      case SoftwarePattern.tree:
        return 'Tree';
      case SoftwarePattern.snow:
        return 'Snow';
      case SoftwarePattern.holly:
        return 'Holly';
    }
  }

  bool get needsColor {
    switch (this) {
      case SoftwarePattern.breath:
      case SoftwarePattern.strobe:
      case SoftwarePattern.sparkle:
      case SoftwarePattern.heartbeat:
      case SoftwarePattern.twinkle:
      case SoftwarePattern.pace:
        return true;
      case SoftwarePattern.rainbow:
      case SoftwarePattern.candle:
      case SoftwarePattern.fade:
      case SoftwarePattern.wave:
      case SoftwarePattern.chase:
      case SoftwarePattern.rush:
      case SoftwarePattern.disco:
      case SoftwarePattern.comet:
      case SoftwarePattern.neon:
      case SoftwarePattern.tree:
      case SoftwarePattern.snow:
      case SoftwarePattern.holly:
        return false;
    }
  }

  bool get usesLampPaint {
    switch (this) {
      case SoftwarePattern.pace:
      case SoftwarePattern.tree:
      case SoftwarePattern.snow:
      case SoftwarePattern.holly:
        return true;
      case SoftwarePattern.rainbow:
      case SoftwarePattern.breath:
      case SoftwarePattern.strobe:
      case SoftwarePattern.candle:
      case SoftwarePattern.fade:
      case SoftwarePattern.wave:
      case SoftwarePattern.sparkle:
      case SoftwarePattern.heartbeat:
      case SoftwarePattern.chase:
      case SoftwarePattern.rush:
      case SoftwarePattern.disco:
      case SoftwarePattern.twinkle:
      case SoftwarePattern.comet:
      case SoftwarePattern.neon:
        return false;
    }
  }
}

class SoftwarePatternEngine {
  static const RgbColor treeGreen = RgbColor(0, 140, 28);
  static const RgbColor treeRed = RgbColor(220, 16, 24);
  static const RgbColor treeGold = RgbColor(255, 196, 40);
  static const RgbColor treeWhite = RgbColor(255, 236, 200);
  static const RgbColor snowDim = RgbColor(96, 128, 168);
  static const RgbColor snowWhite = RgbColor(230, 240, 255);
  static const RgbColor snowIce = RgbColor(120, 190, 255);
  static const RgbColor hollyRed = RgbColor(220, 16, 24);
  static const RgbColor hollyGreen = RgbColor(0, 150, 36);

  static const List<RgbColor> treeColors = [treeGreen, treeRed, treeGold, treeWhite];
  static const List<RgbColor> snowColors = [snowDim, snowWhite, snowIce];
  static const List<RgbColor> hollyColors = [hollyRed, hollyGreen];

  static const int minPaceColors = 2;
  static const int maxPaceColors = 12;

  static const List<RgbColor> defaultPaceColors = [
    RgbColor(0, 255, 0),
    RgbColor(255, 255, 0),
    RgbColor(255, 120, 0),
    RgbColor(255, 0, 0),
    RgbColor(180, 0, 255),
    RgbColor(40, 60, 255),
  ];

  static List<RgbColor> pacePalette(List<RgbColor>? colors) {
    if (colors == null || colors.isEmpty) return defaultPaceColors;
    return colors;
  }
}
