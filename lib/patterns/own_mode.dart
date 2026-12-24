import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../protocol/lamp_models.dart';
import '../protocol/lednet_protocol.dart';
import 'lamp_modes.dart';
import 'mode_settings.dart';
import 'software_patterns.dart';

/// How a picture painted on single LEDs moves. The lamp runs it by itself.
enum LedMotion {
  still('Still', LednetProtocol.paintStill),
  run('Run', LednetProtocol.paintFlowingWater),
  twinkle('Twinkle', LednetProtocol.paintTwinkleFlicker),
  breathe('Breathe', LednetProtocol.paintTwinkleBreathe);

  const LedMotion(this.label, this.code);

  final String label;
  final int code;
}

/// A mode made in the app.
///
/// It either plays the animation of [base] on the whole garland, or, when
/// [cells] is set, shows a picture made of single LEDs or groups of LEDs.
class OwnMode {
  const OwnMode({
    required this.id,
    required this.name,
    this.base = SoftwarePattern.fade,
    this.settings = const ModeSettings(),
    this.cells,
    this.groupSize = 1,
    this.motion = LedMotion.still,
  });

  /// A cell that stays dark.
  static const int dark = -1;
  static const int maxGroupSize = 50;

  final String id;
  final String name;
  final SoftwarePattern base;

  /// Brightness, speed, colors, and the options of the animation.
  final ModeSettings settings;

  /// For each group of LEDs, an index into the colors, or [dark].
  final List<int>? cells;
  final int groupSize;
  final LedMotion motion;

  bool get isPicture => cells != null;

  List<RgbColor> get colors => settings.colors ?? const [];

  OwnMode withSettings(ModeSettings next) => OwnMode(
    id: id,
    name: name,
    base: base,
    settings: next,
    cells: cells,
    groupSize: groupSize,
    motion: motion,
  );

  /// Whether this lamp can play the mode the way it was made.
  bool fits(ProtocolFamily family, {bool melk = false}) {
    if (isPicture) return lampPaintsLeds(family);
    final used = settings.colors?.length ?? 0;
    return used == 0 || used <= maxOwnColors(family, base, melk: melk);
  }

  /// One color per LED. A picture shorter than the garland repeats along it.
  List<RgbColor> picture(int ledCount) {
    final cells = this.cells;
    if (cells == null || cells.isEmpty) return const [];
    return [
      for (var led = 0; led < ledCount; led++)
        _colorOf(cells[(led ~/ groupSize) % cells.length]),
    ];
  }

  RgbColor _colorOf(int cell) =>
      cell >= 0 && cell < colors.length ? colors[cell] : const RgbColor(0, 0, 0);

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'base': base.name,
    'settings': settings.toJson(),
    'cells': ?cells,
    'groupSize': groupSize,
    'motion': motion.name,
  };

  static OwnMode? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final name = raw['name'];
    if (id is! String || id.isEmpty || name is! String) return null;
    final settings = raw['settings'];
    final cells = raw['cells'];
    final size = raw['groupSize'];
    return OwnMode(
      id: id,
      name: name,
      base: SoftwarePattern.values.asNameMap()[raw['base']] ?? SoftwarePattern.fade,
      settings: settings is Map ? ModeSettings.fromJson(settings) : const ModeSettings(),
      cells: cells is List && cells.isNotEmpty
          ? [for (final cell in cells) cell is num ? cell.toInt() : dark]
          : null,
      groupSize: size is num ? size.toInt().clamp(1, maxGroupSize) : 1,
      motion: LedMotion.values.asNameMap()[raw['motion']] ?? LedMotion.still,
    );
  }
}

/// Only the IOTBT segment family takes a color for each LED.
bool lampPaintsLeds(ProtocolFamily family) => family == ProtocolFamily.lednet;

/// How many colors an own mode can choose. MR Star only counts the colors of
/// Pace and never shows them, so nothing is offered there.
int maxOwnColors(ProtocolFamily family, SoftwarePattern base, {bool melk = false}) =>
    family == ProtocolFamily.mrStar ? 0 : maxModeColors(family, base, melk: melk);

/// Own modes are kept apart from the garlands, so releasing a garland does not
/// delete them.
abstract class OwnModeStore {
  Future<List<OwnMode>> load();
  Future<void> save(List<OwnMode> modes);
}

class MemoryOwnModeStore implements OwnModeStore {
  String raw = '[]';

  @override
  Future<List<OwnMode>> load() async => _decode(raw);

  @override
  Future<void> save(List<OwnMode> modes) async => raw = jsonEncode(modes);
}

class PrefsOwnModeStore implements OwnModeStore {
  static const _key = 'own_modes';

  @override
  Future<List<OwnMode>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return _decode(prefs.getString(_key) ?? '[]');
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> save(List<OwnMode> modes) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(modes));
    } catch (_) {
      // Persistence is best-effort. The modes still work for this session.
    }
  }
}

List<OwnMode> _decode(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is! List) return const [];
  return decoded.map(OwnMode.fromJson).nonNulls.toList();
}
