# Releases

Install packages for Nice LED Lamps.

| Version | File |
| --- | --- |
| 1.2.0 | [nice-led-lamps-1.2.0.apk](nice-led-lamps-1.2.0.apk) |
| 1.1.0 | [nice-led-lamps-1.1.0.apk](nice-led-lamps-1.1.0.apk) |

Copy the APK to the phone and open it, or install it over USB:

```powershell
adb install -r releases/nice-led-lamps-1.2.0.apk
```

Version 1.2.0 makes Pace a moving color line on LEDnet / IOTBT garlands, including when Bluetooth still uses the default packet size. Several single-color lamps can share that line. The app restores the last mode, Pace colors, brightness, and speed after a reconnect. The Devices tab looks harder for sleeping computers on the same Wi-Fi network. **Show status icon** hides the keep-alive lamp in the Android status bar. Build notes are in [docs/build.md](../docs/build.md).
