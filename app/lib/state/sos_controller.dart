import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../data/places.dart';
import '../services/location.dart';
import '../services/native.dart';
import 'prefs.dart';
import 'session.dart';

enum SendState { sending, sent, failed, skipped }

/// What happened when notifying one contact, shown live on the SOS screen.
class LocalDelivery {
  final Contact contact;
  final String channel; // sms | call
  SendState state;
  String? detail;
  bool reported = false;
  LocalDelivery(this.contact, this.channel, this.state, [this.detail]);
}

/// Runs SOS alerts and live-location shares.
///
/// SOS order of operations is chosen so help is asked for even when things fail:
/// 1. get a GPS fix (max ~8 s, falls back to last known position);
/// 2. create the alert on the server (max 8 s) to get a live tracking link;
/// 3. SMS every trusted contact from the phone's SIM, with or without that link;
/// 4. stream location to the server until she taps "I'm safe".
/// If the server can't be reached, SMS still goes out with a Google Maps link and the
/// app keeps retrying; once it gets through, contacts get a second SMS with the live link.
/// 5. if auto-call is on, call the chosen contact directly (no dialer tap).
///
/// With the app closed, GuardService (Android) does steps 1, 3 and 5 itself; when the app
/// opens, [adoptNativeSos] picks that SOS up and does 2 and 4.
class SosController extends ChangeNotifier {
  SosController(this.api, this.session, this.prefs);
  final Api api;
  final Session session;
  final Prefs prefs;

  Alert? sos;
  Alert? share;
  bool sosPending = false; // SOS sent by SMS, server not reached yet
  DateTime? sosStartedAt;
  String? sosTrigger;
  final List<LocalDelivery> deliveries = [];
  Position? lastFix;
  DateTime? lastUploadAt;
  String? serverProblem;
  bool sirenOn = false;
  /// Sound around her is being recorded (one-minute clips, uploaded for contacts).
  bool recording = false;
  Timer? _waitNative;

  bool get sosActive => sos != null || sosPending;
  bool get sharing => share != null;

  final Map<String, List<Map<String, dynamic>>> _queue = {};
  final List<Map<String, dynamic>> _pendingPoints = [];
  StreamSubscription<Position>? _track;
  Timer? _retry;
  Timer? _shareExpiry;
  bool _flushing = false;
  bool _adopting = false;

  /// After the app restarts, pick up alerts that are still active.
  Future<void> resume() async {
    try {
      final list = await api.get('/alerts/active') as List;
      for (final a in list.map((j) => Alert.fromJson(j))) {
        if (a.isSos) {
          sos = a;
          sosStartedAt = a.startedAt;
          sosTrigger = a.trigger;
          deliveries
            ..clear()
            ..addAll([
              for (final d in a.deliveries.where((d) => d.channel == 'sms'))
                LocalDelivery(
                  session.contacts.firstWhere((c) => c.phone == d.contactPhone,
                      orElse: () => Contact(id: '', name: d.contactName, phone: d.contactPhone)),
                  'sms',
                  SendState.values.byName(d.status),
                  d.detail,
                )..reported = true,
            ]);
        } else {
          share = a;
          _scheduleShareExpiry();
        }
      }
      if (sosActive || sharing) {
        if (await LocationService.ensureAccess() == LocationAccess.granted) _ensureTracking();
      }
      if (sosActive) {
        recording = await Native.recordingRunning();
        sirenOn = await Native.sirenOn();
      }
      notifyListeners();
    } catch (_) {}
  }

  // --- SOS --------------------------------------------------------------------

