import 'ir_protocol.dart';

enum IrGroup {
  power('Power'),
  brightness('Brightness'),
  colors('Colors'),
  modes('Modes'),
  speed('Speed'),
  timers('Timers'),
  other('Other');

  const IrGroup(this.label);

  final String label;
}

class IrButton {
  IrButton(this.name, this.code);

  factory IrButton.fromJson(Map<String, Object?> json) =>
      IrButton(json['name']! as String, IrCode.parse(json['code']! as String));

  final String name;
  final IrCode code;

  late final IrGroup group = irGroupFor(name);

  /// Swatch color as 0xRRGGBB, when the name is a color.
  late final int? swatch = group == IrGroup.colors ? irSwatchFor(name) : null;

  /// Brightness and speed are stepped, so holding the button repeats it.
  bool get repeats => group == IrGroup.brightness || group == IrGroup.speed;

  Map<String, Object?> toJson() => {'name': name, 'code': code.id};
}

/// A set of buttons shared by one or more products.
class IrRemote {
  IrRemote({required this.id, required this.names, required this.buttons});

  factory IrRemote.fromJson(Map<String, Object?> json) => IrRemote(
    id: json['id']! as String,
    names: (json['names']! as List).cast<String>(),
    buttons: irButtonsFromJson(json['buttons']),
  );

  final String id;
  final List<String> names;
  final List<IrButton> buttons;

  String get name => names.first;

  late final Set<IrCode> codes = {for (final button in buttons) button.code};

  bool matches(String query) {
    final words = query.toLowerCase().split(RegExp(r'\s+'));
    final text = names.join(' ').toLowerCase();
    return words.every(text.contains);
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'names': names,
    'buttons': [for (final button in buttons) button.toJson()],
  };
}

/// Reads buttons and leaves out entries that cannot be used.
List<IrButton> irButtonsFromJson(Object? raw) {
  if (raw is! List) return [];
  final buttons = <IrButton>[];
  for (final item in raw) {
    if (item is! Map) continue;
    try {
      buttons.add(IrButton.fromJson(item.cast<String, Object?>()));
    } catch (_) {
      // One damaged button should not lose the rest of the remote.
    }
  }
  return buttons;
}

/// The result of reading a Flipper `.ir` file.
class IrFile {
  const IrFile(this.buttons, this.skipped);

  final List<IrButton> buttons;

  /// Names of buttons that use a protocol this app cannot send.
  final List<String> skipped;
}

IrFile parseIrFile(String text) {
  final buttons = <IrButton>[];
  final skipped = <String>[];
  final fields = <String, String>{};

  void finish() {
    final name = fields['name'];
    if (name != null) {
      IrCode? code;
      try {
        code = _codeFrom(fields);
      } catch (_) {
        code = null;
      }
      if (code == null) {
        skipped.add(irTidyName(name));
      } else {
        buttons.add(IrButton(irTidyName(name), code));
      }
    }
    fields.clear();
  }

  for (final raw in text.split(RegExp(r'\r?\n'))) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final split = line.indexOf(':');
    if (split < 0) continue;
    final key = line.substring(0, split).trim().toLowerCase();
    if (key == 'name') finish();
    fields[key] = line.substring(split + 1).trim();
  }
  finish();
  return IrFile(buttons, skipped);
}

IrCode? _codeFrom(Map<String, String> fields) {
  if (fields['type'] == 'raw') {
    final data = [
      for (final value in fields['data']!.split(RegExp(r'\s+'))) int.parse(value),
    ];
    return IrCode.decodeNec(data) ?? IrCode.raw(int.parse(fields['frequency']!), data);
  }
  int value(String key) {
    final bytes = fields[key]!.split(RegExp(r'\s+'));
    var result = 0;
    for (var i = 0; i < bytes.length; i++) {
      result |= int.parse(bytes[i], radix: 16) << (8 * i);
    }
    return result;
  }

  return switch (fields['protocol']?.toUpperCase()) {
    'NEC' => IrCode.nec(value('address'), value('command')),
    'NECEXT' => IrCode.necExt(value('address'), value('command')),
    'SAMSUNG32' => IrCode.samsung(value('address'), value('command')),
    'RC5' || 'RC5X' => IrCode.rc5(value('address'), value('command')),
    _ => null,
  };
}

