import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../protocol/lamp_models.dart';
import '../protocol/protocol_detector.dart';

class BleScanHit {
  const BleScanHit({
    required this.device,
    required this.name,
    required this.rssi,
    required this.family,
    required this.likelyLamp,
  });

  final BluetoothDevice device;
  final String name;
  final int rssi;
  final ProtocolFamily family;
  final bool likelyLamp;

  String get id => device.remoteId.str;
}

class BleScanner {
  StreamSubscription<List<ScanResult>>? _subscription;

  Future<void> start({
    required void Function(BleScanHit hit) onHit,
    required void Function(Object error) onError,
  }) async {
    await stop();
    _subscription = FlutterBluePlus.onScanResults.listen(
      (results) {
        for (final result in results) {
          final name = _nameOf(result);
          final advertisement = result.advertisementData;
          final services = <String>[
            ...advertisement.serviceUuids.map((uuid) => uuid.str),
            ...advertisement.serviceData.keys.map((uuid) => uuid.str),
          ];
          final manufacturerIds = advertisement.manufacturerData.keys;
          final namedFamily = ProtocolDetector.familyFromName(name);
          final family = namedFamily != ProtocolFamily.unknown
              ? namedFamily
              : ProtocolDetector.familyFromServices(services);
          onHit(
            BleScanHit(
              device: result.device,
              name: name.isEmpty ? 'Unnamed device' : name,
              rssi: result.rssi,
              family: family,
              likelyLamp: ProtocolDetector.looksLikeLamp(
                name: name,
                serviceUuids: services,
                manufacturerIds: manufacturerIds,
              ),
            ),
          );
        }
      },
      onError: onError,
    );

    await FlutterBluePlus.startScan(
      timeout: const Duration(seconds: 14),
      androidScanMode: AndroidScanMode.lowLatency,
      androidCheckLocationServices: false,
      continuousUpdates: true,
    );
  }

  Future<void> stop() async {
    await _subscription?.cancel();
    _subscription = null;
    if (FlutterBluePlus.isScanningNow) {
      await FlutterBluePlus.stopScan();
    }
  }

  String _nameOf(ScanResult result) {
    final adv = result.advertisementData.advName.trim();
    if (adv.isNotEmpty) return adv;
    return result.device.platformName.trim();
  }
}
