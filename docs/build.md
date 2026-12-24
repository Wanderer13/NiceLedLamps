# Build the APK

## Environment

Install Flutter, JDK 17, and the Android SDK. On Windows the SDK is usually in `%LOCALAPPDATA%\Android\Sdk`.

Flutter 3.50 builds Android with `compileSdk` 36, so the SDK needs platforms `android-35` and `android-36`. Android SDK licenses must also be accepted.

The app sets `targetSdk` to 31, which still lets it read the local neighbor table. The Devices tab sends a small packet to every address through `wlan0` itself (`SO_BINDTODEVICE`, in `arp_lookup.c`) and then reads that table, so it works beside a VPN and finds computers that ignore ping. Without a VPN it also asks for names over LLMNR, mDNS, NetBIOS, and SSDP. This APK is meant for local install, not Google Play.

Check the toolchain:

```powershell
flutter doctor
```

If `flutter` is not found, add the Flutter `bin` folder to PATH for the current window.

On Windows, if the Pub cache and this project are on different drives, keep `kotlin.incremental=false` in `android/gradle.properties`.

## Project checks

From the project root:

```powershell
flutter pub get
flutter analyze
flutter test
```

## Infrared remote library

`assets/ir_remotes.json` is committed, so a normal build does not need this step. To rebuild it:

```powershell
git clone https://github.com/Lucaslhm/Flipper-IRDB.git $env:TEMP\flipper-irdb
dart run tool/build_ir_library.dart $env:TEMP\flipper-irdb
```

## Release APK

From the project root:

```powershell
flutter build apk --release
```

Flutter writes the APK to `build/app/outputs/flutter-apk/app-release.apk`.

Published packages live in `releases/`. The current package is `releases/nice-led-lamps-1.6.0.apk`.

The release build is currently signed with the debug key, which is enough to install it on your own phone.

Every mode is played by the lamp, so it keeps going after you leave or close the app. **Show status icon** only keeps the Bluetooth link open in the background. If the link drops, the app looks for saved garlands about every 30 seconds and restores their light when they are back.

The Android application id is `com.niceledlamps`. The target SDK is 31. The app version is 1.6.0.

## Install on a phone

Enable USB debugging and connect the phone.

```powershell
adb devices
adb install -r releases/nice-led-lamps-1.6.0.apk
```

You can also copy the APK to the phone and open it, after allowing installs from that source. After it is installed, the app runs on the phone by itself and does not need USB or the computer.

## Phone permissions

On first launch the app asks for Bluetooth. Allow that prompt, then allow location or nearby-device prompts if the phone shows them. On Android 11 and older, BLE scanning also needs location.

The GitHub repository contains the source and the APK in `releases/`. Build the APK, or copy `releases/nice-led-lamps-1.6.0.apk` onto the phone and install it.

Wi-Fi lamps and the network device list need the phone to be on the same Wi-Fi network. The lamps do not need internet access.
