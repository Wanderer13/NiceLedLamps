# Nice LED Lamps

Phone app for Chinese LED lamps and garlands.

## What it does

- Searches for garlands as soon as the app opens
- Lets you tap a garland, then tap a rhythm
- Connects several lamps at once, up to 6 Bluetooth connections
- Plays every mode on the lamp itself: the app sends one command and the lamp animates it, also after you close the app
- Can keep the Bluetooth link while you are outside the app, with a status-bar lamp you can hide
- Keeps those garlands saved if you leave the room or turn Bluetooth off, and reconnects them when the phone can reach them again
- Keeps separate brightness, speed, colors, and options for every mode, as far as the lamp supports them
- Lets you make your own modes for the whole garland, for groups of LEDs, or for each LED
- Restores the last light, mode, and mode settings after a reconnect
- Shows a short mode list, including Wave, Rush, Disco, Twinkle, Comet, Neon, Pace, Tree, Snow, and Holly
- Calibrates color order per lamp, with Red / Green / Blue tests, under **Lamp settings**
- Shows IOTBT LED count, with a manual override, and a preview of the colors for Pace, Tree, Snow, and Holly
- Keeps Brightness and Speed at the top of the controls
- Applies Brightness and Speed while the slider moves
- Shows only the controls that work for the selected mode on the selected lamp
- Shows White on every connected garland
- Lets you add a Bluetooth lamp that the scan did not list as a garland
- Keeps other Bluetooth devices and Wi-Fi network clients on a second tab
- Can also find Magic Home Wi-Fi lamps on the same network, or connect one by IP
- Lists Wi-Fi devices even while a VPN is on, and says what the VPN blocks. The Google Play version finds fewer of them; see [Two versions](#two-versions)
- Works as an infrared remote for garlands without Bluetooth or Wi-Fi, on phones with an IR blaster

## How to use it

Install the app from Google Play once it is published there, or the [local APK](releases/README.md), then:

1. Turn the garlands on and enable Bluetooth on the phone.
2. Open the app and allow Bluetooth.
3. On the **Garlands** tab, wait for the list and tap a garland. **Show status icon** keeps the Bluetooth link while you are outside the app; modes play on the lamp whether it is on or off. If you walk out of range or turn Bluetooth off, the garland keeps its last light and the app keeps it saved. It reconnects and restores the light, mode, and mode settings when the garland is back in range. Disconnect is the way to release a garland; it also forgets the settings of its modes, but not the modes you made.
4. Tap a mode, then set its **Brightness** and **Speed**. It starts on the selected garland only and remembers its own settings; see [Mode settings](#mode-settings). On an IOTBT garland, Pace moves your list of 2 to 12 colors along the LEDs: tap a color slot and pick a new color, or use Add color and Remove color. MELK, ELK, and Triones lamps have their own fixed Pace colors, and the app says so under the modes. Magic Home steps through your colors on the whole lamp.
5. If Red lights green, open **Lamp settings**, tap Red / Green / Blue, and pick the order that matches the strip. On an IOTBT garland, **LED count** is there too. It sets the length of the preview and of modes you paint LED by LED.
6. If a Bluetooth lamp is missing from the garland list, open **Add a Bluetooth lamp** and tap the device. If a Wi-Fi lamp is missing, open **Add a Wi-Fi lamp**, enter its IP, and connect.
7. Open the **Devices** tab to see other nearby Bluetooth devices and the devices on the current Wi-Fi network, including computers that ignore ping. A device that answers on the Magic Home port is marked as a Wi-Fi lamp and added to the Garlands tab.

## Mode settings

Each mode keeps its own settings for each garland. A mode you have not adjusted plays at the current brightness and speed. **Reset** puts a mode back to its usual look, full brightness, and 60% speed.

| Lamp | Brightness | Colors | Options |
| --- | --- | --- | --- |
| IOTBT, LEDnet | yes | up to 12 in every mode | direction, style, and density, depending on the mode |
| Magic Home Wi-Fi | yes | up to 12, or 8 in Breath, Strobe, Sparkle, and Twinkle | smooth, jump, or flash |
| MR Star | yes | fixed | direction in running modes |
| MELK | yes | fixed | none |
| ELK | yes | one, in Breath, Strobe, Sparkle, and Twinkle | none |
| Triones, Magic Blue | no | one, in Breath, Strobe, Sparkle, and Twinkle | none |

ELK, Triones, and Magic Blue have seven built-in colors and use the closest one. Speed works on every lamp.

## Your own modes

Tap **New mode** under **My modes**. Changes show on the garland right away, and going back without saving restores the earlier light.

- **Whole garland** plays one of the animations with your colors, speed, brightness, and options. Lamps with fixed colors keep them, so there you save the animation with its speed and brightness.
- **LED groups** and **Each LED** are for IOTBT and LEDnet garlands. Pick a color, tap the groups or LEDs to paint them, and choose Still, Run, Twinkle, or Breathe. A mode holds up to 12 colors. A dark LED is sent at the lowest level and may still glow faintly.

Own modes are shared by all garlands that can play them. If the last LEDs stay dark, set the right **LED count** under **Lamp settings**.

## Garlands with only an infrared remote

The phone needs a built-in IR blaster. Without one, the app says so and the Bluetooth and Wi-Fi parts work as usual. Radio remotes, which work without aiming, are not supported.

1. On the **Garlands** tab, open **Add an IR garland**.
2. Turn the garland on with its own remote and point the top edge of the phone at its receiver from about 1 m.
3. Tap **Find my remote** and answer whether the garland reacted. You can also pick a remote by brand or number of keys.
4. Try the buttons, then save the remote. It appears under **IR garlands**. Hold a brightness or speed button to repeat it.

If no remote matches, **Discover buttons** sends every code of an address one by one, and you name the ones that work. **Paste an .ir file** reads a Flipper remote file. A saved remote's menu can rename, delete, and add buttons, which helps with the **Garland keypad** whose keys are only numbered.

Infrared is one-way. The app shows the last button it sent, not the state of the garland, and offers only the colors and steps of the original remote.

## With a VPN on

A VPN takes over this app's network traffic. The Devices tab still lists Wi-Fi devices by address, but without names, and Wi-Fi lamps cannot be controlled. To allow that in AmneziaVPN, open the app split tunneling settings, exclude Nice LED Lamps, and reconnect the VPN. Bluetooth garlands are not affected.

A Wi-Fi lamp must be on the same network as the phone.

A lamp usually accepts only one Bluetooth connection. Close the vendor app before connecting here.

The LD-20 garland uses the MR Star app and appears in a Bluetooth scan as `GATT--DEMO`, not as the article number on the box.

## Two versions

Google Play requires a newer Android target, which hides the phone's list of network neighbors from apps. So there are two versions:

- **Google Play:** the Devices tab misses devices that do not answer, such as computers that ignore ping. **Show status icon** is off until you turn it on. With a VPN on, only devices with common open ports are listed.
- **Local APK**, called Nice LED Lamps Local on the phone: the full device list, as described here.

Lamps, modes, and infrared remotes work the same in both. The two apps do not share saved garlands and modes.

## Supported families

- ELK / Lotus Lantern: `ELK-BLEDOM`, `ELK-BLEDDM`, `MELK-`, and similar names
- Triones / Happy Lighting: `Triones`, `QHM`, `Dream-`, `LD-`
- Magic Blue: `LEDBLE`, `LEDBlue`
- MR Star: `GATT--DEMO`, `GATT-DEMO`
- LEDnet / Zengge Bluetooth: `IOTBT…`, `IOTWF…`, `LEDnetWF…`
- Wi-Fi Magic Home / Zengge: local protocol, port 5577
- Infrared: common 6, 9, 13, 21, 24, 40, and 44-key remotes, and the brands listed in the app

The advertised name is only a hint. After a Bluetooth connection, the protocol is chosen from the GATT services.

## Documentation

- [Build the app](docs/build.md)
- [Publish on Google Play](store/play-console.md)
- [Privacy policy](docs/privacy.md)
- [Protocols](docs/protocols.md)
- [Releases](releases/README.md)
