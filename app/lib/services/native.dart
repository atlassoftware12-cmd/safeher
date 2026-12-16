import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android-side code: MainActivity.kt, GuardService.kt (shake / power-button SOS while the
/// app is closed), SmsSender.kt and Emergency.kt.
class Native {
  static const _ch = MethodChannel('safeher/native');

  static Future<bool> canSendSms() async => await _ch.invokeMethod<bool>('canSendSms') ?? false;
  static Future<bool> mapsConfigured() async => await _ch.invokeMethod<bool>('mapsConfigured') ?? false;

  /// Sends silently from the SIM. Returns null on success, otherwise the reason it failed.
  static Future<String?> sendSms(String phone, String message) async {
    try {
      await _ch.invokeMethod('sendSms', {'phone': phone, 'message': message});
      return null;
    } on PlatformException catch (e) {
      return e.message ?? 'SMS failed';
    }
  }

  /// Starts the call directly. False if the phone permission is missing.
  static Future<bool> placeCall(String phone) async =>
      await _ch.invokeMethod<bool>('placeCall', {'phone': phone}) ?? false;

  /// Copies what the background service needs and starts / stops it to match.
  static Future<void> syncGuard({
    required bool shake,
    required bool power,
    required bool autoCall,
    required String? callPhone,
    required String userName,
    required List<Map<String, String>> contacts,
  }) =>
      _ch.invokeMethod('syncGuard', {
        'signedIn': true, 'shake': shake, 'power': power, 'autoCall': autoCall,
        'callPhone': callPhone, 'userName': userName, 'contacts': contacts,
      });

  static Future<void> setAppSosActive(bool v) => _ch.invokeMethod('setAppSosActive', v);
  static Future<bool> guardRunning() async => await _ch.invokeMethod<bool>('guardRunning') ?? false;

  /// An SOS the service sent while the app was closed, not yet turned into a server alert.
  static Future<Map<String, dynamic>?> takeNativeSos() async {
    final s = await _ch.invokeMethod<String>('takeNativeSos');
    return s == null ? null : jsonDecode(s) as Map<String, dynamic>;
  }

  static Future<void> clearNativeSos() => _ch.invokeMethod('clearNativeSos');
  static Future<void> signOut() => _ch.invokeMethod('signOut');

  static Future<bool> siren(bool on) async => await _ch.invokeMethod<bool>('siren', on) ?? false;
  static Future<bool> sirenOn() async => await _ch.invokeMethod<bool>('sirenOn') ?? false;

  /// Battery percentage, or null.
  static Future<int?> battery() async {
    try {
      return await _ch.invokeMethod<int>('battery');
    } catch (_) {
      return null;
    }
  }

  /// Opens WhatsApp's chat picker with [text] filled in. False if WhatsApp isn't installed.
  static Future<bool> shareWhatsApp(String text) async => await _ch.invokeMethod<bool>('shareWhatsApp', text) ?? false;

  /// Check-in timer, run by the background service so it fires even with the app closed.
  static Future<DateTime?> startCheckIn(int minutes) async => _date(await _ch.invokeMethod<int>('startCheckIn', minutes));
  static Future<void> stopCheckIn() => _ch.invokeMethod('stopCheckIn');
  static Future<DateTime?> checkInDeadline() async => _date(await _ch.invokeMethod<int>('checkInDeadline'));
  static DateTime? _date(int? ms) => ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);

  /// Fake incoming call: ringtone + vibration, and showing over the lock screen.
  static Future<void> fakeRing(bool on) => _ch.invokeMethod('fakeRing', on);
  static Future<void> showOverLock(bool on) => _ch.invokeMethod('showOverLock', on);

  /// Calls from the service: a trigger while the app is on screen, or an SOS it just sent.
  static void listen({
    required void Function(String kind) onTrigger,
    required void Function() onNativeSos,
  }) {
    _ch.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onTrigger':
          onTrigger(call.arguments as String);
        case 'onNativeSos':
          onNativeSos();
        case 'onCheckInChanged':
          checkInChanged.value++;
      }
    });
  }

  /// Bumped when the check-in timer changes from the notification or runs out.
  static final checkInChanged = ValueNotifier<int>(0);
}
