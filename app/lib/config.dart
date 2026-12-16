import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// App settings.
///
/// The API address is not baked into the APK: on launch the app reads
/// `config.json` from the download website (CONFIG_URL), so the backend can move
/// (e.g. a new Render URL) without users reinstalling. The last good value is
/// cached, so the app also starts offline.
class Config {
  static const _buildApi = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:8000');
  static const configUrl = String.fromEnvironment('CONFIG_URL', defaultValue: '');

  static String apiBaseUrl = _buildApi;

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString('api_base_url');
    if (cached != null) apiBaseUrl = cached;
    if (configUrl.isEmpty) return;
    final fetch = _fetch(prefs);
    if (cached == null) await fetch; // first launch: wait for it
  }

  static Future<void> _fetch(SharedPreferences prefs) async {
    try {
      final res = await http.get(Uri.parse(configUrl)).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return;
      final url = (jsonDecode(res.body) as Map)['api_base_url'];
      if (url is String && url.startsWith('https://')) {
        apiBaseUrl = url.replaceAll(RegExp(r'/+$'), '');
        await prefs.setString('api_base_url', apiBaseUrl);
      }
    } catch (_) {
      // offline: keep the cached / built-in address
    }
  }

  /// Nepal Police. Change for other countries.
  static const emergencyNumber = String.fromEnvironment('EMERGENCY_NUMBER', defaultValue: '100');
  static const emergencyLabel = String.fromEnvironment('EMERGENCY_LABEL', defaultValue: 'Police');

  /// Seconds to cancel an accidental SOS before anything is sent.
  static const sosCountdown = 5;
  static const maxContacts = 5;
}
