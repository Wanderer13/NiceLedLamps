# Releases

Install packages for Nice LED Lamps.

| Version | File |
| --- | --- |
| 1.4.0 | [nice-led-lamps-1.4.0.apk](nice-led-lamps-1.4.0.apk) |
| 1.3.2 | [nice-led-lamps-1.3.2.apk](nice-led-lamps-1.3.2.apk) |
| 1.3.1 | [nice-led-lamps-1.3.1.apk](nice-led-lamps-1.3.1.apk) |
| 1.3.0 | [nice-led-lamps-1.3.0.apk](nice-led-lamps-1.3.0.apk) |
| 1.2.0 | [nice-led-lamps-1.2.0.apk](nice-led-lamps-1.2.0.apk) |
| 1.1.0 | [nice-led-lamps-1.1.0.apk](nice-led-lamps-1.1.0.apk) |

Copy the APK to the phone and open it, or install it over USB:

```powershell
adb install -r releases/nice-led-lamps-1.4.0.apk
```

Version 1.4.0 lets the lamp play every mode from one command instead of streaming colors from the phone, sends only the latest change so modes no longer get stuck, stops saved garlands that are off from blocking the list, and lists Wi-Fi devices while a VPN is on. Build notes are in [docs/build.md](../docs/build.md).