  Future<void> triggerSos({required String trigger}) async {
    if (sosActive) return;
    final contacts = session.contacts;
    sosPending = true;
    sosStartedAt = DateTime.now();
    sosTrigger = trigger;
    serverProblem = null;
    deliveries
      ..clear()
      ..addAll([for (final c in contacts) LocalDelivery(c, 'sms', SendState.sending)]);
    notifyListeners();
    if (prefs.recordAudio) unawaited(startRecording());
    if (prefs.autoSiren) unawaited(setSiren(true));

    final access = await LocationService.ensureAccess();
    final pos = access == LocationAccess.granted ? await LocationService.current() : null;
    if (pos != null) lastFix = pos;
    notifyListeners();

    Alert? created;
    try {
      created = Alert.fromJson(await api.post('/alerts', {
        'kind': 'sos',
        'trigger': trigger,
        if (pos != null) 'location': _point(pos),
      }, const Duration(seconds: 8)));
    } on ApiException catch (e) {
      serverProblem = e.message;
    }
    if (created != null) {
      sos = created;
      sosPending = false;
      sosStartedAt = created.startedAt;
      _attach(created);
    }
    notifyListeners();

    _battery = await Native.battery();
    await _smsAll(contacts, _sosMessage(pos, created?.shareUrl));
    await _autoCall(contacts);

    if (created != null) {
      await _reportDeliveries();
    } else {
      _retry = Timer.periodic(const Duration(seconds: 15), (_) => _retryCreate(trigger));
    }
    if (access == LocationAccess.granted) _ensureTracking();
  }

  /// The contact called automatically after an SOS: the one chosen in settings, else the first.
  Contact? get autoCallContact {
    final list = session.contacts;
    if (list.isEmpty) return null;
    return list.firstWhere((c) => c.id == prefs.autoCallContactId, orElse: () => list.first);
  }

  Future<void> _autoCall(List<Contact> contacts) async {
    final c = autoCallContact;
    if (!prefs.autoCall || c == null || contacts.isEmpty) return;
    final direct = await Native.placeCall(c.phone);
    if (!direct) await launchUrl(Uri(scheme: 'tel', path: c.phone));
    deliveries.add(LocalDelivery(c, 'call', SendState.sent, direct ? 'Called automatically' : 'Opened the dialer'));
    notifyListeners();
  }

  /// Picks up an SOS that GuardService sent while the app was closed (shake / power button):
  /// shows it, creates the live-tracking alert on the server, texts contacts the live link,
  /// and starts streaming location.
  Future<void> adoptNativeSos() async {
    if (sos != null || _adopting) return;
    _adopting = true;
    try {
      final rec = await Native.takeNativeSos();
      if (rec == null) return;
      final started = DateTime.fromMillisecondsSinceEpoch(rec['startedAt'] as int);
      if (DateTime.now().difference(started) > const Duration(hours: 12)) {
        await Native.clearNativeSos(); // too old to still be an emergency
        return;
      }
      final trigger = rec['trigger'] as String? ?? 'shake';
      final alreadyShown = sosPending && sosStartedAt == started;
      sosPending = true;
      sosStartedAt = started;
      sosTrigger = trigger;
      Contact byPhone(String name, String phone) => session.contacts
          .firstWhere((c) => c.phone == phone, orElse: () => Contact(id: '', name: name, phone: phone));
      deliveries
        ..clear()
        ..addAll([
          for (final d in (rec['deliveries'] as List).cast<Map<String, dynamic>>())
            LocalDelivery(byPhone(d['name'], d['phone']), 'sms',
                switch (d['status']) { 'sent' => SendState.sent, 'failed' => SendState.failed, _ => SendState.sending },
                d['detail'] as String?),
          if (rec['called'] != null) LocalDelivery(byPhone('Trusted contact', rec['called']), 'call', SendState.sent, 'Called automatically'),
        ]);
      if (rec['lat'] != null && lastFix == null) {
        lastFix = Position(
          latitude: (rec['lat'] as num).toDouble(), longitude: (rec['lng'] as num).toDouble(),
          accuracy: (rec['accuracy'] as num?)?.toDouble() ?? 0, hasAccuracy: rec['accuracy'] != null,
          timestamp: DateTime.fromMillisecondsSinceEpoch(rec['fixTime'] as int? ?? rec['startedAt'] as int),
          altitude: 0, altitudeAccuracy: 0, heading: 0, headingAccuracy: 0, speed: 0, speedAccuracy: 0,
        );
      }
      await Native.setAppSosActive(true);
      recording = await Native.recordingRunning();
      sirenOn = await Native.sirenOn();
      notifyListeners();

      final alertId = rec['alertId'] as String?;
      if (alertId != null) {
        // The service already created the alert, texted the live link and is sending
        // audio: just show it and add the app's own location tracking.
        await _loadNativeAlert(alertId);
        return;
      }
      if (alreadyShown) return;
      if (rec['online'] == true) {
        // The service is still trying to reach the server: wait for it rather than
        // creating a second alert and texting the link twice.
        _waitNative?.cancel();
        _waitNative = Timer.periodic(const Duration(seconds: 5), (_) => _pollNative(trigger));
        return;
      }
      await _createFromApp(trigger);
    } finally {
      _adopting = false;
    }
  }

