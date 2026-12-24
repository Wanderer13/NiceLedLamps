import '../protocol/lamp_models.dart';
import 'software_patterns.dart';

/// How each app mode is played by the lamp's own firmware.
///
/// The phone sends the effect once and the lamp animates it. Nothing here is
/// streamed from the phone, so a mode cannot flicker with the Bluetooth link.

/// An effect of the IOTBT segment family. The lamp takes any palette.
class SegmentEffect {
  const SegmentEffect(this.performMode, {this.otherMode = 0, required this.palette});

  final int performMode;
  final int otherMode;
  final List<RgbColor> palette;
}

/// A numbered effect of a MELK controller. Scenes use a separate number range.
class MelkEffect {
  const MelkEffect(this.id, {this.scene = false});

  final int id;
  final bool scene;
}

/// How a Magic Home lamp moves between the colors of a custom pattern.
enum PaletteStep {
  gradual(0x3A),
  jump(0x3B),
  strobe(0x3C);

  const PaletteStep(this.code);

  final int code;
}

class PaletteEffect {
  const PaletteEffect(this.step, this.palette);

  final PaletteStep step;
  final List<RgbColor> palette;
}

const RgbColor _black = RgbColor(0, 0, 0);

const List<RgbColor> _rainbow = [
  RgbColor(255, 0, 0),
  RgbColor(255, 120, 0),
  RgbColor(255, 255, 0),
  RgbColor(0, 255, 0),
  RgbColor(0, 255, 255),
  RgbColor(0, 0, 255),
  RgbColor(180, 0, 255),
];

const List<RgbColor> _candle = [
  RgbColor(255, 120, 20),
  RgbColor(255, 90, 10),
  RgbColor(255, 160, 50),
];

const List<RgbColor> _disco = [
  RgbColor(255, 0, 80),
  RgbColor(255, 220, 0),
  RgbColor(0, 220, 255),
  RgbColor(180, 0, 255),
  RgbColor(40, 60, 255),
  RgbColor(0, 255, 90),
];

const List<RgbColor> _neon = [
  RgbColor(255, 20, 147),
  RgbColor(57, 255, 20),
  RgbColor(0, 255, 255),
  RgbColor(255, 255, 0),
  RgbColor(255, 0, 255),
  RgbColor(255, 80, 0),
];

const List<RgbColor> _hollyBlocks = [
  SoftwarePatternEngine.hollyRed,
  SoftwarePatternEngine.hollyRed,
  SoftwarePatternEngine.hollyRed,
  SoftwarePatternEngine.hollyGreen,
  SoftwarePatternEngine.hollyGreen,
  SoftwarePatternEngine.hollyGreen,
];

/// Whether the chosen color changes how this lamp plays the mode.
bool lampUsesColor(ProtocolFamily family, SoftwarePattern pattern, {bool melk = false}) {
  if (!pattern.needsColor) return false;
  if (melk) return false;
  if (pattern != SoftwarePattern.pace) return family != ProtocolFamily.mrStar;
  return family == ProtocolFamily.lednet ||
      family == ProtocolFamily.magicHome ||
      family == ProtocolFamily.mrStar;
}

SegmentEffect segmentEffectFor(
  SoftwarePattern pattern, {
  required RgbColor color,
  required List<RgbColor> paceColors,
}) {
  switch (pattern) {
    case SoftwarePattern.pace:
      return SegmentEffect(7, palette: SoftwarePatternEngine.pacePalette(paceColors));
    case SoftwarePattern.holly:
      return const SegmentEffect(7, palette: _hollyBlocks);
    case SoftwarePattern.rainbow:
      return const SegmentEffect(3, palette: _rainbow);
    case SoftwarePattern.wave:
      return const SegmentEffect(1, palette: _rainbow);
    case SoftwarePattern.fade:
      return const SegmentEffect(8, palette: _rainbow);
    case SoftwarePattern.rush:
    case SoftwarePattern.chase:
      return const SegmentEffect(6, palette: _rainbow);
    case SoftwarePattern.breath:
    case SoftwarePattern.heartbeat:
      return SegmentEffect(9, palette: [color]);
    case SoftwarePattern.strobe:
      return SegmentEffect(11, palette: [color]);
    case SoftwarePattern.sparkle:
      return SegmentEffect(12, otherMode: 1, palette: [color]);
    case SoftwarePattern.twinkle:
      return SegmentEffect(13, otherMode: 2, palette: [color]);
    case SoftwarePattern.candle:
      return const SegmentEffect(13, palette: _candle);
    case SoftwarePattern.disco:
      return const SegmentEffect(10, palette: _disco);
    case SoftwarePattern.neon:
      return const SegmentEffect(5, palette: _neon);
    case SoftwarePattern.comet:
      return const SegmentEffect(17, otherMode: 1, palette: _rainbow);
    case SoftwarePattern.tree:
      return const SegmentEffect(12, palette: SoftwarePatternEngine.treeColors);
    case SoftwarePattern.snow:
      return const SegmentEffect(13, otherMode: 2, palette: SoftwarePatternEngine.snowColors);
  }
}

