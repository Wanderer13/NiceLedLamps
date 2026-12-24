import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../patterns/mode_settings.dart';
import '../patterns/software_patterns.dart';
import '../protocol/lamp_models.dart';

class SavedLamp {
  const SavedLamp({
    required this.id,
    required this.name,
    required this.link,
    required this.family,
    required this.color,
    required this.brightness,
    required this.white,
    required this.speed,
    required this.powerOn,
    this.ip,
    this.modeId,
    this.pattern,
    this.paceColors = SoftwarePatternEngine.defaultPaceColors,
    this.colorOrder = ColorOrder.rgb,
    this.ledCountOverride,
    this.modes = const {},
    this.ownModeId,
  });

  final String id;
  final String name;
  final LampLink link;
  final ProtocolFamily family;
  final String? ip;
  final RgbColor color;
  final int brightness;
  final int white;
  final int speed;
  final bool powerOn;
  final int? modeId;
  final SoftwarePattern? pattern;
  final List<RgbColor> paceColors;
  final ColorOrder colorOrder;
  final int? ledCountOverride;

  /// Settings kept for each mode. The null key is the steady light.
  final Map<SoftwarePattern?, ModeSettings> modes;

  /// The mode made in the app that was playing.
  final String? ownModeId;

  Map<String, Object?> toJson() {
    return {
      'id': id,
      'name': name,
      'link': link.name,
      'family': family.name,
      'ip': ip,
      'color': [color.r, color.g, color.b],
      'brightness': brightness,
      'white': white,
      'speed': speed,
      'powerOn': powerOn,
      'modeId': modeId,
      'pattern': pattern?.name,
      'paceColors': [
        for (final color in paceColors) [color.r, color.g, color.b],
      ],
      'colorOrder': colorOrder.name,
      'ledCountOverride': ledCountOverride,
      'modes': modeSettingsToJson(modes),
      'ownModeId': ownModeId,
    };
  }

  static SavedLamp? fromJson(Map<String, Object?> json) {
    final id = json['id'] as String?;
    final name = json['name'] as String?;
    if (id == null || id.isEmpty || name == null) return null;
    final color = json['color'];
    final channels = color is List ? color : const [255, 160, 40];
    return SavedLamp(
      id: id,
      name: name,
      link: _enumByName(LampLink.values, json['link'] as String?) ?? LampLink.bluetooth,
      family:
          _enumByName(ProtocolFamily.values, json['family'] as String?) ??
          ProtocolFamily.unknown,
      ip: json['ip'] as String?,
      color: RgbColor(
        _channel(channels, 0, 255),
        _channel(channels, 1, 160),
        _channel(channels, 2, 40),
      ),
      brightness: (json['brightness'] as num?)?.toInt() ?? 100,
      white: (json['white'] as num?)?.toInt() ?? 0,
      speed: (json['speed'] as num?)?.toInt() ?? 60,
      powerOn: json['powerOn'] as bool? ?? true,
      modeId: (json['modeId'] as num?)?.toInt(),
      pattern: _enumByName(SoftwarePattern.values, json['pattern'] as String?),
      paceColors: _paceColors(json['paceColors']),
      colorOrder:
          _enumByName(ColorOrder.values, json['colorOrder'] as String?) ??
          ColorOrder.rgb,
      ledCountOverride: (json['ledCountOverride'] as num?)?.toInt(),
      modes: modeSettingsFromJson(json['modes']),
      ownModeId: json['ownModeId'] as String?,
    );
  }
}

abstract class LampStore {
  Future<List<SavedLamp>> load();
  Future<void> save(List<SavedLamp> lamps);
}

class MemoryLampStore implements LampStore {
  List<SavedLamp> lamps = const [];

  @override
  Future<List<SavedLamp>> load() async => List<SavedLamp>.from(lamps);

  @override
  Future<void> save(List<SavedLamp> lamps) async {
    this.lamps = List<SavedLamp>.from(lamps);
  }
}

class PrefsLampStore implements LampStore {
  static const _key = 'remembered_lamps';

  @override
  Future<List<SavedLamp>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final item in decoded)
          if (item is Map)
            SavedLamp.fromJson(item.cast<String, Object?>()),
      ].whereType<SavedLamp>().toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> save(List<SavedLamp> lamps) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode([for (final lamp in lamps) lamp.toJson()]),
      );
    } catch (_) {
      // Persistence is best-effort. Control still works for this session.
    }
  }
}

T? _enumByName<T extends Enum>(List<T> values, String? name) {
  if (name == null) return null;
  for (final value in values) {
    if (value.name == name) return value;
  }
  return null;
}

int _channel(List<dynamic> channels, int index, int fallback) {
  if (index >= channels.length) return fallback;
  final value = channels[index];
  if (value is num) return value.toInt().clamp(0, 255);
  return fallback;
}

List<RgbColor> _paceColors(Object? raw) {
  if (raw is! List || raw.isEmpty) {
    return List<RgbColor>.from(SoftwarePatternEngine.defaultPaceColors);
  }
  final colors = <RgbColor>[];
  for (final entry in raw) {
    if (entry is! List) continue;
    colors.add(
      RgbColor(
        _channel(entry, 0, 0),
        _channel(entry, 1, 0),
        _channel(entry, 2, 0),
      ),
    );
  }
  if (colors.isEmpty) {
    return List<RgbColor>.from(SoftwarePatternEngine.defaultPaceColors);
  }
  return colors;
}
