# Nice LED Lamps

Phone app for Chinese LED lamps and garlands.

## What it does

- Searches for garlands as soon as the app opens
- Lets you tap a garland, then tap a rhythm
- Connects several lamps at once, up to 6 Bluetooth connections
- Plays every mode on the lamp itself: the app sends one command and the lamp animates it, also after you close the app
- Can keep the Bluetooth link while you are outside the app, with a status-bar lamp you can hide
- Keeps those garlands saved if you leave the room or turn Bluetooth off, and reconnects them when the phone can reach them again
- Restores the last light, mode, Pace colors, brightness, and speed after a reconnect
- Shows a short mode list, including Wave, Rush, Disco, Twinkle, Comet, Neon, Pace, Tree, Snow, and Holly
- Calibrates color order per lamp, with Red / Green / Blue tests, under **Lamp settings**
- Shows IOTBT LED count, with a manual override, and a preview of the colors for Pace, Tree, Snow, and Holly
- Keeps Brightness and Speed at the top of the controls
- Applies Brightness and Speed while the slider moves
- Shows the color controls only when the selected mode needs a color
- Shows White on every connected garland
- Lets you add a Bluetooth lamp that the scan did not list as a garland
- Keeps other Bluetooth devices and Wi-Fi network clients on a second tab
- Can also find Magic Home Wi-Fi lamps on the same network, or connect one by IP
- Lists Wi-Fi devices even while a VPN is on, and says what the VPN blocks

## How to use it

Install the Android APK on the phone, then:

1. Turn the garlands on and enable Bluetooth on the phone.
2. Open the app and allow Bluetooth.
3. On the **Garlands** tab, wait for the list and tap a garland. **Show status icon** keeps the Bluetooth link while you are outside the app; modes play on the lamp whether it is on or off. If you walk out of range or turn Bluetooth off, the garland keeps its last light and the app keeps it saved. It reconnects and restores the light, mode, Pace colors, brightness, and speed when the garland is back in range. Disconnect is the way to release a garland.
4. Set **Brightness** and **Speed**, then tap a mode. It starts on the selected garland only. On an IOTBT garland, Pace moves your list of 2 to 12 colors along the LEDs: tap a color slot and pick a new color, or use Add color and Remove color. MELK, ELK, and Triones lamps have their own fixed Pace colors, and the app says so under the modes. Magic Home steps through your colors on the whole lamp.
5. Modes that choose their own colors do not ask for one. If Red lights green, open **Lamp settings**, tap Red / Green / Blue, and pick the order that matches the strip. On an IOTBT garland, **LED count** is there too; it only affects the preview.
6. If a Bluetooth lamp is missing from the garland list, open **Add a Bluetooth lamp** and tap the device. If a Wi-Fi lamp is missing, open **Add a Wi-Fi lamp**, enter its IP, and connect.
7. Open the **Devices** tab to see other nearby Bluetooth devices and the devices on the current Wi-Fi network, including computers that ignore ping. A device that answers on the Magic Home port is marked as a Wi-Fi lamp and added to the Garlands tab.

## With a VPN on

A VPN takes over this app's network traffic. The Devices tab still lists Wi-Fi devices by address, but without names, and Wi-Fi lamps cannot be controlled. To allow that in AmneziaVPN, open the app split tunneling settings, exclude Nice LED Lamps, and reconnect the VPN. Bluetooth garlands are not affected.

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