MelkEffect melkEffectFor(SoftwarePattern pattern) {
  switch (pattern) {
    case SoftwarePattern.pace:
      return const MelkEffect(103); // 7-color running
    case SoftwarePattern.rainbow:
      return const MelkEffect(3); // 7-color trans
    case SoftwarePattern.fade:
      return const MelkEffect(199); // 7-color gradual
    case SoftwarePattern.wave:
      return const MelkEffect(83); // 7-color wave
    case SoftwarePattern.rush:
    case SoftwarePattern.chase:
      return const MelkEffect(77); // 7-color race
    case SoftwarePattern.strobe:
      return const MelkEffect(196); // 7-color strobe
    case SoftwarePattern.comet:
      return const MelkEffect(23); // 7-color tail
    case SoftwarePattern.neon:
      return const MelkEffect(212); // 7-color energy
    case SoftwarePattern.holly:
      return const MelkEffect(169); // green dot in red, running
    case SoftwarePattern.breath:
    case SoftwarePattern.heartbeat:
      return const MelkEffect(21, scene: true); // Gentle
    case SoftwarePattern.candle:
      return const MelkEffect(4, scene: true); // Candlelight
    case SoftwarePattern.sparkle:
      return const MelkEffect(8, scene: true); // Starry sky
    case SoftwarePattern.disco:
      return const MelkEffect(10, scene: true); // Disco
    case SoftwarePattern.twinkle:
      return const MelkEffect(20, scene: true); // Dazzle
    case SoftwarePattern.tree:
      return const MelkEffect(13, scene: true); // Christmas
    case SoftwarePattern.snow:
      return const MelkEffect(23, scene: true); // Snow
  }
}

/// Effect numbers of plain ELK-BLEDOM controllers, which light as one piece.
int elkModeFor(SoftwarePattern pattern, RgbColor color) {
  return _wholeStripMode(pattern, color, const _WholeStripModes(
    jumpThree: 0x87,
    jumpSeven: 0x88,
    fadeThree: 0x89,
    fadeSeven: 0x8A,
    breathRed: 0x8B,
    fadeRedGreen: 0x92,
    strobeSeven: 0x95,
    strobeRed: 0x96,
  ));
}

/// Effect numbers shared by Triones, Magic Blue and Magic Home.
int zenggeModeFor(SoftwarePattern pattern, RgbColor color) {
  return _wholeStripMode(pattern, color, const _WholeStripModes(
    jumpThree: 0x38,
    jumpSeven: 0x38,
    fadeThree: 0x25,
    fadeSeven: 0x25,
    breathRed: 0x26,
    fadeRedGreen: 0x2D,
    strobeSeven: 0x30,
    strobeRed: 0x31,
  ));
}

class _WholeStripModes {
  const _WholeStripModes({
    required this.jumpThree,
    required this.jumpSeven,
    required this.fadeThree,
    required this.fadeSeven,
    required this.breathRed,
    required this.fadeRedGreen,
    required this.strobeSeven,
    required this.strobeRed,
  });

  final int jumpThree;
  final int jumpSeven;
  final int fadeThree;
  final int fadeSeven;

  /// First of seven: red, green, blue, yellow, cyan, purple, white.
  final int breathRed;
  final int fadeRedGreen;
  final int strobeSeven;

  /// First of seven, in the same color order as [breathRed].
  final int strobeRed;
}

