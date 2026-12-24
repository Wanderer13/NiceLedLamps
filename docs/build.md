# Build the APK

## Environment

Install Flutter, JDK 17, and the Android SDK. On Windows the SDK is usually in `%LOCALAPPDATA%\Android\Sdk`.

Flutter 3.50 builds Android with `compileSdk` 36, so the SDK needs platforms `android-35` and `android-36`. Android SDK licenses must also be accepted.

The app sets `targetSdk` to 31. Android still lets that target try the local neighbor table. The Devices tab also lists computers from ping, TCP, refused ports, LLMNR, mDNS, NetBIOS, and SSDP, so a laptop can appear even when ARP is hidden. This APK is meant for local install, not Google Play.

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

## Release APK

From the project root:

```powershell
flutter build apk --release
```

Flutter writes the APK to `build/app/outputs/flutter-apk/app-release.apk`.

Published packages live in `releases/`. The current package is `releases/nice-led-lamps-1.3.2.apk`.

The release build is currently signed with the debug key, which is enough to install it on your own phone.

On LEDnet / IOTBT, Pace, Tree, Snow, and Holly are stored on the lamp, so they keep playing after you leave or close the app. While **Show status icon** is on, the app shows a foreground notification and keeps the other phone rhythms running after you leave the app. Turn that switch off to hide the status-bar lamp; those phone rhythms may then pause until the app is opened again. If the phone leaves the room or Bluetooth is turned off, the live link drops, the garland keeps its last light, and the app reconnects and restores the saved mode when it can reach the garland again. Force-stop ends the live link. The next launch reconnects the saved garlands.

The Android application id is `com.niceledlamps`. The target SDK is 31. The app version is 1.3.2.

## Install on a phone

Enable USB debugging and connect the phone.

```powershell
adb devices
adb install -r releases/nice-led-lamps-1.3.2.apk
```

You can also copy the APK to the phone and open it, after allowing installs from that source. After it is installed, the app runs on the phone by itself and does not need USB or the computer.

## Phone permissions

On first launch the app asks for Bluetooth. Allow that prompt, then allow location or nearby-device prompts if the phone shows them. On Android 11 and older, BLE scanning also needs location.

The GitHub repository contains the source and the APK in `releases/`. Build the APK, or copy `releases/nice-led-lamps-1.3.2.apk` onto the phone and install it.

Wi-Fi lamps and the network device list need the phone to be on the same Wi-Fi network. The lamps do not need internet access.
