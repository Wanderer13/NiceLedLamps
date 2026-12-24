import 'dart:math';

import '../protocol/lamp_models.dart';
import '../protocol/lednet_protocol.dart';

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

  bool get usesSegments => this == SoftwarePattern.pace;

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

  int get lampMotion {
    switch (this) {
      case SoftwarePattern.pace:
      case SoftwarePattern.holly:
        return LednetProtocol.paintFlowingWater;
      case SoftwarePattern.tree:
        return LednetProtocol.paintTwinkleFlicker;
      case SoftwarePattern.snow:
        return LednetProtocol.paintTwinkleBreathe;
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
        return LednetProtocol.paintStill;
    }
  }
}

class SoftwarePatternEngine {
  SoftwarePatternEngine(this.pattern, {Random? random}) : _random = random ?? Random();

  final SoftwarePattern pattern;
  final Random _random;
  int _tick = 0;

  static const List<RgbColor> _discoColors = [
    RgbColor(255, 0, 80),
    RgbColor(255, 220, 0),
    RgbColor(0, 220, 255),
    RgbColor(180, 0, 255),
    RgbColor(40, 60, 255),
    RgbColor(0, 255, 90),
  ];

  static const List<RgbColor> _neonColors = [
    RgbColor(255, 20, 147),
    RgbColor(57, 255, 20),
    RgbColor(0, 255, 255),
    RgbColor(255, 255, 0),
    RgbColor(255, 0, 255),
    RgbColor(255, 80, 0),
  ];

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

  static List<RgbColor> paceSegments(
    int count, {
    List<RgbColor>? paceColors,
    int tick = 0,
  }) {
    final size = count.clamp(1, 64);
    final palette = pacePalette(paceColors);
    return [
      for (var i = 0; i < size; i++) palette[(i + tick) % palette.length],
    ];
  }

  static List<RgbColor> paceLedLine(
    int ledCount, {
    List<RgbColor>? paceColors,
  }) {
    final size = ledCount.clamp(1, LednetProtocol.paintMaxLeds);
    final palette = pacePalette(paceColors);
    if (palette.length == 1) {
      return List<RgbColor>.filled(size, palette.first);
    }
    final band = max(1, size ~/ palette.length);
    final blend = min(2, max(1, band ~/ 4));
    return [
      for (var i = 0; i < size; i++) _paceBandColor(palette, i, size, band, blend),
    ];
  }

  static RgbColor _paceBandColor(
    List<RgbColor> palette,
    int index,
    int size,
    int band,
    int blend,
  ) {
    final slot = (index ~/ band).clamp(0, palette.length - 1);
    final next = (slot + 1) % palette.length;
    final bandEnd = min(size, (slot + 1) * band);
    final intoBlend = index - (bandEnd - blend);
    if (intoBlend < 0 || blend <= 0) return palette[slot];
    final t = ((intoBlend + 1) / (blend + 1)).clamp(0.0, 1.0);
    return palette[slot].lerp(palette[next], t);
  }

  static List<RgbColor> lampPicture(
    SoftwarePattern pattern,
    int ledCount, {
    List<RgbColor>? paceColors,
  }) {
    switch (pattern) {
      case SoftwarePattern.pace:
        return paceLedLine(ledCount, paceColors: paceColors);
      case SoftwarePattern.tree:
        return treeLedPicture(ledCount);
      case SoftwarePattern.snow:
        return snowLedPicture(ledCount);
      case SoftwarePattern.holly:
        return hollyLedPicture(ledCount);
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
        return paceLedLine(ledCount, paceColors: paceColors);
    }
  }

  static List<RgbColor> treeLedPicture(int ledCount) {
    final size = ledCount.clamp(1, LednetProtocol.paintMaxLeds);
    return [
      for (var i = 0; i < size; i++)
        if (i % 7 == 0)
          treeRed
        else if (i % 11 == 0)
          treeGold
        else if (i % 13 == 0)
          treeWhite
        else
          treeGreen,
    ];
  }

  static List<RgbColor> snowLedPicture(int ledCount) {
    final size = ledCount.clamp(1, LednetProtocol.paintMaxLeds);
    return [
      for (var i = 0; i < size; i++)
        if (i % 5 == 0)
          snowWhite
        else if (i % 7 == 0)
          snowIce
        else
          snowDim,
    ];
  }

  static List<RgbColor> hollyLedPicture(int ledCount) {
    final size = ledCount.clamp(1, LednetProtocol.paintMaxLeds);
    return [
      for (var i = 0; i < size; i++) (i ~/ 3).isEven ? hollyRed : hollyGreen,
    ];
  }

  static RgbColor paceLampColor({
    required List<RgbColor>? paceColors,
    required int lampIndex,
    required int tick,
  }) {
    final palette = pacePalette(paceColors);
    return palette[(lampIndex + tick) % palette.length];
  }

