# Build the APK

## Environment

On this machine Flutter is installed in `D:\flutter`, JDK 17 is already available, and the Android SDK is in `%LOCALAPPDATA%\Android\Sdk`.

Flutter 3.50 builds Android with `compileSdk` 36, so the SDK needs platforms `android-35` and `android-36`. Android SDK licenses must also be accepted.

The app sets `targetSdk` to 31. Android still lets that target read the local neighbor table, which is how the Devices tab lists computers that ignore ping and other probes. This APK is meant for local install, not Google Play.

Check the toolchain:

```powershell
$env:Path = "D:\flutter\bin;" + $env:Path
flutter doctor
```

If `flutter` is not found, add `D:\flutter\bin` to PATH for the current window.

## Project checks

```powershell
cd D:\work\nicegames\projects\niceledlamps\project
flutter pub get
flutter analyze
flutter test
```

## Release APK

```powershell
cd D:\work\nicegames\projects\niceledlamps\project
flutter build apk --release
```

Output:

`D:\work\nicegames\projects\niceledlamps\project\build\app\outputs\flutter-apk\app-release.apk`

The release build is currently signed with the debug key, which is enough to install it on your own phone.

While garlands are kept, the app shows a foreground notification. Leaving the app does not release them. If the phone leaves the room or Bluetooth is turned off, the live link drops, the garland keeps its last light, and the app reconnects when it can reach the garland again. Force-stop ends the live link. The next launch reconnects the saved garlands.

The Android application id is `com.niceledlamps`. The target SDK is 31.

## Install on a phone

Enable USB debugging and connect the phone.

```powershell
adb devices
adb install -r D:\work\nicegames\projects\niceledlamps\project\build\app\outputs\flutter-apk\app-release.apk
```

You can also copy the APK to the phone and open it, after allowing installs from that source. After it is installed, the app runs on the phone by itself and does not need USB or the computer.

## Phone permissions

On first launch the app asks for Bluetooth. Allow that prompt, then allow location or nearby-device prompts if the phone shows them. On Android 11 and older, BLE scanning also needs location.

The GitHub repository contains the source, not the APK. Build the APK, or copy `app-release.apk` onto the phone and install it.

Wi-Fi lamps and the network device list need the phone to be on the same Wi-Fi network. The lamps do not need internet access.
