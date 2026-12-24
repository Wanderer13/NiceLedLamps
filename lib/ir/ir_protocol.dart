/// Infrared codes and the on/off timings that carry them.
///
/// This file has no Flutter imports, so the library build tool can use it too.
library;

enum IrProtocol { nec, necExt, samsung, rc5, raw }

/// One remote button code.
class IrCode {
  const IrCode._(
    this.protocol, {
    this.address = 0,
    this.command = 0,
    this.frequency = 38000,
    this.data = const [],
  });

  /// Standard NEC: one address byte and one command byte, each sent inverted too.
  factory IrCode.nec(int address, int command) =>
      IrCode._(IrProtocol.nec, address: address & 0xFF, command: command & 0xFF);

  /// Extended NEC. The low byte of each value is sent first.
  ///
  /// Values that are really standard NEC become [IrCode.nec], so the same code
  /// from two sources compares equal.
  factory IrCode.necExt(int address, int command) {
    final a = address & 0xFFFF;
    final c = command & 0xFFFF;
    if (_inverted(a) && _inverted(c)) return IrCode.nec(a, c);
    return IrCode._(IrProtocol.necExt, address: a, command: c);
  }

  factory IrCode.samsung(int address, int command) =>
      IrCode._(IrProtocol.samsung, address: address & 0xFF, command: command & 0xFF);

  factory IrCode.rc5(int address, int command) => IrCode._(
    IrProtocol.rc5,
    address: address & 0x1F,
    command: command & 0x7F,
    frequency: 36000,
  );

  factory IrCode.raw(int frequency, List<int> data) {
    if (frequency < 20000 || frequency > 60000) {
      throw FormatException('Unsupported IR frequency $frequency');
    }
    if (data.isEmpty || data.any((value) => value <= 0)) {
      throw const FormatException('IR timings must be positive');
    }
    if (data.fold<int>(0, (sum, value) => sum + value) >= maxPatternMicros) {
      throw const FormatException('IR code is longer than 2 seconds');
    }
    return IrCode._(IrProtocol.raw, frequency: frequency, data: List.unmodifiable(data));
  }

  /// A 24 or 32-bit NEC code as published for Arduino, for example `0xF720DF`.
  factory IrCode.published(int code) {
    final a = _reverse(code >> 24);
    final b = _reverse(code >> 16);
    final c = _reverse(code >> 8);
    final d = _reverse(code);
    if (c ^ d != 0xFF) {
      throw FormatException('Not a NEC code: 0x${code.toRadixString(16)}');
    }
    return IrCode.necExt(a | b << 8, c | d << 8);
  }

  /// Reads the text form written by [id].
  factory IrCode.parse(String text) {
    final parts = text.split(':');
    if (parts.length != 3) throw FormatException('Bad IR code', text);
    int hex(String value) => int.parse(value, radix: 16);
    return switch (parts[0]) {
      'nec' => IrCode.nec(hex(parts[1]), hex(parts[2])),
      'necExt' => IrCode.necExt(hex(parts[1]), hex(parts[2])),
      'samsung' => IrCode.samsung(hex(parts[1]), hex(parts[2])),
      'rc5' => IrCode.rc5(hex(parts[1]), hex(parts[2])),
      'raw' => IrCode.raw(
        int.parse(parts[1]),
        [for (final value in parts[2].split(',')) int.parse(value)],
      ),
      _ => throw FormatException('Unknown IR protocol', text),
    };
  }

  /// Android refuses longer patterns.
  static const int maxPatternMicros = 2000000;

  /// Silence after a code, so the lamp sees two quick presses as two.
  static const int _gap = 40000;

  final IrProtocol protocol;
  final int address;
  final int command;
  final int frequency;
  final List<int> data;

  String get id => protocol == IrProtocol.raw
      ? 'raw:$frequency:${data.join(',')}'
      : '${protocol.name}:${_hex(address)}:${_hex(command)}';

