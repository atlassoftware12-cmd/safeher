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
    String? homeArea,
    required bool recordAudio,
    required bool autoSiren,
    required String apiBase,
    required List<Map<String, String>> contacts,
  }) =>
      _ch.invokeMethod('syncGuard', {
        'signedIn': true, 'shake': shake, 'power': power, 'autoCall': autoCall, 'recordAudio': recordAudio,
        'autoSiren': autoSiren, 'apiBase': apiBase,
        'callPhone': callPhone, 'userName': userName, 'homeArea': homeArea ?? '', 'contacts': contacts,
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

  /// The background service's credential for sending an SOS with the app closed.
  static Future<bool> hasSosKey() async => await _ch.invokeMethod<bool>('hasSosKey') ?? false;
  static Future<String?> sosKey() => _ch.invokeMethod<String>('sosKey');
  static Future<void> setSosKey(String? key) => _ch.invokeMethod('setSosKey', key);

  /// The service uploads this SOS's audio and texts contacts the listen link.
  static Future<void> attachAlert(String id, String shareUrl) =>
      _ch.invokeMethod('attachAlert', {'id': id, 'shareUrl': shareUrl});
  /// SOS over: stop recording, siren and uploads.
  static Future<void> endUplink() => _ch.invokeMethod('endUplink');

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

  /// Audio recording during an SOS (AudioRecorder.kt, one-minute m4a clips on the phone).
  static Future<bool> startRecording() async => await _ch.invokeMethod<bool>('startRecording') ?? false;
  static Future<void> stopRecording() => _ch.invokeMethod('stopRecording');
  static Future<bool> recordingRunning() async => await _ch.invokeMethod<bool>('recordingRunning') ?? false;
  static Future<RecordingSession?> latestRecording() async {
    final s = await _ch.invokeMethod<String>('latestRecording');
    return s == null ? null : RecordingSession.fromJson(jsonDecode(s));
  }

  static Future<List<RecordingSession>> recordings() async {
    final s = await _ch.invokeMethod<String>('recordings');
    return [for (final j in jsonDecode(s ?? '[]') as List) RecordingSession.fromJson(j)];
  }

  static Future<bool> deleteRecording(String id) async => await _ch.invokeMethod<bool>('deleteRecording', id) ?? false;
  /// Copies to Downloads/SafeHer. Number of clips saved, or -1 on Android 9 and older.
  static Future<int> saveRecording(String id) async => await _ch.invokeMethod<int>('saveRecording', id) ?? 0;
  static Future<bool> playClip(String path) async => await _ch.invokeMethod<bool>('playClip', path) ?? false;
  static Future<void> stopClip() => _ch.invokeMethod('stopClip');
  /// Bumped when a clip finishes playing.
  static final playbackDone = ValueNotifier<int>(0);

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
        case 'onPlaybackDone':
          playbackDone.value++;
        case 'onOpenTab':
          openTab.value = call.arguments as String;
      }
    });
  }

  /// A notification asked to open a tab ("blood").
  static final openTab = ValueNotifier<String?>(null);

  /// The tab a notification asked for while the app was starting, if any.
  static Future<String?> takeOpenTab() async {
    try {
      return await _ch.invokeMethod<String>('takeOpenTab');
    } catch (_) {
      return null;
    }
  }

  /// Checks for blood request news now (posts notifications), instead of waiting.
  static Future<void> bloodCheckNow() => _ch.invokeMethod('bloodCheckNow').catchError((_) {});

  /// Bumped when the check-in timer changes from the notification or runs out.
  static final checkInChanged = ValueNotifier<int>(0);
}

class RecordingClip {
  RecordingClip(this.path, this.seq, this.recordedAt, this.duration, this.bytes);
  final String path;
  final int seq, bytes;
  final DateTime recordedAt;
  final Duration duration;

  factory RecordingClip.fromJson(Map<String, dynamic> j) => RecordingClip(
        j['path'], j['seq'], DateTime.fromMillisecondsSinceEpoch(j['recordedAt']),
        Duration(milliseconds: j['durationMs']), j['bytes'],
      );
}

/// One SOS's recordings: a folder named by its start time (yyyyMMdd-HHmmss).
class RecordingSession {
  RecordingSession(this.id, this.recording, this.clips);
  final String id;
  final bool recording;
  final List<RecordingClip> clips;

  DateTime get startedAt {
    final m = RegExp(r'^(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})$').firstMatch(id);
    if (m == null) return clips.isEmpty ? DateTime.now() : clips.first.recordedAt;
    final p = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
    return DateTime(p[0], p[1], p[2], p[3], p[4], p[5]);
  }

  Duration get total => clips.fold(Duration.zero, (a, c) => a + c.duration);

  factory RecordingSession.fromJson(Map<String, dynamic> j) => RecordingSession(
        j['id'], j['recording'] ?? false,
        [for (final c in j['clips'] as List) RecordingClip.fromJson(c)],
      );
}
