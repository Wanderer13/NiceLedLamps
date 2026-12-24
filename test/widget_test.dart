import 'package:flutter_test/flutter_test.dart';
import 'package:led_control/app.dart';
import 'package:led_control/ble/lamp_connection.dart';
import 'package:led_control/ble/lamp_registry.dart';
import 'package:led_control/ble/lamp_store.dart';
import 'package:led_control/patterns/software_patterns.dart';
import 'package:led_control/protocol/lamp_models.dart';
import 'package:led_control/ui/control_page.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('opens on garland search with a separate devices tab', (tester) async {
    await tester.pumpWidget(const LedApp(autoScan: false));
    expect(find.text('Nice LED Lamps'), findsOneWidget);
    expect(find.text('Garlands'), findsOneWidget);
    expect(find.text('Devices'), findsOneWidget);
    expect(find.text('Choose a garland'), findsOneWidget);
    expect(find.text('Show status icon'), findsOneWidget);
    expect(find.text('Add a Bluetooth lamp'), findsOneWidget);
    expect(find.text('Add a Wi-Fi lamp'), findsOneWidget);
    expect(find.text('Lamp address'), findsNothing);
    expect(find.text('Show all Bluetooth devices'), findsNothing);
  });

  testWidgets('devices tab lists other bluetooth and wifi clients', (tester) async {
    await tester.pumpWidget(const LedApp(autoScan: false));
    await tester.tap(find.text('Devices'));
    await tester.pumpAndSettle();
    expect(find.text('Nearby Bluetooth'), findsOneWidget);
    expect(find.text('Wi-Fi network'), findsOneWidget);
  });

  test('saved garlands stay held while the link is down', () async {
    final store = MemoryLampStore();
    await store.save([
      const SavedLamp(
        id: '08:65:F0:BF:5E:41',
        name: 'IOTBTE41',
        link: LampLink.bluetooth,
        family: ProtocolFamily.lednet,
        color: RgbColor(255, 0, 0),
        brightness: 80,
        white: 0,
        speed: 40,
        powerOn: true,
        pattern: SoftwarePattern.rainbow,
      ),
    ]);
    final registry = LampRegistry(store: store);
    addTearDown(registry.dispose);
    await registry.holdRememberedForTest();
    expect(registry.isWaiting('08:65:F0:BF:5E:41'), isTrue);
    expect(registry.connected, hasLength(1));
    expect(registry.color.hex, '#FF0000');
    expect(registry.activePattern, SoftwarePattern.rainbow);
  });

  test('garland order stays stable when signal strength changes', () {
    final registry = LampRegistry();
    addTearDown(registry.dispose);
    registry.rememberVisibleForTest(
      VisibleLamp(
        id: 'b',
        name: 'IOTBTE41',
        link: LampLink.bluetooth,
        family: ProtocolFamily.lednet,
        likelyLamp: true,
        rssi: -40,
      ),
    );
    registry.rememberVisibleForTest(
      VisibleLamp(
        id: 'a',
        name: 'MELK-OC21',
        link: LampLink.bluetooth,
        family: ProtocolFamily.elk,
        likelyLamp: true,
        rssi: -80,
      ),
    );
    expect(registry.garlands.map((lamp) => lamp.id), ['b', 'a']);

    registry.rememberVisibleForTest(
      VisibleLamp(
        id: 'b',
        name: 'IOTBTE41',
        link: LampLink.bluetooth,
        family: ProtocolFamily.lednet,
        likelyLamp: true,
        rssi: -90,
      ),
    );
    registry.rememberVisibleForTest(
      VisibleLamp(
        id: 'a',
        name: 'MELK-OC21',
        link: LampLink.bluetooth,
        family: ProtocolFamily.elk,
        likelyLamp: true,
        rssi: -30,
      ),
    );
    expect(registry.garlands.map((lamp) => lamp.id), ['b', 'a']);
  });

  testWidgets('connected garlands show rhythm and color controls', (tester) async {
    final registry = LampRegistry(store: MemoryLampStore());
    addTearDown(registry.dispose);
    registry.attachConnectedForTest(
      ConnectedLamp(
        id: 'lamp-a',
        name: 'ELK-A',
        link: LampLink.bluetooth,
        family: ProtocolFamily.elk,
      ),
    );
    registry.attachConnectedForTest(
      ConnectedLamp(
        id: 'lamp-b',
        name: 'Triones-B',
        link: LampLink.bluetooth,
        family: ProtocolFamily.triones,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: ControlPage(registry: registry)),
    );

    expect(find.text('Modes'), findsWidgets);
    expect(find.text('Mode'), findsOneWidget);
    expect(find.text('Solid'), findsOneWidget);
    expect(find.text('Calm'), findsOneWidget);
    expect(find.text('Fun'), findsOneWidget);
    expect(find.text('Steady'), findsOneWidget);
    expect(find.text('Wave'), findsOneWidget);
    expect(find.text('Rush'), findsOneWidget);
    expect(find.text('Disco'), findsOneWidget);
    expect(find.text('Pace'), findsOneWidget);
    await tester.ensureVisible(find.text('Holly'));
    await tester.pumpAndSettle();
    expect(find.text('Tree'), findsOneWidget);
    expect(find.text('Snow'), findsOneWidget);
    expect(find.text('Holly'), findsOneWidget);
    expect(find.text('Lamp rhythms'), findsNothing);
    expect(find.text('More options'), findsNothing);
    expect(find.text('Brightness 100%'), findsOneWidget);
    expect(find.text('Speed 60%'), findsOneWidget);
    expect(find.text('Color'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Red'), findsOneWidget);
    expect(find.text('Purple'), findsOneWidget);
    expect(find.text('Color order'), findsOneWidget); // Subtitle of the closed section.
    expect(find.text('RGB'), findsNothing);
    await tester.ensureVisible(find.text('Lamp settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lamp settings'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(OutlinedButton, 'Red'), findsOneWidget);
    expect(find.text('RGB'), findsOneWidget);
    expect(find.text('GRB'), findsOneWidget);
    registry.clearTargets();
    await tester.pump();
    expect(registry.targets, isEmpty);
    expect(find.text('No garland is selected'), findsOneWidget);

    registry.selectLamp('lamp-a');
    await tester.pump();
    expect(registry.targets.map((lamp) => lamp.id), ['lamp-a']);

    final redPreset = find.widgetWithText(ChoiceChip, 'Red');
    await tester.ensureVisible(redPreset);
    await tester.pumpAndSettle();
    await tester.tap(redPreset);
    await tester.pump();
    expect(registry.color.hex, '#FF0000');
    expect(
      registry.connected.firstWhere((lamp) => lamp.id == 'lamp-a').color.hex,
      '#FF0000',
    );
    expect(
      registry.connected.firstWhere((lamp) => lamp.id == 'lamp-b').color.hex,
      isNot('#FF0000'),
    );

    registry.attachConnectedForTest(
      ConnectedLamp(
        id: 'lamp-c',
        name: 'LEDnet-C',
        link: LampLink.bluetooth,
        family: ProtocolFamily.lednet,
      )..applyLedCountOverride(8),
    );
    registry.selectLamp('lamp-b');
    await tester.pump();
    expect(registry.targets.map((lamp) => lamp.id), ['lamp-b']);
    expect(registry.color.hex, isNot('#FF0000'));
    expect(registry.connected, hasLength(3));

    expect(find.text('White 0'), findsOneWidget);

    await registry.startPattern(SoftwarePattern.rainbow);
    await tester.pump();
    expect(find.text('Color'), findsNothing);

    await registry.startPattern(SoftwarePattern.pace);
    await tester.pump();
    expect(find.text('Pace colors'), findsOneWidget);
    expect(
      find.text('This lamp plays Pace with its own built-in colors, not the colors below.'),
      findsOneWidget,
    );
    registry.selectLamp('lamp-c');
    await tester.pump();
    await registry.startPattern(SoftwarePattern.pace);
    await tester.pump();
    expect(
      find.text('Pace walks the chosen colors LED by LED along this garland.'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Paint preview'));
    await tester.pumpAndSettle();
    expect(find.text('Paint preview'), findsOneWidget);
    await tester.ensureVisible(find.text('Lamp settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lamp settings'));
    await tester.pumpAndSettle();
    expect(find.text('LED count'), findsOneWidget);
    expect(find.text('Use lamp count'), findsOneWidget);
    registry.selectLamp('lamp-b');
    await tester.pump();
    expect(find.text('Color 1'), findsOneWidget);
    expect(find.text('Color 4'), findsOneWidget);
    expect(find.text('Add color'), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Blue'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Blue'));
    await tester.pump();
    expect(registry.activePattern, SoftwarePattern.pace);
    expect(registry.paceColors.first.hex, '#283CFF');
    await tester.ensureVisible(find.text('Add color'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add color'));
    await tester.pump();
    expect(registry.paceColors.length, greaterThan(6));

    await registry.applySolidColor();
    await tester.pump();
    expect(find.text('Color'), findsOneWidget);

    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Blue'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Blue'));
    await tester.pump();
    expect(registry.activePattern, isNull);
    expect(registry.color.hex, '#283CFF');
    expect(
      registry.connected.firstWhere((lamp) => lamp.id == 'lamp-a').color.hex,
      '#FF0000',
    );
    expect(
      registry.connected.firstWhere((lamp) => lamp.id == 'lamp-c').color.hex,
      isNot('#283CFF'),
    );
  });
}