  Future<void> _pollNative(String trigger) async {
    final rec = await Native.takeNativeSos();
    if (rec == null || sos != null) return _waitNative?.cancel();
    if (rec['alertId'] != null) {
      _waitNative?.cancel();
      await _loadNativeAlert(rec['alertId'] as String);
    } else if (rec['online'] != true) {
      _waitNative?.cancel(); // the service gave up (e.g. sign-in expired): the app takes over
      await _createFromApp(trigger);
    }
  }

  Future<void> _loadNativeAlert(String id) async {
    try {
      final a = Alert.fromJson(await api.get('/alerts/$id'));
      sos = a;
      sosPending = false;
      sosStartedAt = a.startedAt;
      for (final d in deliveries) {
        d.reported = true; // the service reported them
      }
      await Native.clearNativeSos();
      notifyListeners();
      if (await LocationService.ensureAccess() == LocationAccess.granted) _ensureTracking();
    } on ApiException catch (e) {
      serverProblem = e.message; // offline right now: resume() picks it up later
      notifyListeners();
    }
  }

  Future<void> _createFromApp(String trigger) async {
    try {
      final access = await LocationService.ensureAccess();
      if (access == LocationAccess.granted) {
        final pos = await LocationService.current(timeout: const Duration(seconds: 5));
        if (pos != null) lastFix = pos;
      }
      await _retryCreate(trigger);
      if (sosPending) {
        _retry?.cancel();
        _retry = Timer.periodic(const Duration(seconds: 15), (_) => _retryCreate(trigger));
      }
      if (access == LocationAccess.granted) _ensureTracking();
    } finally {
      _adopting = false;
    }
  }

  Future<void> _retryCreate(String trigger) async {
    if (!sosPending) return _retry?.cancel();
    try {
      final a = Alert.fromJson(await api.post('/alerts', {
        'kind': 'sos', 'trigger': trigger,
        if (lastFix != null) 'location': _point(lastFix!),
      }, const Duration(seconds: 8)));
      _retry?.cancel();
      sos = a;
      sosPending = false;
      serverProblem = null;
      _queue[a.id] = [..._pendingPoints];
      _pendingPoints.clear();
      notifyListeners();
      unawaited(Native.clearNativeSos().catchError((_) {})); // the server has it now
      _attach(a);
      final name = session.user?.firstName ?? 'I';
      await _smsAll(session.contacts, 'SafeHer: live location for $name\'s SOS: ${a.shareUrl}', track: false);
      await _reportDeliveries();
    } on ApiException catch (e) {
      serverProblem = e.message;
      notifyListeners();
    }
  }

  int? _battery;

  String _sosMessage(Position? pos, String? link) {
    final name = session.user?.fullName ?? 'A SafeHer user';
    final b = StringBuffer('SOS from $name (SafeHer). I need help, please contact me now.');
    if (link != null) b.write('\nLive location: $link');
    if (pos != null) {
      b.write('\nLast seen: ${LocationService.mapsLink(pos.latitude, pos.longitude)}');
    } else if (link == null) {
      b.write('\nMy location is not available yet. Please call me.');
    }
    // Without a GPS fix, the home area at least tells contacts where to start.
    final home = homeArea(session.user);
    if (pos == null && home != null) b.write('\nI live in $home.');
    if (_battery != null) b.write('\nPhone battery: $_battery%');
    return b.toString();
  }

