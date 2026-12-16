import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:safeher/api/api.dart';
import 'package:safeher/api/models.dart';
import 'package:safeher/state/prefs.dart';
import 'package:safeher/state/session.dart';
import 'package:safeher/state/sos_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An SOS the Android service sent while the app was closed is picked up when the app
/// opens: shown with its real SMS results, turned into a server alert, and contacts get
/// the live link by SMS.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> native;
  late Map<String, dynamic>? pending;
  String? clipJson;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    native = [];
    pending = {
      'startedAt': DateTime.now().subtract(const Duration(minutes: 2)).millisecondsSinceEpoch,
      'trigger': 'power',
      'lat': 27.7172, 'lng': 85.324, 'accuracy': 15.0,
      'deliveries': [
        {'name': 'Asha', 'phone': '+9779812345678', 'status': 'sent'},
        {'name': 'Mina', 'phone': '+9779800000000', 'status': 'failed', 'detail': 'No mobile network'},
      ],
      'called': '+9779812345678',
    };
    messenger.setMockMethodCallHandler(const MethodChannel('safeher/native'), (call) async {
      native.add(call);
      return switch (call.method) {
        'takeNativeSos' => pending == null ? null : jsonEncode(pending),
        'clearNativeSos' => pending = null,
        'canSendSms' => true,
        'sendSms' => 'sent',
        'recordingRunning' => true,
        'latestRecording' => clipJson,
        _ => null,
      };
    });
    // Location services off: the SOS still goes ahead with the service's fix.
    messenger.setMockMethodCallHandler(const MethodChannel('flutter.baseflow.com/geolocator'),
        (call) async => call.method == 'isLocationServiceEnabled' ? false : null);
    messenger.setMockMethodCallHandler(const MethodChannel('flutter.baseflow.com/permissions/methods'),
        (call) async => switch (call.method) {
              'requestPermissions' => {for (final p in call.arguments as List) p: 1},
              _ => 1,
            });
  });

  test('adopts a closed-app SOS and sends the live link', () async {
    Map<String, dynamic>? created;
    final reported = <Map<String, dynamic>>[];
    final clip = File('${Directory.systemTemp.createTempSync('safeher').path}/clip-000.m4a')
      ..writeAsBytesSync([0, 0, 0, 24, 102, 116, 121, 112]);
    clipJson = jsonEncode({
      'id': '20261216-100000', 'recording': true,
      'clips': [
        {'path': clip.path, 'seq': 0, 'recordedAt': DateTime.now().millisecondsSinceEpoch - 60000,
         'durationMs': 60000, 'bytes': 8},
      ],
    });
    final audio = <String, List<int>>{};
    final api = Api(client: MockClient((req) async {
      if (req.url.path == '/alerts' && req.method == 'POST') {
        created = jsonDecode(req.body);
        return http.Response(jsonEncode({
          'id': 'a1', 'kind': 'sos', 'trigger': 'power', 'status': 'active',
          'share_url': 'https://x.test/t/tok', 'started_at': DateTime.now().toUtc().toIso8601String(),
        }), 201);
      }
      if (req.method == 'PUT' && req.url.path.startsWith('/alerts/a1/audio/')) {
        expect(req.headers['Content-Type'], 'audio/mp4');
        expect(req.url.queryParameters['duration_ms'], '60000');
        audio[req.url.pathSegments.last] = req.bodyBytes;
        return http.Response('', 204);
      }
      if (req.url.path == '/alerts/a1/deliveries') {
        reported.addAll((jsonDecode(req.body)['deliveries'] as List).cast());
        return http.Response('[]', 201);
      }
      return http.Response('{"detail":"unexpected"}', 500);
    }));
    await api.saveTokens({'access_token': 'a', 'refresh_token': 'r'});
    final session = Session(api)
      ..user = User(id: 'u', fullName: 'Sita Sharma', phone: '+9779811111111')
      ..contacts = [
        Contact(id: 'c1', name: 'Asha', phone: '+9779812345678'),
        Contact(id: 'c2', name: 'Mina', phone: '+9779800000000'),
      ];
    final sos = SosController(api, session, Prefs());

    await sos.adoptNativeSos();

    expect(created!['trigger'], 'power');
    expect(created!['location']['lat'], 27.7172, reason: "uses the service's GPS fix");
    expect(sos.sos?.id, 'a1');
    expect(sos.sosPending, isFalse);
    expect(sos.deliveries.map((d) => (d.contact.name, d.channel, d.state)), [
      ('Asha', 'sms', SendState.sent),
      ('Mina', 'sms', SendState.failed),
      ('Asha', 'call', SendState.sent),
    ]);
    final sms = native.where((c) => c.method == 'sendSms').toList();
    expect(sms, hasLength(2), reason: 'live link to both contacts; the first SOS SMS is not repeated');
    expect(sms.first.arguments['message'], contains('https://x.test/t/tok'));
    expect(native.map((c) => c.method), contains('clearNativeSos'));
    expect(reported.map((d) => d['channel']), unorderedEquals(['sms', 'sms', 'call']));
    expect(reported.where((d) => d['status'] == 'failed').single['detail'], 'No mobile network');

    // the service takes over the audio for this alert (uploads, listen-link SMS)
    expect(sos.recording, isTrue);
    final attach = native.singleWhere((c) => c.method == 'attachAlert');
    expect(attach.arguments, {'id': 'a1', 'shareUrl': 'https://x.test/t/tok'});
    sos.dispose();
  });

  test('shows an alert the service already created online, without texting again', () async {
    pending!['alertId'] = 'a9';
    pending!['online'] = true;
    final api = Api(client: MockClient((req) async {
      if (req.method == 'GET' && req.url.path == '/alerts/a9') {
        return http.Response(jsonEncode({
          'id': 'a9', 'kind': 'sos', 'trigger': 'power', 'status': 'active',
          'share_url': 'https://x.test/t/n9', 'started_at': DateTime.now().toUtc().toIso8601String(),
        }), 200);
      }
      return http.Response('{"detail":"unexpected ${req.method} ${req.url.path}"}', 500);
    }));
    await api.saveTokens({'access_token': 'a', 'refresh_token': 'r'});
    final session = Session(api)..contacts = [Contact(id: 'c1', name: 'Asha', phone: '+9779812345678')];
    final sos = SosController(api, session, Prefs());

    await sos.adoptNativeSos();

    expect(sos.sos?.id, 'a9');
    expect(sos.sosPending, isFalse);
    expect(native.where((c) => c.method == 'sendSms'), isEmpty, reason: 'the service already texted everyone');
    expect(sos.deliveries.every((d) => d.reported), isTrue, reason: 'the service reported them');
    expect(pending, isNull);
    sos.dispose();
  });

  test('waits for the service while it is still reaching the server', () async {
    pending!['online'] = true;
    final api = Api(client: MockClient((_) async => fail('the app must not create a second alert')));
    final sos = SosController(api, Session(api), Prefs());
    await sos.adoptNativeSos();
    expect(sos.sosPending, isTrue);
    expect(native.where((c) => c.method == 'sendSms'), isEmpty);
    sos.dispose();
  });

  test('drops a closed-app SOS older than 12 hours', () async {
    pending!['startedAt'] = DateTime.now().subtract(const Duration(hours: 13)).millisecondsSinceEpoch;
    final api = Api(client: MockClient((_) async => fail('must not call the server')));
    final sos = SosController(api, Session(api), Prefs());
    await sos.adoptNativeSos();
    expect(sos.sosActive, isFalse);
    expect(pending, isNull);
  });
}
