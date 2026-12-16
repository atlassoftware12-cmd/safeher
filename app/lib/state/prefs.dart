import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Prefs extends ChangeNotifier {
  bool shakeEnabled = false;

  Future<void> load() async {
    shakeEnabled = (await SharedPreferences.getInstance()).getBool('shake_enabled') ?? false;
    notifyListeners();
  }

  Future<void> setShake(bool v) async {
    shakeEnabled = v;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool('shake_enabled', v);
  }
}