/// Turns names such as `Power_on` and `OrangeRed` into plain labels.
String irTidyName(String name) {
  final spaced = name
      .replaceAll('_', ' ')
      .replaceAllMapped(RegExp('([a-z])([A-Z])'), (match) => '${match[1]} ${match[2]}')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (spaced.isEmpty) return 'Button';
  return spaced[0].toUpperCase() + spaced.substring(1);
}

final RegExp _timerWords = RegExp(r'timer|sleep|\b\d+ ?(h|hours?|m|mins?|minutes?)\b');
final RegExp _modeWords = RegExp(
  r'flash|strobe|fade|smooth|jump|blink|twinkle|flicker|wave|chas|breath|glow|glo\b|'
  r'sequen|combin|rainbow|steady|auto|mode|diy|music|sound|candle|meteor|rotate|cozy|'
  r'fresh|romantic|scene|party',
);
final RegExp _brightnessWords = RegExp(r'bright|\bdim|darker|\bbri\b|\d ?%|^b ?[+-]$');
final RegExp _speedWords = RegExp(r'speed|quick|\bslow|\bfast|^s ?[+-]$');
final RegExp _powerWords = RegExp(r'^(power|on|off|on ?/ ?off|power (on|off)|turn (on|off))$');

/// Which part of the remote a button belongs to, judged by its name.
IrGroup irGroupFor(String name) {
  final text = irTidyName(name).toLowerCase();
  if (_powerWords.hasMatch(text)) return IrGroup.power;
  if (_timerWords.hasMatch(text)) return IrGroup.timers;
  if (_brightnessWords.hasMatch(text)) return IrGroup.brightness;
  if (_modeWords.hasMatch(text)) return IrGroup.modes;
  if (_speedWords.hasMatch(text)) return IrGroup.speed;
  if (irSwatchFor(name) != null) return IrGroup.colors;
  return IrGroup.other;
}

/// Longer names come first, so `orange red` is not taken for `orange`.
const Map<String, int> _swatches = {
  'coldest white': 0xE0ECFF,
  'warmest white': 0xFFAA69,
  'natural white': 0xFFE9D0,
  'cold white': 0xEAF2FF,
  'cool white': 0xEAF2FF,
  'warm white': 0xFFC58A,
  'natural light': 0xFFE9D0,
  'cool light': 0xEAF2FF,
  'warm light': 0xFFC58A,
  'orange red': 0xFF4500,
  'red orange': 0xFF4500,
  'dark orange': 0xFF6A00,
  'light orange': 0xFFB347,
  'spring green': 0x00FF78,
  'light green': 0x70FF70,
  'lime green': 0x60E020,
  'dark green': 0x008A20,
  'sea green': 0x20B060,
  'light blue': 0x60B0FF,
  'royal blue': 0x4169E1,
  'navy blue': 0x1020A0,
  'dark blue': 0x0010B0,
  'deep blue': 0x0000FF,
  'ice blue': 0xA0E8FF,
  'alt blue': 0x2060FF,
  'light red': 0xFF6060,
  'rebecca purple': 0x663399,
  'turquoise': 0x00FFC0,
  'magenta': 0xFF00DC,
  'indigo': 0x4B00C8,
  'indego': 0x4B00C8,
  'violet': 0x9040FF,
  'purple': 0xAA00FF,
  'bisque': 0xFFE4C4,
  'orange': 0xFF8C00,
  'yellow': 0xFFF000,
  'amber': 0xFFBF00,
  'white': 0xFFFFFF,
  'green': 0x00E030,
  'cyan': 0x00FFFF,
  'aqua': 0x00C8FF,
  'teal': 0x009A9A,
  'blue': 0x0060FF,
  'pink': 0xFF50A0,
  'lime': 0x80FF00,
  'warm': 0xFFC58A,
  'red': 0xFF0000,
  'uv': 0x7000FF,
};

int? irSwatchFor(String name) {
  final text = irTidyName(name).toLowerCase();
  for (final entry in _swatches.entries) {
    if (RegExp('\\b${entry.key}\\b').hasMatch(text)) return entry.value;
  }
  return null;
}