  static RgbColor paceCycleColor({
    List<RgbColor>? paceColors,
    required int tick,
  }) {
    final palette = pacePalette(paceColors);
    return palette[tick % palette.length];
  }

  static RgbColor hollyLampColor({
    required int lampIndex,
    required int tick,
  }) {
    return hollyColors[(lampIndex + tick) % hollyColors.length];
  }

  RgbColor next(RgbColor base, {List<RgbColor>? paceColors}) {
    _tick++;
    switch (pattern) {
      case SoftwarePattern.rainbow:
        return _hsv((_tick * 4) % 360, 1, 1);
      case SoftwarePattern.breath:
        final wave = (sin(_tick / 8) + 1) / 2;
        return base.scaled((20 + wave * 80).round());
      case SoftwarePattern.strobe:
        return _tick.isEven ? base : const RgbColor(0, 0, 0);
      case SoftwarePattern.candle:
        final flicker = 140 + _random.nextInt(116);
        return RgbColor(flicker, (flicker * 0.45).round(), (flicker * 0.08).round());
      case SoftwarePattern.fade:
        return _hsv((_tick * 2) % 360, 0.85, 1);
      case SoftwarePattern.wave:
        final level = ((sin(_tick / 6) + 1) / 2 * 100).round();
        return _hsv((_tick * 3) % 360, 0.9, 0.25 + level / 140);
      case SoftwarePattern.sparkle:
        if (_random.nextInt(5) == 0) return base;
        return base.scaled(8 + _random.nextInt(28));
      case SoftwarePattern.heartbeat:
        final phase = _tick % 16;
        final level = phase == 1 || phase == 3 ? 100 : (phase == 2 ? 35 : 12);
        return base.scaled(level);
      case SoftwarePattern.chase:
        final shift = (_tick * 18) % 360;
        return _hsv(shift.toDouble(), 1, 1);
      case SoftwarePattern.rush:
        return _hsv((_tick * 18) % 360, 1, 1);
      case SoftwarePattern.disco:
        return _discoColors[(_tick ~/ 2) % _discoColors.length];
      case SoftwarePattern.twinkle:
        if (_random.nextInt(4) == 0) return base;
        return base.scaled(6 + _random.nextInt(18));
      case SoftwarePattern.comet:
        final phase = _tick % 10;
        final hue = ((_tick ~/ 10) * 48) % 360;
        final value = phase == 0 ? 1.0 : (1.0 - phase / 11).clamp(0.08, 1.0);
        return _hsv(hue.toDouble(), 1, value);
      case SoftwarePattern.neon:
        return _neonColors[(_tick ~/ 3) % _neonColors.length];
      case SoftwarePattern.pace:
        return paceCycleColor(paceColors: paceColors, tick: _tick - 1);
      case SoftwarePattern.tree:
        if (_random.nextInt(4) == 0) {
          return treeColors[1 + _random.nextInt(3)];
        }
        return _random.nextBool() ? treeGreen : treeGreen.scaled(35 + _random.nextInt(40));
      case SoftwarePattern.snow:
        if (_random.nextInt(3) == 0) return snowWhite;
        if (_random.nextInt(4) == 0) return snowIce;
        return snowDim.scaled(40 + _random.nextInt(40));
      case SoftwarePattern.holly:
        return hollyColors[_tick % hollyColors.length];
    }
  }

  List<RgbColor> nextSegments(int count, {List<RgbColor>? paceColors}) {
    if (pattern != SoftwarePattern.pace) {
      final color = next(defaultPaceColors.first);
      return List<RgbColor>.filled(count.clamp(1, 64), color);
    }
    _tick++;
    return paceSegments(count, paceColors: paceColors, tick: _tick - 1);
  }

  static RgbColor _hsv(double hue, double saturation, double value) {
    final c = value * saturation;
    final x = c * (1 - (((hue / 60) % 2) - 1).abs());
    final m = value - c;
    late double r;
    late double g;
    late double b;
    if (hue < 60) {
      r = c;
      g = x;
      b = 0;
    } else if (hue < 120) {
      r = x;
      g = c;
      b = 0;
    } else if (hue < 180) {
      r = 0;
      g = c;
      b = x;
    } else if (hue < 240) {
      r = 0;
      g = x;
      b = c;
    } else if (hue < 300) {
      r = x;
      g = 0;
      b = c;
    } else {
      r = c;
      g = 0;
      b = x;
    }
    return RgbColor(
      ((r + m) * 255).round().clamp(0, 255),
      ((g + m) * 255).round().clamp(0, 255),
      ((b + m) * 255).round().clamp(0, 255),
    );
  }
}
