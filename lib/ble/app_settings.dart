import 'package:shared_preferences/shared_preferences.dart';

import '../build_channel.dart';

class AppSettings {
  static const _statusIconKey = 'show_status_icon';

  /// Google Play wants the background service to start only when the user asks.
  static const bool statusIconDefault = !isPlayBuild;

  static Future<bool> showStatusIcon() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_statusIconKey) ?? statusIconDefault;
    } catch (_) {
      return statusIconDefault;
    }
  }

  static Future<void> setShowStatusIcon(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_statusIconKey, value);
    } catch (_) {
      // The live session still follows the in-memory choice.
    }
  }
}
