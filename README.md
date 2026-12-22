# Nice LED Lamps

Phone app for Chinese LED lamps and garlands.

## What it does

- Searches for garlands as soon as the app opens
- Lets you tap a garland, then tap a rhythm
- Connects several lamps at once, up to 6 Bluetooth connections
- Keeps extra choices, such as brightness, lamp scenes, and exact RGB, under More
- Shows the color controls only when the selected rhythm needs a color
- Keeps other Bluetooth devices and Wi-Fi network clients on a second tab
- Can also find Magic Home Wi-Fi lamps on the same network, or connect one by IP

## How to use it

1. Turn the garlands on and enable Bluetooth on the phone.
2. Open the app and allow Bluetooth.
3. On the **Garlands** tab, wait for the list and tap a garland.
4. Tap a rhythm. Rainbow, candle, and the other phone rhythms that choose their own colors do not ask for a color.
5. Choose **Own color**, or a rhythm such as breath or strobe, when you want to set a color.
6. Open **More** or **More options** for brightness, speed, lamp scenes, exact RGB, and a Wi-Fi lamp IP.
7. Open the **Devices** tab to see other nearby Bluetooth devices and clients of the current Wi-Fi network, including computers that ignore ping.

A Wi-Fi lamp must be on the same network as the phone. If discovery misses it, open **More**, enter its IP, and connect.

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
