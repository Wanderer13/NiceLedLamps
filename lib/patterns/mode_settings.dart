import '../protocol/lamp_models.dart';
import 'lamp_modes.dart';
import 'software_patterns.dart';

/// What the user changed for one mode. A null field was never changed, so the
/// mode keeps the lamp's current brightness and speed and its usual look.
class ModeSettings {
  const ModeSettings({
    this.brightness,
    this.speed,
    this.colors,
    this.reverse,
    this.density,
    this.style,
    this.step,
  });

  final int? brightness;
  final int? speed;
  final List<RgbColor>? colors;
  final bool? reverse;
  final int? density;

  /// Variant number of an IOTBT effect.
  final int? style;

  /// How a Magic Home lamp moves between the colors.
  final PaletteStep? step;

  ModeSettings copyWith({
    int? brightness,
    int? speed,
    List<RgbColor>? colors,
    bool? reverse,
    int? density,
    int? style,
    PaletteStep? step,
  }) {
    return ModeSettings(
      brightness: brightness ?? this.brightness,
      speed: speed ?? this.speed,
      colors: colors ?? this.colors,
      reverse: reverse ?? this.reverse,
      density: density ?? this.density,
      style: style ?? this.style,
      step: step ?? this.step,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'brightness': ?brightness,
      'speed': ?speed,
      if (colors != null)
        'colors': [
          for (final color in colors!) [color.r, color.g, color.b],
        ],
      'reverse': ?reverse,
      'density': ?density,
      'style': ?style,
      'step': ?step?.name,
    };
  }

  /// Skips values it cannot read, so one bad entry never loses a saved lamp.
  static ModeSettings fromJson(Map<Object?, Object?> json) {
    final reverse = json['reverse'];
    return ModeSettings(
      brightness: _number(json['brightness'], 0, 100),
      speed: _number(json['speed'], 0, 100),
      colors: _colors(json['colors']),
      reverse: reverse is bool ? reverse : null,
      density: _number(json['density'], 1, 100),
      style: _number(json['style'], 0, 255),
      step: PaletteStep.values.asNameMap()[json['step']],
    );
  }

  static int? _number(Object? value, int low, int high) =>
      value is num ? value.toInt().clamp(low, high) : null;

  static List<RgbColor>? _colors(Object? raw) {
    if (raw is! List) return null;
    final colors = <RgbColor>[];
    for (final entry in raw) {
      if (entry is! List || entry.length < 3) continue;
      final channels = [for (final value in entry) _number(value, 0, 255) ?? 0];
      colors.add(RgbColor(channels[0], channels[1], channels[2]));
    }
    return colors.isEmpty ? null : colors;
  }
}

const String _steadyKey = 'steady';

/// The null key is the steady light.
Map<String, Object?> modeSettingsToJson(Map<SoftwarePattern?, ModeSettings> modes) {
  return {
    for (final entry in modes.entries) entry.key?.name ?? _steadyKey: entry.value.toJson(),
  };
}

Map<SoftwarePattern?, ModeSettings> modeSettingsFromJson(Object? raw) {
  if (raw is! Map) return {};
  final names = SoftwarePattern.values.asNameMap();
  final modes = <SoftwarePattern?, ModeSettings>{};
  for (final entry in raw.entries) {
    final value = entry.value;
    final pattern = names[entry.key];
    if (value is! Map || (pattern == null && entry.key != _steadyKey)) continue;
    modes[pattern] = ModeSettings.fromJson(value);
  }
  return modes;
}