int _wholeStripMode(SoftwarePattern pattern, RgbColor color, _WholeStripModes modes) {
  switch (pattern) {
    case SoftwarePattern.pace:
    case SoftwarePattern.rush:
    case SoftwarePattern.chase:
    case SoftwarePattern.disco:
      return modes.jumpSeven;
    case SoftwarePattern.neon:
      return modes.jumpThree;
    case SoftwarePattern.rainbow:
    case SoftwarePattern.wave:
      return modes.fadeSeven;
    case SoftwarePattern.fade:
      return modes.fadeThree;
    case SoftwarePattern.breath:
    case SoftwarePattern.heartbeat:
      return modes.breathRed + nearestLampColor(color);
    case SoftwarePattern.strobe:
    case SoftwarePattern.sparkle:
    case SoftwarePattern.twinkle:
      return modes.strobeRed + nearestLampColor(color);
    case SoftwarePattern.comet:
      return modes.strobeSeven;
    case SoftwarePattern.candle:
      return modes.breathRed + 3;
    case SoftwarePattern.snow:
      return modes.breathRed + 6;
    case SoftwarePattern.tree:
    case SoftwarePattern.holly:
      return modes.fadeRedGreen;
  }
}

/// Index of the closest built-in color: red, green, blue, yellow, cyan, purple, white.
int nearestLampColor(RgbColor color) {
  const choices = [
    RgbColor(255, 0, 0),
    RgbColor(0, 255, 0),
    RgbColor(0, 0, 255),
    RgbColor(255, 255, 0),
    RgbColor(0, 255, 255),
    RgbColor(255, 0, 255),
    RgbColor(255, 255, 255),
  ];
  var best = 0;
  var bestDistance = 1 << 30;
  for (var i = 0; i < choices.length; i++) {
    final dr = choices[i].r - color.r;
    final dg = choices[i].g - color.g;
    final db = choices[i].b - color.b;
    final distance = dr * dr + dg * dg + db * db;
    if (distance < bestDistance) {
      best = i;
      bestDistance = distance;
    }
  }
  return best;
}

/// Modes a Magic Home lamp plays from a stored palette. Null means a numbered mode.
PaletteEffect? paletteEffectFor(
  SoftwarePattern pattern, {
  required RgbColor color,
  required List<RgbColor> paceColors,
}) {
  switch (pattern) {
    case SoftwarePattern.pace:
      return PaletteEffect(PaletteStep.jump, SoftwarePatternEngine.pacePalette(paceColors));
    case SoftwarePattern.breath:
    case SoftwarePattern.heartbeat:
      return PaletteEffect(PaletteStep.gradual, [color, color.scaled(10)]);
    case SoftwarePattern.strobe:
    case SoftwarePattern.sparkle:
    case SoftwarePattern.twinkle:
      return PaletteEffect(PaletteStep.jump, [color, _black]);
    case SoftwarePattern.candle:
      return const PaletteEffect(PaletteStep.gradual, _candle);
    case SoftwarePattern.disco:
      return const PaletteEffect(PaletteStep.jump, _disco);
    case SoftwarePattern.neon:
      return const PaletteEffect(PaletteStep.gradual, _neon);
    case SoftwarePattern.tree:
      return const PaletteEffect(PaletteStep.gradual, SoftwarePatternEngine.treeColors);
    case SoftwarePattern.snow:
      return const PaletteEffect(PaletteStep.gradual, SoftwarePatternEngine.snowColors);
    case SoftwarePattern.holly:
      return const PaletteEffect(PaletteStep.jump, SoftwarePatternEngine.hollyColors);
    case SoftwarePattern.rainbow:
    case SoftwarePattern.fade:
    case SoftwarePattern.wave:
    case SoftwarePattern.rush:
    case SoftwarePattern.chase:
    case SoftwarePattern.comet:
      return null;
  }
}

int mrStarModeFor(SoftwarePattern pattern, {required int paceMode}) {
  switch (pattern) {
    case SoftwarePattern.pace:
      return paceMode;
    case SoftwarePattern.rainbow:
      return 2;
    case SoftwarePattern.fade:
    case SoftwarePattern.breath:
    case SoftwarePattern.heartbeat:
    case SoftwarePattern.candle:
    case SoftwarePattern.snow:
      return 10;
    case SoftwarePattern.wave:
    case SoftwarePattern.neon:
      return 55;
    case SoftwarePattern.rush:
    case SoftwarePattern.chase:
    case SoftwarePattern.comet:
    case SoftwarePattern.holly:
      return 91;
    case SoftwarePattern.disco:
    case SoftwarePattern.tree:
      return 4;
    case SoftwarePattern.strobe:
    case SoftwarePattern.sparkle:
    case SoftwarePattern.twinkle:
      return 7;
  }
}
