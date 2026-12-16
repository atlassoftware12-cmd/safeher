import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../api/api.dart';

/// Firebase Cloud Messaging. Optional: without android/app/google-services.json the
/// app runs normally and SOS goes out by SMS only.
class PushService {
  static bool available = false;
  static StreamSubscription? _fidSub;
  static String? _fid;

  static Future<void> init() async {
    try {
      await Firebase.initializeApp();
      available = true;
    } catch (_) {
      available = false;
    }
  }

  /// Registers this phone with FCM and sends its Firebase Installation ID (FID) to
  /// the server, so trusted contacts' SOS alerts can reach it.
  static Future<void> register(Api api) async {
    if (!available) return;
    final fm = FirebaseMessaging.instance;
    _fidSub ??= fm.onRegistered.listen((fid) async {
      _fid = fid;
      try {
        await api.put('/me/device-token', {'token': fid});
      } catch (_) {}
    });
    try {
      await fm.requestPermission();
      await fm.register();
    } catch (_) {
      // No Play Services / offline: SMS still works, try again next launch.
    }
  }

  static Future<void> unregister(Api api) async {
    final fid = _fid;
    await _fidSub?.cancel();
    _fidSub = null;
    _fid = null;
    if (!available || fid == null) return;
    try {
      await api.delete('/me/device-token', {'token': fid});
    } catch (_) {}
  }

  /// [onOpen] gets the tracking URL when the user taps an alert notification;
  /// [onForeground] gets alerts that arrive while the app is open.
  static Future<void> listen({
    required void Function(String url) onOpen,
    required void Function(String title, String body, String url) onForeground,
  }) async {
    if (!available) return;
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    final initialUrl = initial?.data['share_url'];
    if (initialUrl is String) onOpen(initialUrl);
    FirebaseMessaging.onMessageOpenedApp.listen((m) {
      final url = m.data['share_url'];
      if (url is String) onOpen(url);
    });
    FirebaseMessaging.onMessage.listen((m) {
      final url = m.data['share_url'];
      if (url is String) onForeground(m.notification?.title ?? 'SafeHer alert', m.notification?.body ?? '', url);
    });
  }
}