  Future<void> endSos({required bool tellContacts}) async {
    final a = sos;
    if (a != null) {
      await api.post('/alerts/${a.id}/end'); // throws if offline: the screen shows it and stays
    }
    _retry?.cancel();
    if (tellContacts) {
      final name = session.user?.firstName ?? 'I';
      await _smsAll(session.contacts, '$name is safe now. Thank you. (SafeHer)', track: false);
    }
    if (a != null) _queue.remove(a.id);
    _waitNative?.cancel();
    await Native.endUplink(); // stops recording, siren and the service's uploads
    recording = false;
    sirenOn = false;
    await Native.clearNativeSos();
    sos = null;
    sosPending = false;
    sosStartedAt = null;
    _pendingPoints.clear();
    deliveries.clear();
    _ensureTracking();
    notifyListeners();
  }

  // --- live location share ------------------------------------------------------

  Future<void> startShare(int minutes) async {
    final access = await LocationService.ensureAccess();
    if (access != LocationAccess.granted) throw ApiException(null, 'Location permission is needed to share your location');
    final pos = await LocationService.current();
    if (pos != null) lastFix = pos;
    final a = Alert.fromJson(await api.post('/alerts', {
      'kind': 'share', 'trigger': 'manual', 'duration_minutes': minutes,
      if (pos != null) 'location': _point(pos),
    }));
    share = a;
    _scheduleShareExpiry();
    _ensureTracking();
    notifyListeners();
    final name = session.user?.firstName ?? 'I';
    await _smsAll(session.contacts,
        '$name is sharing her live location with you for $minutes min (SafeHer): ${a.shareUrl}', track: false);
  }

  Future<void> endShare() async {
    final a = share;
    if (a == null) return;
    await api.post('/alerts/${a.id}/end');
    _endShareLocally();
  }

  void _endShareLocally() {
    _shareExpiry?.cancel();
    if (share != null) _queue.remove(share!.id);
    share = null;
    _ensureTracking();
    notifyListeners();
  }

  void _scheduleShareExpiry() {
    _shareExpiry?.cancel();
    final at = share?.expiresAt;
    if (at == null) return;
    final left = at.difference(DateTime.now());
    _shareExpiry = Timer(left.isNegative ? Duration.zero : left, _endShareLocally);
  }

  // --- tracking -----------------------------------------------------------------

  void _ensureTracking() {
    final needed = sosActive || sharing;
    if (needed && _track == null) {
      _track = LocationService.track(
        title: sosActive ? 'SOS is active' : 'Sharing live location',
        text: 'Your trusted contacts can see where you are.',
      ).listen(_onFix, onError: (_) {});
    } else if (!needed && _track != null) {
      _track!.cancel();
      _track = null;
    }
  }

  void _onFix(Position p) {
    lastFix = p;
    final point = _point(p);
    if (sosPending) _cap(_pendingPoints..add(point));
    for (final a in [sos, share]) {
      if (a != null) _cap(_queue.putIfAbsent(a.id, () => [])..add(point));
    }
    notifyListeners();
    _flush();
  }

  static void _cap(List l) {
    if (l.length > 300) l.removeRange(0, l.length - 300); // keep the newest while offline
  }

  Future<void> _flush() async {
    if (_flushing) return;
    _flushing = true;
    try {
      for (final id in _queue.keys.toList()) {
        final pts = _queue[id]!;
        while (pts.isNotEmpty) {
          final batch = pts.take(100).toList();
          try {
            await api.post('/alerts/$id/locations', {'points': batch});
            pts.removeRange(0, batch.length);
            lastUploadAt = DateTime.now();
            serverProblem = null;
          } on ApiException catch (e) {
            if (e.status == 409) {
              // ended elsewhere or the share expired
              _queue.remove(id);
              if (share?.id == id) _endShareLocally();
            } else {
              serverProblem = e.message;
            }
            break;
          }
        }
      }
    } finally {
      _flushing = false;
      notifyListeners();
    }
  }

  static Map<String, dynamic> _point(Position p) => {
        'lat': p.latitude, 'lng': p.longitude, 'accuracy': p.accuracy,
        'recorded_at': p.timestamp.toUtc().toIso8601String(),
      };

  // --- SMS / calls ------------------------------------------------------------------

