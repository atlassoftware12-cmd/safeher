import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// SOS settings on this phone. Shake and power-button SOS work with the app closed
/// (GuardService); the app copies these settings to it whenever they change.
class Prefs extends ChangeNotifier {
  bool shakeEnabled = true;
  bool powerEnabled = false;
  bool autoCall = true;
  /// Record sound around her during an SOS, shared with contacts while it's active.
  bool recordAudio = true;
  /// Start the police siren + "Help!" voice automatically with every SOS.
  bool autoSiren = false;
  /// Contact called after an SOS; null means the first trusted contact.
  String? autoCallContactId;
  /// The permission setup screen has been shown once.
  bool setupDone = false;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    shakeEnabled = p.getBool('shake_enabled') ?? true;
    powerEnabled = p.getBool('power_enabled') ?? false;
    autoCall = p.getBool('auto_call') ?? true;
    recordAudio = p.getBool('record_audio') ?? true;
    autoSiren = p.getBool('auto_siren') ?? false;
    autoCallContactId = p.getString('auto_call_contact');
    setupDone = p.getBool('setup_done') ?? false;
    notifyListeners();
  }

  Future<void> setShake(bool v) => _setBool('shake_enabled', v, () => shakeEnabled = v);
  Future<void> setPower(bool v) => _setBool('power_enabled', v, () => powerEnabled = v);
  Future<void> setAutoCall(bool v) => _setBool('auto_call', v, () => autoCall = v);
  Future<void> setRecordAudio(bool v) => _setBool('record_audio', v, () => recordAudio = v);
  Future<void> setAutoSiren(bool v) => _setBool('auto_siren', v, () => autoSiren = v);
  Future<void> setSetupDone() => _setBool('setup_done', true, () => setupDone = true);

  Future<void> setAutoCallContact(String? id) async {
    autoCallContactId = id;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    id == null ? await p.remove('auto_call_contact') : await p.setString('auto_call_contact', id);
  }

  Future<void> _setBool(String key, bool v, void Function() apply) async {
    apply();
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool(key, v);
  }
}
