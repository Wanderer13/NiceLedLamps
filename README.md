# Nice LED Lamps

Phone app for Chinese LED lamps and garlands.

## What it does

- Searches for garlands as soon as the app opens
- Lets you tap a garland, then tap a rhythm
- Connects several lamps at once, up to 6 Bluetooth connections
- Keeps connected garlands while a phone notification is showing, even after you leave the app
- Lets you hide that status-bar lamp; leaving the app may then pause a live chase until you open the app again
- Keeps those garlands saved if you leave the room or turn Bluetooth off, and reconnects them when the phone can reach them again
- Restores the last light, mode, Pace colors, brightness, and speed after a reconnect
- Shows a short mode list, including Wave, Rush, Disco, Twinkle, Comet, Neon, Pace, Tree, Snow, and Holly
- Calibrates color order per lamp, with Red / Green / Blue tests
- Shows IOTBT LED count, with a manual override, and a paint preview for Pace, Tree, Snow, and Holly
- Keeps Brightness and Speed at the top of the controls
- Applies Speed while the slider moves, including the top of the range
- Shows the color controls only when the selected mode needs a color
- Shows White on every connected garland
- Lets you add a Bluetooth lamp that the scan did not list as a garland
- Keeps other Bluetooth devices and Wi-Fi network clients on a second tab
- Can also find Magic Home Wi-Fi lamps on the same network, or connect one by IP

## How to use it

Install the Android APK on the phone, then:

1. Turn the garlands on and enable Bluetooth on the phone.
2. Open the app and allow Bluetooth.
3. On the **Garlands** tab, wait for the list and tap a garland. A phone notification then keeps that garland if you leave the app. Allow notifications, and allow the battery prompt so the phone does not stop that hold. Turn **Show status icon** off if you want the status-bar lamp hidden; Android then lets the live chase pause until you open the app again. If you walk out of range or turn Bluetooth off, the garland keeps its last light and the app keeps it saved. The app reconnects and restores the light, mode, Pace colors, brightness, and speed when Bluetooth is on and the garland is back in range. Disconnect is the way to release a garland. Force-stopping the app ends the live link. Opening the app again reconnects the saved garlands.
4. Set **Brightness** and **Speed**, then tap a mode. Wave stays. Rush, Disco, Twinkle, Comet, Neon, Pace, Tree, Snow, and Holly are the extra fun modes. Pace walks a list of colors. On a LEDnet / IOTBT garland neighboring LEDs share a color band, and the lamp itself keeps that chase moving, even after you leave or close the app. The default chase is green, yellow, orange, red, purple, and blue. Tap a color slot, then pick a new color. Add color and Remove color change how many colors the chase uses. If several single-color lamps are connected, Pace paints that line across those lamps. One single-color lamp cycles the chosen colors on the whole garland. MR Star starts a firmware chase. Magic Home stores the chosen colors as a custom pattern. Tree twinkles Christmas-tree green, red, gold, and warm white. Snow sparkles white and ice blue. Holly runs red and green along the strip. Speed sets how fast those Fun modes move. The Modes card shows a paint preview of the picture that will be sent.
5. Rainbow, Wave, candle, and the other modes that choose their own colors do not ask for a color. Choose a color when the mode uses one. Purple is a color, not a lamp mode. If Red lights green, open **Color order**, tap Red / Green / Blue, and pick the order that matches the strip. On an IOTBT garland, check **LED count**. Use the lamp value, or set a manual count if the query is wrong.
6. If a Bluetooth lamp is missing from the garland list, open **Add a Bluetooth lamp** and tap the device. If a Wi-Fi lamp is missing, open **Add a Wi-Fi lamp**, enter its IP, and connect.
7. Open the **Devices** tab to see other nearby Bluetooth devices and clients of the current Wi-Fi network, including computers that ignore ping. The scan lists a host from probe replies even when the phone cannot read the neighbor table.

A Wi-Fi lamp must be on the same network as the phone.

A lamp usually accepts only one Bluetooth connection. Close the vendor app before connecting here.

The LD-20 garland uses the MR Star app and appears in a Bluetooth scan as `GATT--DEMO`, not as the article number on the box.

## Supported families

- ELK / Lotus Lantern: `ELK-BLEDOM`, `ELK-BLEDDM`, `MELK-`, and similar names
- Triones / Happy Lighting: `Triones`, `QHM`, `Dream-`, `LD-`
- Magic Blue: `LEDBLE`, `LEDBlue`
- MR Star: `GATT--DEMO`, `GATT-DEMO`
- LEDnet / Zengge Bluetooth: `IOTBT…`, `IOTWF…`, `LEDnetWF…`
- Wi-Fi Magic Home / Zengge: local protocol, port 5577

The advertised name is only a hint. After a Bluetooth connection, the protocol is chosen from the GATT services.

## Documentation

- [Build the APK](docs/build.md)
- [Protocols](docs/protocols.md)
- [Releases](releases/README.md)
