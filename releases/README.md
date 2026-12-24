# Releases

Install packages for Nice LED Lamps.

| Version | File |
| --- | --- |
| 1.6.0 | [nice-led-lamps-1.6.0.apk](nice-led-lamps-1.6.0.apk) |
| 1.5.0 | [nice-led-lamps-1.5.0.apk](nice-led-lamps-1.5.0.apk) |
| 1.4.0 | [nice-led-lamps-1.4.0.apk](nice-led-lamps-1.4.0.apk) |
| 1.3.2 | [nice-led-lamps-1.3.2.apk](nice-led-lamps-1.3.2.apk) |
| 1.3.1 | [nice-led-lamps-1.3.1.apk](nice-led-lamps-1.3.1.apk) |
| 1.3.0 | [nice-led-lamps-1.3.0.apk](nice-led-lamps-1.3.0.apk) |
| 1.2.0 | [nice-led-lamps-1.2.0.apk](nice-led-lamps-1.2.0.apk) |
| 1.1.0 | [nice-led-lamps-1.1.0.apk](nice-led-lamps-1.1.0.apk) |

Copy the APK to the phone and open it, or install it over USB:

```powershell
adb install -r releases/nice-led-lamps-1.6.0.apk
```

Version 1.6.0 keeps separate settings for every mode and adds your own modes, for the whole garland or, on IOTBT garlands, for groups of LEDs and single LEDs.

Version 1.5.0 adds an infrared remote for garlands without Bluetooth or Wi-Fi, on phones with an IR blaster. Bluetooth and Wi-Fi lamps work as in 1.4.0.

Version 1.4.0 lets the lamp play every mode from one command instead of streaming colors from the phone, sends only the latest change so modes no longer get stuck, stops saved garlands that are off from blocking the list, and lists Wi-Fi devices while a VPN is on. Build notes are in [docs/build.md](../docs/build.md).
