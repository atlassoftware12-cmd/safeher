import 'package:flutter/services.dart';

/// Android-side code in MainActivity.kt.
class Native {
  static const _ch = MethodChannel('safeher/native');

  static Future<bool> canSendSms() async => await _ch.invokeMethod<bool>('canSendSms') ?? false;
  static Future<bool> mapsConfigured() async => await _ch.invokeMethod<bool>('mapsConfigured') ?? false;

  /// Returns null on success, otherwise the reason it failed.
  static Future<String?> sendSms(String phone, String message) async {
    try {
      await _ch.invokeMethod('sendSms', {'phone': phone, 'message': message});
      return null;
    } on PlatformException catch (e) {
      return e.message ?? 'SMS failed';
    }
  }
}
