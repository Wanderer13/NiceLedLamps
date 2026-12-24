# Releases

Install packages for Nice LED Lamps.

| Version | File |
| --- | --- |
| 1.3.1 | [nice-led-lamps-1.3.1.apk](nice-led-lamps-1.3.1.apk) |
| 1.3.0 | [nice-led-lamps-1.3.0.apk](nice-led-lamps-1.3.0.apk) |
| 1.2.0 | [nice-led-lamps-1.2.0.apk](nice-led-lamps-1.2.0.apk) |
| 1.1.0 | [nice-led-lamps-1.1.0.apk](nice-led-lamps-1.1.0.apk) |

Copy the APK to the phone and open it, or install it over USB:

```powershell
adb install -r releases/nice-led-lamps-1.3.1.apk
```

Version 1.3.1 fixes colors, flicker, and dropped LEDs on every supported lamp family. It adds color-order calibration, IOTBT LED count with a manual override, a paint preview, per-lamp write queues, and a repeated MR Star frame. Pace, Tree, Snow, and Holly now run on every family. Build notes are in [docs/build.md](../docs/build.md).
