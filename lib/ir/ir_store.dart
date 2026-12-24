import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'ir_remote.dart';

/// A saved infrared garland. It keeps its own copy of the buttons, so a later
/// library update cannot change a remote that already works.
class IrGarland {
  const IrGarland({
    required this.id,
    required this.name,
    required this.remoteId,
    required this.buttons,
  });

  final String id;
  final String name;
  final String remoteId;
  final List<IrButton> buttons;

  IrGarland copyWith({String? name, List<IrButton>? buttons}) => IrGarland(
    id: id,
    name: name ?? this.name,
    remoteId: remoteId,
    buttons: buttons ?? this.buttons,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'remoteId': remoteId,
    'buttons': [for (final button in buttons) button.toJson()],
  };

  static IrGarland? fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final name = json['name'];
    if (id is! String || id.isEmpty || name is! String) return null;
    return IrGarland(
      id: id,
      name: name,
      remoteId: json['remoteId'] is String ? json['remoteId']! as String : '',
      buttons: irButtonsFromJson(json['buttons']),
    );
  }
}

abstract class IrStore {
  Future<List<IrGarland>> load();
  Future<void> save(List<IrGarland> garlands);
}

class MemoryIrStore implements IrStore {
  List<IrGarland> garlands = const [];

  @override
  Future<List<IrGarland>> load() async => List.of(garlands);

  @override
  Future<void> save(List<IrGarland> garlands) async {
    this.garlands = List.of(garlands);
  }
}

/// Uses its own key, apart from the saved Bluetooth and Wi-Fi lamps.
class PrefsIrStore implements IrStore {
  static const key = 'ir_garlands';

  @override
  Future<List<IrGarland>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final item in decoded)
          if (item is Map) IrGarland.fromJson(item.cast<String, Object?>()),
      ].whereType<IrGarland>().toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> save(List<IrGarland> garlands) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        key,
        jsonEncode([for (final garland in garlands) garland.toJson()]),
      );
    } catch (_) {
      // Persistence is best-effort. The remote still works for this session.
    }
  }
}
