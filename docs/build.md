# Build the app

There are two builds of the same code:

| Build | Application id | Target SDK | Signed with | For |
| --- | --- | --- | --- | --- |
| `play` | `com.niceledlamps` | 36 | upload key | Google Play |
| `local` | `com.niceledlamps.local` | 31 | debug key | your own phone |

`local` is the default for `flutter run` and `flutter build`. Both can be installed side by side. A lamp usually accepts one Bluetooth connection, so do not connect the same garland from both.

What the Play build does differently:

- The Devices tab cannot read the neighbor table, so devices that ignore every probe are missing. Magic Home lamps are still found on port 5577.
- **Show status icon** is off until the user turns it on.
- It does not ask for a battery exemption, and asks for location only on Android 11 and older.

## Environment

Install Flutter, JDK 17, and the Android SDK. On Windows the SDK is usually in `%LOCALAPPDATA%\Android\Sdk`.

Flutter 3.50 builds Android with `compileSdk` 36, so the SDK needs platforms `android-35` and `android-36`. Android SDK licenses must also be accepted.

The local build sets `targetSdk` to 31, which still lets it read the local neighbor table. The Devices tab sends a small packet to every address through `wlan0` itself (`SO_BINDTODEVICE`, in `arp_lookup.c`) and then reads that table, so it works beside a VPN and finds computers that ignore ping. Without a VPN it also asks for names over LLMNR, mDNS, NetBIOS, and SSDP. Google Play requires target SDK 36, where Android hides that table.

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

## Local APK

From the project root:

```powershell
flutter build apk --release --flavor local
```

Flutter writes the APK to `build/app/outputs/flutter-apk/app-local-release.apk`.

Published packages live in `releases/`. The current package is `releases/nice-led-lamps-local-1.7.0.apk`. It is signed with the debug key, which is enough to install it on your own phone.

## Google Play bundle

The upload key is described in `android/key.properties`, which git ignores:

```properties
storeFile=C:/path/outside/the/repo/upload-keystore.jks
storePassword=...
keyAlias=upload
keyPassword=...
```

Back up the keystore and this file. Never commit them: the repository is public. Without the file the bundle is built unsigned, and Google Play refuses it.

Raise the number after `+` in `version` in `pubspec.yaml` for every upload, then:

```powershell
flutter build appbundle --release --flavor play
```

Flutter writes the bundle to `build/app/outputs/bundle/playRelease/app-play-release.aab`. The first upload is made by hand in Play Console. Texts, graphics, and form answers are in [store/play-console.md](../store/play-console.md).

Later uploads can use a service account that may release this app only:

```powershell
pip install google-auth requests
python tool/publish_play.py --key C:/path/outside/the/repo/service-account.json
```

This checks the upload with Google and publishes nothing. Add `--commit` to release it to internal testing, and `--track` for another track. Edit `store/en-US/release_notes.txt` first.

`tool/make_store_graphics.py` draws the store icon and feature graphic.

## In the background

Every mode is played by the lamp, so it keeps going after you leave or close the app. **Show status icon** only keeps the Bluetooth link open in the background. If the link drops, the app looks for saved garlands about every 30 seconds and restores their light when they are back.

The app version is 1.7.0.

## Install on a phone

Enable USB debugging and connect the phone.

```powershell
adb devices
adb install -r releases/nice-led-lamps-local-1.7.0.apk
```

From 1.7.0 on, the local APK has its own application id. It installs next to 1.6.0 and earlier as a new app, and garlands and modes saved there do not move over. Uninstall the older app before you install the Play version, because the signing keys differ.

You can also copy the APK to the phone and open it, after allowing installs from that source. After it is installed, the app runs on the phone by itself and does not need USB or the computer.

## Phone permissions

On first launch the app asks for Bluetooth. Allow that prompt, then allow location or nearby-device prompts if the phone shows them. On Android 11 and older, BLE scanning also needs location.

The GitHub repository contains the source and the APK in `releases/`. Build the APK, or copy `releases/nice-led-lamps-local-1.7.0.apk` onto the phone and install it.

Wi-Fi lamps and the network device list need the phone to be on the same Wi-Fi network. The lamps do not need internet access.
