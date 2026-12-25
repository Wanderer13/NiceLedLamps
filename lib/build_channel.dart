import 'package:flutter/services.dart';

/// True in the Google Play build. The local APK also reads the phone's neighbor
/// table and asks for a battery exemption, which Google Play does not allow.
const bool isPlayBuild = appFlavor == 'play';
