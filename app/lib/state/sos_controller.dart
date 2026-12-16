import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../services/location.dart';
import '../services/native.dart';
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
class SosController extends ChangeNotifier {
  SosController(this.api, this.session);
  final Api api;
  final Session session;

  Alert? sos;
  Alert? share;
  bool sosPending = false; // SOS sent by SMS, server not reached yet
  DateTime? sosStartedAt;
  String? sosTrigger;
  final List<LocalDelivery> deliveries = [];
  Position? lastFix;
  DateTime? lastUploadAt;
  String? serverProblem;

  bool get sosActive => sos != null || sosPending;
  bool get sharing => share != null;

  final Map<String, List<Map<String, dynamic>>> _queue = {};
  final List<Map<String, dynamic>> _pendingPoints = [];
  StreamSubscription<Position>? _track;
  Timer? _retry;
  Timer? _shareExpiry;
  bool _flushing = false;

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
    }
    notifyListeners();

    await _smsAll(contacts, _sosMessage(pos, created?.shareUrl));

    if (created != null) {
      await _reportDeliveries();
    } else {
      _retry = Timer.periodic(const Duration(seconds: 15), (_) => _retryCreate(trigger));
    }
    if (access == LocationAccess.granted) _ensureTracking();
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
      final name = session.user?.firstName ?? 'I';
      await _smsAll(session.contacts, 'SafeHer: live location for $name\'s SOS: ${a.shareUrl}', track: false);
      await _reportDeliveries();
    } on ApiException catch (e) {
      serverProblem = e.message;
      notifyListeners();
    }
  }

  String _sosMessage(Position? pos, String? link) {
    final name = session.user?.fullName ?? 'A SafeHer user';
    final b = StringBuffer('SOS from $name (SafeHer). I need help, please contact me now.');
    if (link != null) b.write('\nLive location: $link');
    if (pos != null) {
      b.write('\nLast seen: ${LocationService.mapsLink(pos.latitude, pos.longitude)}');
    } else if (link == null) {
      b.write('\nMy location is not available yet. Please call me.');
    }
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

  /// Opens the dialer; the call itself is logged in alert history.
  Future<void> call(String phone, {String? name}) async {
    await launchUrl(Uri(scheme: 'tel', path: phone));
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

  @override
  void dispose() {
    _track?.cancel();
    _retry?.cancel();
    _shareExpiry?.cancel();
    super.dispose();
  }
}
