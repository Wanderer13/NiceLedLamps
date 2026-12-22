import 'dart:math';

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
}

class RhythmCategory {
  const RhythmCategory(this.name, this.patterns);

  final String name;
  final List<SoftwarePattern> patterns;
}

const List<RhythmCategory> phoneRhythmCategories = [
  RhythmCategory('Flow', [
    SoftwarePattern.rainbow,
    SoftwarePattern.fade,
    SoftwarePattern.wave,
    SoftwarePattern.chase,
  ]),
  RhythmCategory('Pulse', [
    SoftwarePattern.breath,
    SoftwarePattern.heartbeat,
    SoftwarePattern.candle,
  ]),
  RhythmCategory('Flash', [
    SoftwarePattern.strobe,
    SoftwarePattern.sparkle,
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
    }
  }

  bool get needsColor {
    switch (this) {
      case SoftwarePattern.breath:
      case SoftwarePattern.strobe:
      case SoftwarePattern.sparkle:
      case SoftwarePattern.heartbeat:
        return true;
      case SoftwarePattern.rainbow:
      case SoftwarePattern.candle:
      case SoftwarePattern.fade:
      case SoftwarePattern.wave:
      case SoftwarePattern.chase:
        return false;
    }
  }
}

class SoftwarePatternEngine {
  SoftwarePatternEngine(this.pattern, {Random? random}) : _random = random ?? Random();

  final SoftwarePattern pattern;
  final Random _random;
  int _tick = 0;

  RgbColor next(RgbColor base) {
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
    }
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
