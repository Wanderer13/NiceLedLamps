import 'lamp_models.dart';
import 'lednet_protocol.dart';
import 'mrstar_protocol.dart';

class ProtocolDetector {
  static const List<String> elkPrefixes = [
    'ELK-',
    'ELK~',
    'ELK_',
    'MELK',
    'LED LIGHT STRIP',
    'XSL-',
    'LOTUS',
    'BLEDOM',
    'BLEDOB',
  ];

  static const List<String> trionesPrefixes = [
    'TRIONES',
    'QHM',
    'DREAM-',
    'DREAM~',
    'QLAMP',
    'LEDNET',
    'COLOR+',
    'COLOR-',
    'BRGLIGHT',
    'LD-',
    'LIGHT-',
    'DIMMER',
    'FLASH',
    'BLE-LED',
  ];

  static const List<String> magicBluePrefixes = [
    'LEDBLE',
    'LEDBLUE',
  ];

  static ProtocolFamily familyFromName(String? name) {
    final upper = (name ?? '').trim().toUpperCase();
    if (upper.isEmpty) return ProtocolFamily.unknown;
    if (MrStarProtocol.isMrStarName(upper)) return ProtocolFamily.mrStar;
    if (LednetProtocol.isLednetName(upper)) return ProtocolFamily.lednet;
    if (_startsWithAny(upper, elkPrefixes) || upper.contains('BLEDOM')) {
      return ProtocolFamily.elk;
    }
    if (_startsWithAny(upper, trionesPrefixes)) {
      return ProtocolFamily.triones;
    }
    if (_startsWithAny(upper, magicBluePrefixes)) {
      return ProtocolFamily.magicBlue;
    }
    return ProtocolFamily.unknown;
  }

  static bool looksLikeLamp({
    required String? name,
    required Iterable<String> serviceUuids,
    Iterable<int> manufacturerIds = const [],
  }) {
    if (familyFromName(name) != ProtocolFamily.unknown) return true;
    if (manufacturerIds.any(LednetProtocol.isZenggeAdvertisement)) return true;
    return familyFromServices(serviceUuids) != ProtocolFamily.unknown;
  }

  static ProtocolFamily familyFromServices(Iterable<String> serviceUuids) {
    final normalized = serviceUuids.map(_shortUuid).toSet();
    if (normalized.contains('2022')) return ProtocolFamily.mrStar;
    if (normalized.contains('fff0')) return ProtocolFamily.elk;
    if (normalized.contains('ffd5') || normalized.contains('ffd0')) {
      return ProtocolFamily.triones;
    }
    if (normalized.contains('ffe5')) return ProtocolFamily.magicBlue;
    if (normalized.contains('ffff') || normalized.any(_isZenggeUuid)) {
      return ProtocolFamily.lednet;
    }
    return ProtocolFamily.unknown;
  }

  /// GATT services win over the advertised name. LEDBLE appears in more than one family.
  static ProtocolFamily resolve({
    required String? name,
    required Iterable<String> serviceUuids,
    Iterable<String> characteristicUuids = const [],
  }) {
    final services = serviceUuids.map(_shortUuid).toSet();
    final chars = characteristicUuids.map(_shortUuid).toSet();
    if (MrStarProtocol.isMrStarName(name) || services.contains('2022')) {
      return ProtocolFamily.mrStar;
    }
    if (services.contains('fff0') || chars.contains('fff3')) {
      return ProtocolFamily.elk;
    }
    if (services.contains('ffd5') || chars.contains('ffd9')) {
      return ProtocolFamily.triones;
    }
    if (services.contains('ffe5') || chars.contains('ffe9')) {
      return ProtocolFamily.magicBlue;
    }
    if (services.contains('ffff') || chars.contains('ff01')) {
      return ProtocolFamily.lednet;
    }
    return familyFromName(name);
  }

  static String shortUuid(String uuid) => _shortUuid(uuid);

  static bool _isZenggeUuid(String uuid) {
    if (uuid.length != 4) return false;
    final value = int.tryParse(uuid, radix: 16);
    if (value == null) return false;
    return value >= 0x5A00 && value <= 0x5EFF;
  }

  static bool _startsWithAny(String value, List<String> prefixes) {
    for (final prefix in prefixes) {
      if (value.startsWith(prefix)) return true;
    }
    return false;
  }

  static String _shortUuid(String uuid) {
    final hex = uuid.toLowerCase().replaceAll('-', '');
    if (hex.length >= 8 && hex.startsWith('0000')) {
      return hex.substring(4, 8);
    }
    if (hex.length == 4) return hex;
    if (hex.length > 4) return hex.substring(hex.length - 4);
    return hex;
  }
}
