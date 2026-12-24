# Lamp protocols

The Bluetooth name is only a hint for the search list. After connection, the family is chosen from GATT:

1. Name `GATT--DEMO` / `GATT-DEMO`, or advertised service `2022` — MR Star
2. Service `FFF0` or characteristic `FFF3` — ELK
3. Service `FFD5` or characteristic `FFD9` — Triones
4. Service `FFE5` or characteristic `FFE9` — Magic Blue
5. Service `FFFF`, characteristic `FF01`, or a Zengge advertisement `5A00`–`5EFF` — LEDnet

This order matters because the name `LEDBLE` appears in more than one family, and MR Star uses the same `FFF0` service as ELK.

## ELK / Lotus Lantern

- Service: `0000fff0-0000-1000-8000-00805f9b34fb`
- Write: `0000fff3-0000-1000-8000-00805f9b34fb`
- Frame: `7E LEN CMD P1 P2 P3 P4 P5 EF`

| Action | Frame |
| --- | --- |
| Power on | `7E 04 04 01 00 01 FF 00 EF` |
| Power off | `7E 04 04 00 00 00 FF 00 EF` |
| Color | `7E 07 05 03 R G B 10 EF` |
| Brightness 0–100 | `7E 04 01 level FF FF FF 00 EF`, plus MELK `7E 04 01 level FF 00 FF 00 EF` and ELK `7E 00 01 level FF FF 00 00 EF` |
| Speed 0–100 | `7E 04 02 speed FF FF FF 00 EF` |
| Mode | `7E 05 03 mode 03 FF FF 00 EF` |

Built-in lamp effects start at `0x87`. Solid colors use the RGB color command, not modes `0x80`–`0x86`. The app uses phone modes for the shared control list.

If the name contains the literal `ELK-*`, commands `0x01`, `0x03`, and `0x04` are sent encrypted: the header becomes `AA … 55`, and the frame grows from 9 to 21 bytes. Ordinary `ELK-BLEDOM` lamps do not use that encryption.

Search names: `ELK-`, `ELK~`, `MELK`, `LED LIGHT STRIP`, `XSL-`, `Lotus`, `BLEDOM`.

## Triones / Happy Lighting

- Service: `FFD5`
- Write: `FFD9`

| Action | Frame |
| --- | --- |
| Power on | `CC 23 33` |
| Power off | `CC 24 33` |
| Color | `56 R G B 00 F0 AA` |
| White | `56 00 00 00 W 0F AA` |
| Mode | `BB mode delay 44` |

Modes: `0x25`–`0x38`. Mode delay: 1 is fast, 31 is slow.

Brightness for this family scales RGB. There is no separate brightness command.

Search names: `Triones`, `QHM`, `Dream-`, `QLAMP`, `LEDnet`, `LD-`, `Light-`, `Dimmer`, `BRGlight`.

## Magic Blue

- Service: `FFE5`
- Write: `FFE9`

The commands are the same as Triones: `CC`, `56`, `BB`.

Search names: `LEDBLE`, `LEDBlue`.

## MR Star

Garlands that ship with the MR Star app, including article `LD-20`, usually advertise as `GATT--DEMO` rather than the article number on the box.

- Advertised service: `2022`
- GATT service: `FFF0`
- Write: `FFF3`
- Frame: `BC OP LEN ARGS 55`

| Action | Frame |
| --- | --- |
| Power on | `BC 01 01 01 55` |
| Power off | `BC 01 01 00 55` |
| Color | `BC 04 06 H H S S 00 00 55`, hue 0–360 and saturation 0–1000 |
| Brightness | `BC 05 06 level level 00 00 00 00 55`, level 0–1000. Pattern colors send brightness × RGB value, and each MR Star frame is repeated once. |
| Mode | `BC 06 02 id id 55` |
| Speed | `BC 08 01 speed 55` |

## LEDnet / Zengge Bluetooth

Names such as `IOTBTE41`, `IOTWF…`, and `LEDnetWF…` are LED controllers. They often stay silent in a plain name filter because the useful identity is in manufacturer data `0x5A00` and service data, not in a lamp-like name.

- GATT service: `FFFF`
- Write: `FF01`
- Notify: `FF02`
- Transport header: `00 SEQ 80 00 LEN_H LEN_L (LEN+1) FAMILY`, family `0x0B` for commands

This unit uses the segment command set:

