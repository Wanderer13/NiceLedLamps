import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:led_control/ble/lamp_connection.dart';
import 'package:led_control/ble/lamp_registry.dart';
import 'package:led_control/ble/lamp_store.dart';
import 'package:led_control/ir/ir_controller.dart';
import 'package:led_control/ir/ir_protocol.dart';
import 'package:led_control/ir/ir_remote.dart';
import 'package:led_control/ir/ir_store.dart';
import 'package:led_control/ir/ir_transmitter.dart';
import 'package:led_control/protocol/lamp_models.dart';
import 'package:led_control/ui/ir_discover_page.dart';
import 'package:led_control/ui/ir_remote_page.dart';
import 'package:led_control/ui/ir_setup_page.dart';
import 'package:led_control/ui/scan_page.dart';
import 'package:material_ui/material_ui.dart';

class FakeTransmitter implements IrTransmitter {
  FakeTransmitter({this.emitter = true});

  final bool emitter;
  final List<IrCode> sent = [];
  bool failing = false;

  @override
  Future<bool> hasEmitter() async => emitter;

  @override
  Future<void> send(IrCode code, {bool toggle = false}) async {
    if (failing) throw PlatformException(code: 'transmit_failed', message: 'busy');
    sent.add(code);
  }
}

final IrButton _off = IrButton('Off', IrCode.nec(0, 0x47));
final IrButton _brighter = IrButton('Brighter', IrCode.nec(0, 0x5A));
final IrButton _red = IrButton('Red', IrCode.nec(0, 0x10));
final IrButton _wave = IrButton('In waves', IrCode.nec(0, 0x11));

final List<IrRemote> _remotes = [
  IrRemote(id: 'red', names: ['Red remote'], buttons: [_off, _brighter, _red]),
  IrRemote(id: 'wave', names: ['Wave remote'], buttons: [_off, _brighter, _wave]),
];

