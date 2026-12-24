import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'ir_protocol.dart';
import 'ir_remote.dart';
import 'ir_store.dart';
import 'ir_transmitter.dart';

/// Saved infrared garlands and the queue of button presses.
///
/// Infrared is one-way: there is no link to hold and no state to read back. It
/// shares nothing with the Bluetooth and Wi-Fi registry on purpose.
class IrController extends ChangeNotifier {
  IrController({IrTransmitter? transmitter, IrStore? store})
    : _transmitter = transmitter ?? PhoneIrTransmitter(),
      _store = store ?? PrefsIrStore();

  final IrTransmitter _transmitter;
  final IrStore _store;
  final List<IrGarland> _garlands = [];
  final Map<String, String> _lastSent = {};

  Future<void>? _loading;
  Future<void> _queue = Future<void>.value();
  bool _toggle = false;
  bool _disposed = false;

  /// Null until the phone has been asked.
  bool? hasEmitter;
  String? lastError;

  bool get canSend => hasEmitter == true;

  List<IrGarland> get garlands => List.unmodifiable(_garlands);

  IrGarland? garland(String id) {
    for (final garland in _garlands) {
      if (garland.id == id) return garland;
    }
    return null;
  }

  /// Name of the last button sent to this garland since the app started.
  String? lastSent(String id) => _lastSent[id];

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    _garlands.addAll(await _store.load());
    hasEmitter = await _transmitter.hasEmitter();
    notifyListeners();
  }

  /// Sends a code after the ones already waiting, so no press is lost.
  /// Returns whether the phone sent it.
  Future<bool> send(IrCode code) {
    final done = Completer<bool>();
    _queue = _queue.then((_) async {
      done.complete(await _transmit(code));
    });
    return done.future;
  }

  Future<bool> _transmit(IrCode code) async {
    if (_disposed || !canSend) return false;
    String? error;
    try {
      _toggle = !_toggle;
      await _transmitter.send(code, toggle: _toggle);
    } on PlatformException catch (failure) {
      error = 'Infrared: ${failure.message ?? failure.code}';
    } catch (failure) {
      error = 'Infrared: $failure';
    }
    if (error != lastError) {
      lastError = error;
      notifyListeners();
    }
    return error == null;
  }

  Future<bool> press(String garlandId, IrButton button) async {
    final sent = await send(button.code);
    if (sent && _lastSent[garlandId] != button.name) {
      _lastSent[garlandId] = button.name;
      notifyListeners();
    }
    return sent;
  }

  Future<IrGarland> add({
    required String name,
    required String remoteId,
    required List<IrButton> buttons,
  }) async {
    await load();
    final garland = IrGarland(
      id: 'ir-${DateTime.now().microsecondsSinceEpoch}-${_garlands.length}',
      name: name,
      remoteId: remoteId,
      buttons: List.unmodifiable(buttons),
    );
    _garlands.add(garland);
    notifyListeners();
    await _store.save(_garlands);
    return garland;
  }

  Future<void> update(String id, {String? name, List<IrButton>? buttons}) async {
    final index = _garlands.indexWhere((garland) => garland.id == id);
    if (index < 0) return;
    _garlands[index] = _garlands[index].copyWith(name: name, buttons: buttons);
    notifyListeners();
    await _store.save(_garlands);
  }

  Future<void> remove(String id) async {
    _garlands.removeWhere((garland) => garland.id == id);
    _lastSent.remove(id);
    notifyListeners();
    await _store.save(_garlands);
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
