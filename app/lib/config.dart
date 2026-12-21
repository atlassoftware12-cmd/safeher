import 'dart:convert';

import 'package:flutter/foundation.dart';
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
      final j = jsonDecode(res.body) as Map;
      final url = j['api_base_url'];
      if (url is String && url.startsWith('https://')) {
        apiBaseUrl = url.replaceAll(RegExp(r'/+$'), '');
        await prefs.setString('api_base_url', apiBaseUrl);
      }
      final latest = j['latest_version'];
      final page = j['download_page'];
      if (page is String && page.startsWith('https://')) downloadPage = page;
      if (latest is String && isNewer(latest, appVersion)) updateAvailable.value = latest;
    } catch (_) {
      // offline: keep the cached / built-in address
    }
  }

  /// This build's version. Keep in step with `version:` in pubspec.yaml (a test checks).
  static const appVersion = '1.6.1';

  /// Where to get a newer APK; config.json can override it.
  static String downloadPage = 'https://safeher.atlassoftware12.workers.dev/#download';

  /// Set to the newer version number when config.json announces one.
  static final updateAvailable = ValueNotifier<String?>(null);

  /// True if version [a] (like "1.10.2") is newer than [b].
  static bool isNewer(String a, String b) {
    List<int> parts(String v) => [for (final p in v.split('+').first.split('.')) int.tryParse(p) ?? 0];
    final x = parts(a), y = parts(b);
    for (var i = 0; i < 3; i++) {
      final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
      if (d != 0) return d > 0;
    }
    return false;
  }

  /// Seconds to cancel an accidental SOS before anything is sent.
  static const sosCountdown = 5;
  static const maxContacts = 5;
}