Future<IrController> _infrared(FakeTransmitter transmitter, [IrStore? store]) async {
  final infrared = IrController(
    transmitter: transmitter,
    store: store ?? MemoryIrStore(),
  );
  addTearDown(infrared.dispose);
  await infrared.load();
  return infrared;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('IR garlands leave Bluetooth and Wi-Fi lamps alone', (tester) async {
    final lampStore = MemoryLampStore();
    final registry = LampRegistry(store: lampStore);
    addTearDown(registry.dispose);
    for (final (id, link, family) in [
      ('ble', LampLink.bluetooth, ProtocolFamily.elk),
      ('10.0.0.5', LampLink.wifi, ProtocolFamily.magicHome),
    ]) {
      registry.attachConnectedForTest(
        ConnectedLamp(id: id, name: 'Lamp $id', link: link, family: family)
          ..debugWrite = (_) async {},
      );
    }
    registry.selectLamp('ble');
    // Lamp writes are spaced out in real time.
    await tester.runAsync(() => registry.applyColor(const RgbColor(255, 0, 0)));
    String state() => [
      registry.activeId,
      registry.connected.map((lamp) => lamp.id),
      registry.waitingCount,
      registry.garlands.map((lamp) => lamp.id),
      registry.lastError,
      registry.color.hex,
      lampStore.lamps.map((lamp) => lamp.toJson()),
    ].join('|');
    final before = state();
    var changes = 0;
    registry.addListener(() => changes++);

    final transmitter = FakeTransmitter();
    final infrared = await _infrared(transmitter);
    await tester.pumpWidget(
      MaterialApp(
        home: ScanPage(registry: registry, infrared: infrared, autoScan: false),
      ),
    );
    expect(find.text('IR garlands'), findsNothing);

    final garland = await infrared.add(
      name: 'Window',
      remoteId: 'red',
      buttons: _remotes.first.buttons,
    );
    await tester.pumpAndSettle();
    expect(find.text('IR garlands'), findsOneWidget);
    await _tap(tester, find.text('Window'));
    await _tap(tester, find.text('Red'));
    expect(transmitter.sent, [_red.code]);
    expect(find.text('Last sent: Red'), findsOneWidget);

    transmitter.failing = true;
    await _tap(tester, find.text('Off'));
    expect(find.text('Infrared: busy'), findsOneWidget);
    await infrared.remove(garland.id);
    await tester.pumpAndSettle();

    expect(state(), before);
    expect(changes, 0);
    await tester.runAsync(() => registry.applyColor(const RgbColor(0, 255, 0)));
    expect(registry.color.hex, '#00FF00');
    expect(registry.lastError, isNull);
  });

  testWidgets('a phone without IR says so and keeps the other controls', (tester) async {
    final registry = LampRegistry(store: MemoryLampStore());
    addTearDown(registry.dispose);
    final transmitter = FakeTransmitter(emitter: false);
    final infrared = await _infrared(transmitter);
    await tester.pumpWidget(
      MaterialApp(
        home: ScanPage(registry: registry, infrared: infrared, autoScan: false),
      ),
    );
    expect(find.text(irNoEmitterText), findsNothing);
    expect(find.text('Add a Bluetooth lamp'), findsOneWidget);
    expect(find.text('Add a Wi-Fi lamp'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(home: IrSetupPage(infrared: infrared, remotes: _remotes)),
    );
    await tester.pumpAndSettle();
    expect(find.text(irNoEmitterText), findsOneWidget);
    await _tap(tester, find.text('Find my remote'));
    expect(find.text('It reacted'), findsNothing);
    expect(await infrared.send(_red.code), isFalse);
    expect(transmitter.sent, isEmpty);
  });

  testWidgets('Find my remote narrows two remotes and saves the right one', (tester) async {
    final transmitter = FakeTransmitter();
    final infrared = await _infrared(transmitter);
    await tester.pumpWidget(
      MaterialApp(home: IrSetupPage(infrared: infrared, remotes: _remotes)),
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Find my remote'));
    await _tap(tester, find.text('It reacted')); // Ignored: nothing was sent yet.
    expect(find.text('Code 1 of 1'), findsOneWidget);
    await _tap(tester, find.text('Send code'));
    await _tap(tester, find.text('It reacted'));
    expect(find.text('2 remotes use that code'), findsOneWidget);
    expect(transmitter.sent, [_off.code]);
    await _tap(tester, find.text('Send code'));
    expect(transmitter.sent.last, _red.code);
    await _tap(tester, find.text('Nothing happened'));
    expect(find.text('Remote found'), findsOneWidget);
    await _tap(tester, find.text('Wave remote'));
    await _tap(tester, find.text('Save this remote'));
    await tester.enterText(find.widgetWithText(TextField, 'Wave remote'), 'Balcony');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(infrared.garlands.single.name, 'Balcony');
    expect(infrared.garlands.single.remoteId, 'wave');
    expect(find.text('Add an IR garland'), findsOneWidget);
  });

  testWidgets('search and a pasted file open a remote to try', (tester) async {
    final infrared = await _infrared(FakeTransmitter());
    await tester.pumpWidget(
      MaterialApp(home: IrSetupPage(infrared: infrared, remotes: _remotes)),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Brand or number of keys'), 'wave');
    await tester.pumpAndSettle();
    expect(find.text('Wave remote'), findsOneWidget);
    expect(find.text('Red remote'), findsNothing);

    await _tap(tester, find.text('Paste an .ir file'));
    final field = find.widgetWithText(TextField, 'Flipper .ir file text');
    await tester.enterText(field, 'nothing useful');
    await _tap(tester, find.text('Read buttons'));
    expect(find.text('No buttons this app can send were found.'), findsOneWidget);
    await tester.enterText(
      field,
      'name: Twinkle\ntype: parsed\nprotocol: NEC\naddress: 00 00 00 00\ncommand: 18 00 00 00',
    );
    await _tap(tester, find.text('Read buttons'));
    expect(find.text('Save this remote'), findsOneWidget);
    expect(find.text('Twinkle'), findsOneWidget);
  });

  testWidgets('Discover buttons steps through codes and keeps one', (tester) async {
    final transmitter = FakeTransmitter();
    final infrared = await _infrared(transmitter);
    await tester.pumpWidget(MaterialApp(home: IrDiscoverPage(infrared: infrared)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send one by one'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1000));
    await tester.pump(const Duration(milliseconds: 1000));
    await tester.tap(find.text('Stop'));
    await tester.pump(const Duration(milliseconds: 1000));
    await tester.pumpAndSettle();
    expect(transmitter.sent, [for (var i = 0; i < 3; i++) IrCode.nec(0, i)]);

    await _tap(tester, find.text('Previous'));
    expect(transmitter.sent.last, IrCode.nec(0, 1));
    await _tap(tester, find.text('Save this button'));
    await tester.enterText(find.widgetWithText(TextField, 'Button 1'), 'Twinkle');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Try and save'));
    await _tap(tester, find.text('Twinkle'));
    expect(transmitter.sent.last, IrCode.nec(0, 1));
  });

  testWidgets('holding brightness repeats and buttons can be renamed', (tester) async {
    final transmitter = FakeTransmitter();
    final infrared = await _infrared(transmitter);
    final garland = await infrared.add(
      name: 'Window',
      remoteId: 'red',
      buttons: _remotes.first.buttons,
    );
    await tester.pumpWidget(
      MaterialApp(home: IrRemotePage(infrared: infrared, garlandId: garland.id)),
    );
    await tester.pumpAndSettle();
    final hold = await tester.startGesture(tester.getCenter(find.text('Brighter')));
    await tester.pump(const Duration(milliseconds: 600));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 130));
    }
    await hold.up();
    await tester.pumpAndSettle();
    final count = transmitter.sent.length;
    expect(count, greaterThan(3));
    await tester.pump(const Duration(seconds: 1));
    expect(transmitter.sent, hasLength(count));

    await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit buttons'));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Red'));
    await tester.tap(find.text('Rename button'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Red'), 'Pink');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(infrared.garlands.single.buttons.last.name, 'Pink');
    expect(infrared.garlands.single.buttons.last.code, _red.code);
    expect(transmitter.sent, hasLength(count));
  });
}
