import 'package:flutter/foundation.dart';

import '../config.dart';
import '../data/places.dart';
import '../services/native.dart';
import 'prefs.dart';
import 'session.dart';
import 'sos_controller.dart';

/// Keeps the Android background service (shake / power-button SOS while the app is
/// closed) in step with the settings, the trusted contacts and the SOS state.
class GuardSync {
  GuardSync(this.session, this.prefs, this.sos) {
    session.addListener(_sync);
    prefs.addListener(_sync);
    sos.addListener(_syncSos);
    _sync();
    _syncSos();
  }

  final Session session;
  final Prefs prefs;
  final SosController sos;
  String? _last;
  bool? _lastSos;

  void _sync() {
    final user = session.user;
    if (user == null || !session.contactsLoaded) return;
    final contacts = [for (final c in session.contacts) {'name': c.name, 'phone': c.phone}];
    final callPhone = sos.autoCallContact?.phone;
    final key = [prefs.shakeEnabled, prefs.powerEnabled, prefs.autoCall, prefs.recordAudio, prefs.autoSiren,
      Config.apiBaseUrl, callPhone, user.fullName, homeArea(user), contacts].toString();
    if (key == _last) return;
    _last = key;
    Native.syncGuard(
      shake: prefs.shakeEnabled, power: prefs.powerEnabled, autoCall: prefs.autoCall, recordAudio: prefs.recordAudio,
      autoSiren: prefs.autoSiren, apiBase: Config.apiBaseUrl,
      callPhone: callPhone, userName: user.fullName, homeArea: homeArea(user), contacts: contacts,
    ).catchError((Object e) => debugPrint('guard sync failed: $e'));
  }

  void _syncSos() {
    if (_lastSos == sos.sosActive) return;
    _lastSos = sos.sosActive;
    Native.setAppSosActive(sos.sosActive).catchError((_) {});
  }

  /// After returning from system settings: a permission may now let the service start.
  void resync() {
    _last = null;
    _sync();
  }

  void dispose() {
    session.removeListener(_sync);
    prefs.removeListener(_sync);
    sos.removeListener(_syncSos);
  }
}
