import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../data/places.dart';
import '../services/native.dart';
import '../services/push.dart';

enum SessionStatus { loading, signedOut, signedIn }

/// Who is signed in, and her trusted contacts.
class Session extends ChangeNotifier {
  Session(this.api) {
    api.onSessionExpired = () {
      user = null;
      contacts = [];
      status = SessionStatus.signedOut;
      notifyListeners();
    };
  }

  final Api api;
  SessionStatus status = SessionStatus.loading;
  User? user;
  List<Contact> contacts = [];
  bool contactsLoaded = false;

  Future<void> restore() async {
    await api.loadTokens();
    if (!api.hasSession) {
      status = SessionStatus.signedOut;
      notifyListeners();
      return;
    }
    // Open at once with the saved profile and contacts; refresh from the server
    // behind the scenes. (A sleeping free server can take a minute to answer, and
    // SOS by SMS needs nothing from it.)
    if (await _loadCache()) {
      status = SessionStatus.signedIn;
      notifyListeners();
      _refreshInBackground().then((_) {
        if (status != SessionStatus.signedIn) return;
        PushService.register(api);
        ensureSosKey();
      });
      return;
    }
    try {
      await _loadUser();
    } on ApiException catch (e) {
      if (!e.isNetwork) {
        await api.clearTokens();
        status = SessionStatus.signedOut;
        notifyListeners();
        return;
      }
    }
    status = SessionStatus.signedIn;
    notifyListeners();
    PushService.register(api);
    ensureSosKey();
  }

  Future<void> login(String phone, String password) async {
    await api.saveTokens(await api.postPublic('/auth/login', {'phone': phone, 'password': password}));
    await _afterAuth();
  }

  Future<void> register(String name, String phone, String password, String? email,
      {String country = 'NP', String? district}) async {
    await api.saveTokens(await api.postPublic('/auth/register', {
      'full_name': name, 'phone': phone, 'password': password,
      if (email != null && email.isNotEmpty) 'email': email,
      'country': country,
      if (district != null && district.isNotEmpty) 'district': district,
    }));
    await _afterAuth();
  }

  Future<void> _afterAuth() async {
    await _loadUser();
    status = SessionStatus.signedIn;
    notifyListeners();
    PushService.register(api);
    ensureSosKey();
  }

  /// Gives the background service its own SOS key (once per phone), so an SOS sent with
  /// the app closed can still create the live link and upload audio over the internet.
  Future<void> ensureSosKey() async {
    try {
      if (await Native.hasSosKey()) return;
      final r = await api.post('/me/sos-key') as Map<String, dynamic>;
      await Native.setSosKey(r['key'] as String);
    } catch (_) {
      // offline: tried again at the next launch
    }
  }

  Future<void> logout() async {
    await PushService.unregister(api);
    final refresh = api.refreshToken;
    if (refresh != null) {
      try {
        await api.postPublic('/auth/logout', {'refresh_token': refresh});
      } catch (_) {}
    }
    final key = await Native.sosKey().catchError((_) => null);
    if (key != null) await api.revokeSosKey(key).catchError((_) {});
    await api.clearTokens();
    await Native.signOut().catchError((_) {}); // stop shake / power SOS, forget the key
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('cache_user');
    await prefs.remove('cache_contacts');
    user = null;
    contacts = [];
    contactsLoaded = false;
    status = SessionStatus.signedOut;
    notifyListeners();
  }

  Future<void> _loadUser() async {
    final me = await api.get('/me') as Map<String, dynamic>;
    user = User.fromJson(me);
    (await SharedPreferences.getInstance()).setString('cache_user', jsonEncode(me));
    await loadContacts();
  }

  /// Saved profile and contacts; false if there is no saved profile.
  Future<bool> _loadCache() async {
    final prefs = await SharedPreferences.getInstance();
    final u = prefs.getString('cache_user');
    final c = prefs.getString('cache_contacts');
    if (u == null) return false;
    user = User.fromJson(jsonDecode(u));
    if (c != null) {
      contacts = [for (final x in jsonDecode(c) as List) Contact.fromJson(x)];
      contactsLoaded = true;
    }
    return true;
  }

  Future<void> _refreshInBackground() async {
    try {
      await _loadUser();
      notifyListeners();
    } on ApiException catch (e) {
      if (e.status == 401) {
        // Signed out elsewhere (or the account is gone).
        await api.clearTokens();
        status = SessionStatus.signedOut;
        notifyListeners();
      }
      // Offline / server waking up: keep the saved data.
    }
  }

  Future<void> updateProfile({required String fullName, String? email, String? country, String? district}) async {
    final me = await api.patch('/me', {
      'full_name': fullName,
      'email': (email?.isEmpty ?? true) ? null : email,
      'country': ?country,
      'district': (district?.isEmpty ?? true) ? null : district,
    }) as Map<String, dynamic>;
    user = User.fromJson(me);
    (await SharedPreferences.getInstance()).setString('cache_user', jsonEncode(me));
    notifyListeners();
  }

  /// Her blood group, and whether she wants to hear when someone needs it.
  Future<void> updateBlood({String? group, required bool donor}) async {
    final me = await api.patch('/me', {'blood_group': group, 'blood_donor': donor}) as Map<String, dynamic>;
    user = User.fromJson(me);
    (await SharedPreferences.getInstance()).setString('cache_user', jsonEncode(me));
    notifyListeners();
  }

  /// The user's country (Nepal until they say otherwise).
  Country get country => countryByCode(user?.country);

  /// Police number for the user's country: Nepal Police 100, 112 where unknown.
  ({String label, String number}) get police => policeFor(user?.country);

  Future<void> loadContacts() async {
    final list = await api.get('/contacts') as List;
    contacts = [for (final c in list) Contact.fromJson(c)];
    contactsLoaded = true;
    (await SharedPreferences.getInstance()).setString('cache_contacts', jsonEncode(list));
    notifyListeners();
  }

  Future<void> saveContact({String? id, required String name, required String phone, String? relation}) async {
    final body = {'name': name, 'phone': phone, 'relation': (relation?.isEmpty ?? true) ? null : relation};
    if (id == null) {
      await api.post('/contacts', body);
    } else {
      await api.put('/contacts/$id', body);
    }
    await loadContacts();
  }

  Future<void> deleteContact(String id) async {
    await api.delete('/contacts/$id');
    await loadContacts();
  }
}
