import 'package:flutter/services.dart';

import 'ir_protocol.dart';

/// Sends codes through an infrared LED.
abstract class IrTransmitter {
  Future<bool> hasEmitter();

  /// Completes when the code has left the phone. Nothing confirms its arrival.
  Future<void> send(IrCode code, {bool toggle = false});
}

class PhoneIrTransmitter implements IrTransmitter {
  static const MethodChannel _channel = MethodChannel('niceledlamps/ir');

  @override
  Future<bool> hasEmitter() async {
    try {
      return await _channel.invokeMethod<bool>('hasEmitter') ?? false;
    } catch (_) {
      return false; // Not an Android phone, or the service is missing.
    }
  }

  @override
  Future<void> send(IrCode code, {bool toggle = false}) {
    return _channel.invokeMethod<void>('transmit', {
      'frequency': code.frequency,
      'pattern': code.pattern(toggle: toggle),
    });
  }
}