  /// Short text for people, such as `NEC 00 45`.
  String get label => switch (protocol) {
    IrProtocol.nec => 'NEC ${_hex(address)} ${_hex(command)}',
    IrProtocol.necExt =>
      'NEC ${_hex(address & 0xFF)} ${_hex(address >> 8)} ${_hex(command & 0xFF)}',
    IrProtocol.samsung => 'Samsung ${_hex(address)} ${_hex(command)}',
    IrProtocol.rc5 => 'RC5 ${_hex(address)} ${_hex(command)}',
    IrProtocol.raw => 'Recorded signal',
  };

  /// Alternating on and off times in microseconds, starting with on.
  ///
  /// RC5 lamps tell a new press from a held one by [toggle].
  List<int> pattern({bool toggle = false}) {
    switch (protocol) {
      case IrProtocol.nec:
        return _pulses(9000, 4500, 560, 1690, [
          address,
          address ^ 0xFF,
          command,
          command ^ 0xFF,
        ]);
      case IrProtocol.necExt:
        return _pulses(9000, 4500, 560, 1690, [
          address & 0xFF,
          address >> 8,
          command & 0xFF,
          command >> 8,
        ]);
      case IrProtocol.samsung:
        return _pulses(4500, 4500, 550, 1650, [
          address,
          address,
          command,
          command ^ 0xFF,
        ]);
      case IrProtocol.rc5:
        return _rc5(toggle);
      case IrProtocol.raw:
        return [...data, if (data.length.isOdd) _gap];
    }
  }

  static List<int> _pulses(int mark, int space, int short, int long, List<int> bytes) {
    return [
      mark,
      space,
      for (final byte in bytes)
        for (var bit = 0; bit < 8; bit++) ...[
          short,
          (byte >> bit) & 1 == 1 ? long : short,
        ],
      short,
      _gap,
    ];
  }

  List<int> _rc5(bool toggle) {
    const half = 889;
    final bits = [
      1,
      (command >> 6) & 1 ^ 1,
      toggle ? 1 : 0,
      for (var bit = 4; bit >= 0; bit--) (address >> bit) & 1,
      for (var bit = 5; bit >= 0; bit--) (command >> bit) & 1,
    ];
    // A one is off then on, a zero is on then off. Equal halves run together.
    final levels = [
      for (final bit in bits) ...[bit == 0, bit == 1],
    ].skip(1);
    final result = <int>[];
    var current = false;
    for (final level in levels) {
      if (result.isNotEmpty && level == current) {
        result.last += half;
      } else {
        result.add(half);
        current = level;
      }
    }
    if (result.length.isOdd) {
      result.add(_gap);
    } else {
      result.last += _gap;
    }
    return result;
  }

  /// Recognizes a recorded NEC signal, so it can be sent with clean timings.
  static IrCode? decodeNec(List<int> data) {
    for (var start = 0; start + 66 < data.length; start += 2) {
      final mark = data[start];
      final space = data[start + 1];
      if (mark < 6000 || mark > 11000 || space < 3800 || space > 5200) continue;
      final bytes = [0, 0, 0, 0];
      var valid = true;
      for (var bit = 0; bit < 32 && valid; bit++) {
        final on = data[start + 2 + bit * 2];
        final off = data[start + 3 + bit * 2];
        valid = on > 250 && on < 950 && off > 250 && off < 2200;
        if (off > 1100) bytes[bit ~/ 8] |= 1 << (bit % 8);
      }
      if (!valid) continue;
      return IrCode.necExt(bytes[0] | bytes[1] << 8, bytes[2] | bytes[3] << 8);
    }
    return null;
  }

  static bool _inverted(int value) => (value & 0xFF) ^ (value >> 8) == 0xFF;

  static int _reverse(int value) {
    var result = 0;
    for (var bit = 0; bit < 8; bit++) {
      result = result << 1 | (value >> bit) & 1;
    }
    return result;
  }

  static String _hex(int value) => value.toRadixString(16).padLeft(2, '0').toUpperCase();

  @override
  bool operator ==(Object other) => other is IrCode && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => id;
}
