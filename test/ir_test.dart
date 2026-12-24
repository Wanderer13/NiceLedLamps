import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:led_control/ir/ir_controller.dart';
import 'package:led_control/ir/ir_finder.dart';
import 'package:led_control/ir/ir_library.dart';
import 'package:led_control/ir/ir_protocol.dart';
import 'package:led_control/ir/ir_remote.dart';
import 'package:led_control/ir/ir_store.dart';
import 'package:led_control/ir/ir_transmitter.dart';
import 'package:led_control/ui/ir_discover_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Bits of a NEC pattern in the order they are sent.
String bitsOf(List<int> pattern) => [
  for (var i = 3; i < 67; i += 2) pattern[i] > 1000 ? '1' : '0',
].join();

class SlowTransmitter implements IrTransmitter {
  final List<String> log = [];
  Object? failure;

  @override
  Future<bool> hasEmitter() async => true;

  @override
  Future<void> send(IrCode code, {bool toggle = false}) async {
    log.add('start ${code.id}');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final error = failure;
    failure = null;
    if (error != null) throw error;
    log.add('end ${code.id}');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('codes', () {
    test('a published NEC code is sent bit for bit', () {
      // Published codes list the bits in sending order, first bit on the left.
      for (final value in [0x00F720DF, 0x00FF1AE5, 0x40BF00FF]) {
        final pattern = IrCode.published(value).pattern();
        expect(bitsOf(pattern), value.toRadixString(2).padLeft(32, '0'));
        expect(pattern.take(2), [9000, 4500]);
        expect(pattern[66], 560);
        expect(pattern, hasLength(68));
      }
    });

    test('published and Flipper forms of one button are equal', () {
      expect(IrCode.published(0xF720DF), IrCode.necExt(0xEF00, 0xFB04));
      expect(IrCode.published(0xFFA25D), IrCode.nec(0x00, 0x45));
      expect(IrCode.necExt(0xFF00, 0xBA45), IrCode.nec(0x00, 0x45));
      expect(() => IrCode.published(0xF720DE), throwsFormatException);
    });

    test('the text form survives a round trip', () {
      for (final code in [
        IrCode.nec(0x80, 0x12),
        IrCode.necExt(0xEF00, 0xFB04),
        IrCode.samsung(7, 2),
        IrCode.rc5(0x1D, 0x4C),
        IrCode.raw(38000, [900, 450, 560]),
      ]) {
        expect(IrCode.parse(code.id), code);
      }
    });

    test('RC5 timings follow the Manchester layout', () {
      // Address 5, command 53, toggle 0 is 1 1 0 00101 110101. A one is off then
      // on, a zero is on then off, and the first half (off) cannot be seen.
      final levels = <int>[];
      final pattern = IrCode.rc5(5, 53).pattern();
      for (var i = 0; i < pattern.length - 1; i++) {
        expect(pattern[i] % 889, 0);
        levels.addAll(List.filled(pattern[i] ~/ 889, i.isEven ? 1 : 0));
      }
      final expected = [
        for (final bit in '11000101110101'.split('')) ...bit == '1' ? [0, 1] : [1, 0],
      ];
      expect(levels, expected.skip(1));
      expect(pattern.last, 40000);
      expect(
        IrCode.rc5(5, 53).pattern(),
        isNot(IrCode.rc5(5, 53).pattern(toggle: true)),
      );
    });

    test('Android limits are checked before sending', () {
      expect(() => IrCode.raw(38000, [1000000, 1000000]), throwsFormatException);
      expect(() => IrCode.raw(38000, [900, 0]), throwsFormatException);
      expect(() => IrCode.raw(38000, []), throwsFormatException);
    });

    test('a recorded NEC signal is recognized', () {
      final code = IrCode.necExt(0xEF00, 0xFC03);
      final noisy = [for (final value in code.pattern()) value + 40];
      expect(IrCode.decodeNec(noisy), code);
      expect(IrCode.decodeNec([2400, 80, ...noisy]), code);
      expect(IrCode.decodeNec([2000, 1100, 5550, 1130]), isNull);
    });
  });

  test('an .ir file gives buttons and names what it cannot send', () {
    final file = parseIrFile('''
Filetype: IR signals file
Version: 1
#
name: Power_on
type: parsed
protocol: NEC
address: 00 00 00 00
command: 45 00 00 00
#
name: OrangeRed
type: parsed
protocol: NECext
address: 00 EF 00 00
command: 08 F7 00 00
#
name: Odd
type: parsed
protocol: Kaseikyo
address: 00 00 00 00
command: 01 00 00 00
#
name: Sleep
type: raw
frequency: 38000
duty_cycle: 0.330000
data: 2000 1100 5550 1130 1460
''');
    expect(file.buttons.map((button) => button.name), ['Power on', 'Orange Red', 'Sleep']);
    expect(file.buttons.map((button) => button.code.id), [
      'nec:00:45',
      'necExt:EF00:F708',
      'raw:38000:2000,1100,5550,1130,1460',
    ]);
    expect(file.skipped, ['Odd']);
    expect(parseIrFile('hello').buttons, isEmpty);
  });

  test('buttons are grouped by name', () {
    const expected = {
      'On': IrGroup.power,
      'Power_off': IrGroup.power,
      'Timer Off': IrGroup.timers,
      '4H Timer': IrGroup.timers,
      'Brightness_dn': IrGroup.brightness,
      'Dimmer': IrGroup.brightness,
      '70%': IrGroup.brightness,
      'Flicker_off': IrGroup.modes,
      'Fade_Red': IrGroup.modes,
      'DIY 1': IrGroup.modes,
      'Quick': IrGroup.speed,
      'Light Green': IrGroup.colors,
      'Red +': IrGroup.colors,
      'Key 7': IrGroup.other,
    };
    expect({for (final name in expected.keys) name: irGroupFor(name)}, expected);
    expect(irSwatchFor('OrangeRed'), 0xFF4500);
  });

  group('bundled library', () {
    late List<IrRemote> remotes;
    setUpAll(() {
      remotes = IrLibrary.parse(File(IrLibrary.asset).readAsStringSync());
    });

    test('every remote is usable', () {
      expect(remotes.length, greaterThanOrEqualTo(20));
      expect({for (final remote in remotes) remote.id}, hasLength(remotes.length));
      for (final remote in remotes) {
        expect(remote.buttons, isNotEmpty, reason: remote.name);
        for (final button in remote.buttons) {
          final pattern = button.code.pattern();
          expect(pattern.length.isEven, isTrue, reason: '${remote.name} ${button.name}');
          expect(pattern.every((value) => value > 0), isTrue);
          expect(
            pattern.fold<int>(0, (sum, value) => sum + value),
            lessThan(IrCode.maxPatternMicros),
          );
        }
      }
    });

    test('common remotes have every key', () {
      IrRemote named(String name) => remotes.firstWhere((remote) => remote.name == name);
      const sizes = {
        '24-key RGB remote': 24,
        '24-key RGB remote, older type': 24,
        '40-key RGBW remote': 40,
        '44-key RGB remote': 44,
        '21-key RGB remote': 21,
        '13-key garland remote with 8 modes': 13,
        'Garland keypad, 13 to 21 keys': 21,
      };
      for (final entry in sizes.entries) {
        expect(named(entry.key).codes, hasLength(entry.value), reason: entry.key);
      }
      IrCode red(String name) =>
          named(name).buttons.firstWhere((button) => button.name == 'Red').code;
      expect(red('24-key RGB remote'), IrCode.published(0x00F720DF));
      expect(red('44-key RGB remote'), IrCode.published(0x00FF1AE5));
    });

    test('the finder reaches every remote from truthful answers', () {
      for (final wanted in remotes) {
        final finder = IrFinder(remotes);
        var steps = 0;
        while (finder.phase != IrFinderPhase.found) {
          expect(finder.phase, isNot(IrFinderPhase.exhausted), reason: wanted.name);
          finder.answer(reacted: wanted.codes.contains(finder.button!.code));
          expect(++steps, lessThan(100), reason: wanted.name);
        }
        expect(finder.candidates, contains(wanted), reason: wanted.name);
      }
    });
  });

  test('the finder can step back and keep searching', () {
    IrRemote remote(String id, List<int> commands) => IrRemote(
      id: id,
      names: [id],
      buttons: [
        IrButton('Off', IrCode.nec(0, commands.first)),
        for (final command in commands.skip(1)) IrButton('Mode $command', IrCode.nec(0, command)),
      ],
    );
    final finder = IrFinder([
      remote('a', [1, 10]),
      remote('b', [1, 11]),
      remote('c', [2, 12]),
    ]);
    expect(finder.total, 2);
    finder.answer(reacted: true);
    expect(finder.phase, IrFinderPhase.narrowing);
    finder.answer(reacted: false);
    expect(finder.candidates, hasLength(1));
    finder.back();
    expect(finder.phase, IrFinderPhase.narrowing);
    finder.answer(reacted: true);
    expect(finder.phase, IrFinderPhase.found);
    finder.keepSearching();
    expect(finder.button!.code, IrCode.nec(0, 2));
    finder.answer(reacted: false);
    expect(finder.phase, IrFinderPhase.exhausted);
  });

  test('discover addresses accept one or two bytes', () {
    expect(irCodeForAddress('00', 0x45), IrCode.nec(0, 0x45));
    expect(irCodeForAddress('00 ef', 4), IrCode.published(0xF720DF));
    expect(irCodeForAddress('', 0), isNull);
    expect(irCodeForAddress('1FF', 0), isNull);
    expect(irCodeForAddress('00 EF 01', 0), isNull);
  });

  group('controller', () {
    test('repeated presses are all sent, one after another', () async {
      final transmitter = SlowTransmitter();
      final infrared = IrController(transmitter: transmitter, store: MemoryIrStore());
      addTearDown(infrared.dispose);
      await infrared.load();
      final button = IrButton('Brighter', IrCode.nec(0, 9));
      await Future.wait([for (var i = 0; i < 3; i++) infrared.press('x', button)]);
      expect(transmitter.log, [
        for (var i = 0; i < 3; i++) ...['start nec:00:09', 'end nec:00:09'],
      ]);
      expect(infrared.lastSent('x'), 'Brighter');
    });

    test('a failed press is reported and the next one still works', () async {
      final transmitter = SlowTransmitter()
        ..failure = PlatformException(code: 'transmit_failed', message: 'busy');
      final infrared = IrController(transmitter: transmitter, store: MemoryIrStore());
      addTearDown(infrared.dispose);
      await infrared.load();
      expect(await infrared.send(IrCode.nec(0, 1)), isFalse);
      expect(infrared.lastError, 'Infrared: busy');
      expect(await infrared.send(IrCode.nec(0, 2)), isTrue);
      expect(infrared.lastError, isNull);
    });

    test('the phone channel gets the frequency and timings', () async {
      const channel = MethodChannel('niceledlamps/ir');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return call.method == 'hasEmitter' ? true : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final infrared = IrController(store: MemoryIrStore());
      addTearDown(infrared.dispose);
      await infrared.load();
      expect(await infrared.send(IrCode.nec(0, 0x45)), isTrue);
      expect(calls.last.method, 'transmit');
      expect(calls.last.arguments, {
        'frequency': 38000,
        'pattern': IrCode.nec(0, 0x45).pattern(),
      });
    });
  });

  test('saved IR garlands do not touch the saved Bluetooth and Wi-Fi lamps', () async {
    const lamps = '[{"id":"lamp","name":"ELK-A"}]';
    SharedPreferences.setMockInitialValues({'remembered_lamps': lamps});
    final first = IrController(transmitter: SlowTransmitter(), store: PrefsIrStore());
    addTearDown(first.dispose);
    final added = await first.add(
      name: 'Tree',
      remoteId: 'custom',
      buttons: [IrButton('On', IrCode.nec(0, 0x45))],
    );

    final second = IrController(transmitter: SlowTransmitter(), store: PrefsIrStore());
    addTearDown(second.dispose);
    await second.load();
    expect(second.garlands.single.name, 'Tree');
    expect(second.garlands.single.buttons.single.code, IrCode.nec(0, 0x45));
    await second.remove(added.id);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('remembered_lamps'), lamps);
    expect(prefs.getString(PrefsIrStore.key), '[]');
  });
}
