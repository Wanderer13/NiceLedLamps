import 'dart:convert';

import 'package:flutter/services.dart';

import 'ir_remote.dart';

/// The bundled remotes, built by `tool/build_ir_library.dart`.
class IrLibrary {
  static const asset = 'assets/ir_remotes.json';

  static Future<List<IrRemote>>? _remotes;

  /// Reads the library the first time an infrared screen needs it.
  static Future<List<IrRemote>> load() => _remotes ??= _read();

  static Future<List<IrRemote>> _read() async =>
      parse(await rootBundle.loadString(asset));

  static List<IrRemote> parse(String text) {
    final json = jsonDecode(text) as Map<String, Object?>;
    return [
      for (final item in json['remotes']! as List)
        IrRemote.fromJson((item as Map).cast<String, Object?>()),
    ];
  }
}