  Future<void> _smsAll(List<Contact> contacts, String message, {bool track = true}) async {
    if (contacts.isEmpty) return;
    final canSms = await Native.canSendSms();
    final granted = canSms && (await Permission.sms.request()).isGranted;
    if (!granted) {
      // Fall back to the messaging app with everything filled in: one tap to send.
      final uri = Uri(scheme: 'sms', path: contacts.map((c) => c.phone).join(','), query: 'body=${Uri.encodeComponent(message)}');
      final opened = await launchUrl(uri);
      if (track) {
        for (final d in deliveries) {
          d.state = SendState.skipped;
          d.detail = opened ? 'Opened your messaging app; press send there' : 'SMS not available on this phone';
        }
        notifyListeners();
      }
      return;
    }
    await Future.wait(contacts.map((c) async {
      final err = await Native.sendSms(c.phone, message);
      if (!track) return;
      final d = deliveries.firstWhere((d) => d.contact.id == c.id && d.channel == 'sms',
          orElse: () => LocalDelivery(c, 'sms', SendState.sending));
      d.state = err == null ? SendState.sent : SendState.failed;
      d.detail = err;
      notifyListeners();
    }));
  }

  /// Calls directly (falls back to the dialer without the phone permission);
  /// during an SOS the call is logged in alert history.
  Future<void> call(String phone, {String? name}) async {
    if (!await Native.placeCall(phone)) await launchUrl(Uri(scheme: 'tel', path: phone));
    final a = sos;
    if (a != null && name != null) {
      try {
        await api.post('/alerts/${a.id}/deliveries', {
          'deliveries': [{'contact_name': name, 'contact_phone': phone, 'channel': 'call', 'status': 'sent', 'detail': 'Call started'}]
        });
      } catch (_) {}
    }
  }

  Future<void> _reportDeliveries() async {
    final a = sos;
    if (a == null) return;
    final todo = deliveries.where((d) => !d.reported && d.state != SendState.sending).toList();
    if (todo.isEmpty) return;
    try {
      await api.post('/alerts/${a.id}/deliveries', {
        'deliveries': [
          for (final d in todo)
            {
              'contact_name': d.contact.name, 'contact_phone': d.contact.phone, 'channel': d.channel,
              'status': d.state.name, if (d.detail != null) 'detail': d.detail!.substring(0, d.detail!.length.clamp(0, 300)),
            }
        ]
      });
      for (final d in todo) {
        d.reported = true;
      }
    } catch (_) {}
  }

  /// The SOS message with the live link, for WhatsApp (sent from WhatsApp's own picker:
  /// WhatsApp does not let other apps send silently, so SMS stays the automatic channel).
  String whatsAppMessage() {
    final link = sos?.shareUrl;
    final fix = lastFix;
    final b = StringBuffer(_sosMessage(null, link).split('\n').first);
    if (link != null) b.write('\nLive location: $link');
    if (fix != null) b.write('\nLast seen: ${LocationService.mapsLink(fix.latitude, fix.longitude)}');
    if (link == null && fix == null) b.write('\nPlease call me.');
    return b.toString();
  }

  Future<bool> shareOnWhatsApp() => Native.shareWhatsApp(whatsAppMessage());

  // --- audio recording ------------------------------------------------------------------

  /// Hands the alert to the background service, which uploads the audio clips (the first
  /// after 10 s), texts contacts a link to listen, and keeps going with the app closed.
  void _attach(Alert a) => unawaited(Native.attachAlert(a.id, a.shareUrl).catchError((_) {}));

  Future<void> startRecording() async {
    recording = await Native.startRecording();
    notifyListeners();
  }

  Future<void> stopRecording() async {
    if (!recording) return;
    await Native.stopRecording();
    recording = false;
    notifyListeners();
  }

  /// Loud alarm, even on silent, to scare someone off or get attention nearby.
  Future<void> setSiren(bool on) async {
    sirenOn = await Native.siren(on);
    notifyListeners();
  }

  @override
  void dispose() {
    _waitNative?.cancel();
    _track?.cancel();
    _retry?.cancel();
    _shareExpiry?.cancel();
    super.dispose();
  }
}
