import 'package:shared_preferences/shared_preferences.dart';

class AppSettings {
  static const _statusIconKey = 'show_status_icon';

  static Future<bool> showStatusIcon() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_statusIconKey) ?? true;
    } catch (_) {
      return true;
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
