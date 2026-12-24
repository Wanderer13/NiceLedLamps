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

Built-in effects of ELK-BLEDOM start at `0x87`. Solid colors use the RGB color command, not modes `0x80`–`0x86`.

MELK controllers use the same frames with their own effect numbers:

| Action | Frame |
| --- | --- |
| Effect 0–212 | `7E 05 03 id 06 FF FF 00 EF` |
| Scene 1–28 | `7E 05 31 id 07 FF FF 01 EF` |

They have no custom palette and send no state back. Do not send the point count or pin order commands: the lamp stores them permanently.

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
| LED paint | `E1 0D motion direction density speed 00` then packed hue/sat, value, `64`, and an LED mask. Not used since 1.4.0 |
| State query | `EA 81 8A 8B`. Byte 6 is power (`23` on), byte 7 the kind of light (`24` color, `25` effect, `66` paint), byte 8 the effect, bytes 17–18 LEDs per segment, byte 23 the segment count |
| Effect | `E1 01 00 brightness mode variant direction density speed 00 A1 00 00 00 count` then `A1 hueSat value` per color |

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

## Modes

The phone sends one command and the lamp animates it. Nothing is streamed, so a mode cannot flicker with the Bluetooth link. The mapping is in `lib/patterns/lamp_modes.dart`.

| Mode | IOTBT `E1 01` mode | MELK |
| --- | --- | --- |
| Pace | 7, the chosen colors | effect 103 |
| Holly | 7, red and green | effect 169 |
| Rainbow | 3 | effect 3 |
| Fade | 8 | effect 199 |
| Wave | 1 | effect 83 |
| Rush | 6 | effect 77 |
| Breath | 9, the chosen color | scene 21 |
| Strobe | 11, the chosen color | effect 196 |
| Sparkle | 12, the chosen color | scene 8 |
| Twinkle | 13, the chosen color | scene 20 |
| Candle | 13, warm palette | scene 4 |
| Disco | 10 | scene 10 |
| Neon | 5 | effect 212 |
| Comet | 17 | effect 23 |
| Tree | 12, tree palette | scene 13 |
| Snow | 13, snow palette | scene 23 |

ELK-BLEDOM, Triones, and Magic Blue light as one piece, so they use the closest built-in fade, jump, or strobe. Magic Home stores a palette with the `51` command where a mode has its own colors. MR Star uses its numbered effects.

Each lamp has one sender that always sends the latest wanted state. Changes made while a write is on its way are merged, with at least 150 ms between updates. A write times out after 2 seconds, shows an error, and does not hold back the next change. Bluetooth operations are queued per lamp.

Color writes use the lamp’s color order (`RGB` by default, or `GRB`, `BGR`, and the other three). Apply that remap before HSV packing on LEDnet and MR Star. White works on every family: RGB-only strips get RGB white, and lamps with a W LED use that channel.