| Action | Payload |
| --- | --- |
| Power on | `3B 23 00 00 00 00 00 00 00 32 00 00` plus checksum |
| Power off | `3B 24 …` plus checksum |
| Solid color | `E1 03 00 14 00 00 14` then 20 entries of `A1 hueSat brightness` |
| Segment colors | the same `E1 03` frame, with a separate hue, saturation, and brightness for each segment |
| LED paint | `E1 0D motion direction density speed 00` then packed hue/sat, value, `64`, and an LED mask |
| State query | `EA 81 8A 8B`. Bytes 17–18 are LEDs per segment; byte 23 is the segment count |
| Scene | `E1 01 00 brightness mode variant direction density speed 00 A1 00 00 00 count` plus palette |

Hue and saturation share two bytes: `(hue << 7) | saturation`. Brightness is 0–100. A color write needs a negotiated MTU large enough for the 95-byte frame.

## Magic Home / Zengge, Wi-Fi

The cloud is not used.

- Discovery: UDP port `48899`, repeated broadcasts of `HF-A11ASSISTHREAD`
- Reply: `IP,MAC,model,...`
- Control: TCP port `5577`
- Checksum: sum of the frame bytes modulo 256

| Action | Frame before checksum |
| --- | --- |
| Power on | `71 23 0F` |
| Power off | `71 24 0F` |
| RGBW color | `31 R G B W F0 0F` |
| RGBWW color | `31 R G B W W2 F0 0F` |
| White | `31 00 00 00 W 0F 0F` |
| Mode | `61 pattern delay 0F` |
| Custom pattern | `51 R G B` then `00 R G B` for more colors, padded with `00 01 02 03`, then delay, transition, `FF 0F` |
| Addressable pixels | models `0xA1`–`0xA7`; strip setting query `63 12 21 36` |
| State | `81 8A 8B 96` |

The color-command length comes from the model byte in the state reply. Models `0x07`, `0x25`, `0x27`, and `0x35` use a 9-byte frame. Other and unknown models use an 8-byte frame.

The controller accepts one TCP connection. Modes match Zengge: `0x25`–`0x38`.

## Phone rhythms

Rainbow, breath, strobe, candle, fade, wave, sparkle, rush, disco, twinkle, comet, neon, pace, tree, snow, and holly run on every supported family. On lamps that only take one color, the phone sends that color on a timer set by Speed, never faster than the 50 ms Bluetooth write gap. Each lamp has its own write queue. If a tick is skipped, the latest color is sent on the next free slot. Each Bluetooth write times out after 2 seconds so a hung packet cannot freeze later mode changes. On LEDnet / IOTBT, Pace, Tree, Snow, and Holly paint each LED with `E1 0D` while motion is still, then re-send every color group with the target motion, so the effect keeps running after the phone sleeps or the app is closed. Steady, White, and phone rhythms leave paint by painting every LED still, then sending `E1 03`. Speed shortens those phone timers across the whole slider and sends the lamp motion value from the slider itself. The Devices tab lists a Wi-Fi client when ping, TCP, a refused TCP port, LLMNR, mDNS, NetBIOS, or SSDP answers, even if the neighbor table is empty.

Color writes use the lamp’s color order (`RGB` by default, or `GRB`, `BGR`, and the other four). Apply that remap before HSV packing on LEDnet and MR Star. Breath, strobe, sparkle, twinkle, and pace use the selected colors. Rainbow, candle, fade, wave, rush, disco, comet, neon, tree, snow, and holly choose their own colors. Purple is sent as RGB `(180, 0, 255)`.

Pace walks the chosen color list. The default chase is green, yellow, orange, red, purple, and blue. The list can hold 2 to 12 colors. On LEDnet the app reads the LED count from the `EA 81` state reply, retries that query, and allows a manual override. Pace paints bands of the chosen colors, with a short blend at the joins, then starts flowing-water motion. If the lamp reports more than one segment and paint does not stick, the app falls back to the 20-segment `E1 03` line. Several connected single-color lamps form one line, each lamp taking the next palette color. One single-color lamp cycles the chosen colors on the whole strip, because those protocols set one color for the lamp. MR Star starts a firmware flowing chase. Magic Home stores the Pace colors as a custom pattern. Addressable Magic Home models store a moving palette on the controller.

Tree paints a green LED picture with red, gold, and warm-white ornaments and uses twinkle flicker. Snow paints a visible blue-white base with brighter white and ice-blue LEDs and uses twinkle breathe. Holly paints repeating red and green LED bands and uses flowing water. One-color lamps keep those looks as whole-strip phone rhythms. White works on every family: RGB-only strips get RGB white, and lamps with a W LED use that channel.
