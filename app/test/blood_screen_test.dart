import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:safeher/api/api.dart';
import 'package:safeher/api/models.dart';
import 'package:safeher/screens/blood_screen.dart';
import 'package:safeher/state/blood.dart';
import 'package:safeher/state/session.dart';
import 'package:safeher/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> req(String id, String group,
        {String urgency = 'urgent', bool mine = false, bool canDonate = true, String? myOffer,
        String? contactName, String? contactPhone, List<Map<String, dynamic>> offers = const []}) =>
    {
      'id': id, 'blood_group': group, 'units': 2, 'hospital': 'Koshi Hospital', 'district': 'Morang',
      'lat': null, 'lng': null, 'urgency': urgency, 'needed_by': null, 'note': 'Surgery tonight',
      'status': 'open', 'created_at': DateTime.now().toUtc().toIso8601String(),
      'expires_at': DateTime.now().toUtc().add(const Duration(days: 7)).toIso8601String(),
      'offers': offers.length, 'mine': mine, 'can_donate': canDonate, 'my_offer': myOffer,
      'contact_name': contactName, 'contact_phone': contactPhone, 'offer_list': offers,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> calls;
  late List<Map<String, dynamic>> feed, mine, offered;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    calls = [];
    messenger.setMockMethodCallHandler(const MethodChannel('flutter.baseflow.com/geolocator'), (call) async => null);
    messenger.setMockMethodCallHandler(const MethodChannel('safeher/native'), (call) async => null);
  });

  Future<BloodController> pump(WidgetTester t) async {
    final api = Api(client: MockClient((r) async {
      calls.add('${r.method} ${r.url.path}');
      final body = switch ('${r.method} ${r.url.path}') {
        'GET /blood/requests' => feed,
        'GET /blood/requests/mine' => mine,
        'GET /blood/offers/mine' => offered,
        'POST /blood/requests/r1/offer' => req('r1', 'B+', myOffer: 'pending', offers: const []),
        'POST /blood/offers/o1/accept' => req('m1', 'A+', mine: true, canDonate: false, offers: [
            {'id': 'o1', 'request_id': 'm1', 'request_group': 'A+', 'donor_group': 'O+', 'status': 'accepted',
             'created_at': DateTime.now().toUtc().toIso8601String(), 'donor_name': 'Bina Gurung', 'donor_phone': '+9779841000002'},
          ]),
        _ => throw StateError('unexpected ${r.url}'),
      };
      return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});
    }));
    final session = Session(api)..user = User(id: 'u', fullName: 'Sita', phone: '+9779841000001', bloodGroup: 'O+', bloodDonor: true);
    final blood = BloodController(api, session);
    await t.pumpWidget(MultiProvider(
      providers: [ChangeNotifierProvider.value(value: session), ChangeNotifierProvider.value(value: blood)],
      child: MaterialApp(theme: buildTheme(), home: const BloodScreen(active: true)),
    ));
    await t.pumpAndSettle();
    return blood;
  }

  testWidgets('requests show no identity; a compatible donor can offer', (t) async {
    feed = [req('r1', 'B+', urgency: 'critical'), req('r2', 'AB-', canDonate: false)];
    mine = [];
    offered = [];
    await pump(t);

    expect(find.text('CRITICAL'), findsOneWidget);
    expect(find.text('Koshi Hospital'), findsNWidgets(2));
    expect(find.text('O+ can\'t be given to AB- · No donor yet'), findsOneWidget);
    expect(find.textContaining('9841'), findsNothing);

    await t.tap(find.widgetWithText(FilledButton, 'I can donate'));
    await t.pumpAndSettle();
    expect(find.text('Offer to donate B+?'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Offer to donate'));
    await t.pumpAndSettle();
    expect(calls, contains('POST /blood/requests/r1/offer'));
    expect(find.text('You offered · waiting for them to accept'), findsOneWidget);
  });

  testWidgets('accepting an offer reveals the donor to her', (t) async {
    feed = [];
    offered = [];
    mine = [
      req('m1', 'A+', mine: true, canDonate: false, offers: [
        {'id': 'o1', 'request_id': 'm1', 'request_group': 'A+', 'donor_group': 'O+', 'status': 'pending',
         'created_at': DateTime.now().toUtc().toIso8601String(), 'donor_name': null, 'donor_phone': null},
      ]),
    ];
    final blood = await pump(t);
    expect(blood.pendingOffers, 1);

    await t.tap(find.text('Mine'));
    await t.pumpAndSettle();
    expect(find.text('A O+ donor'), findsOneWidget);
    await t.ensureVisible(find.widgetWithText(FilledButton, 'Accept'));
    await t.tap(find.widgetWithText(FilledButton, 'Accept'));
    await t.pumpAndSettle();
    expect(find.text('Bina Gurung'), findsOneWidget);
    expect(find.text('+9779841000002'), findsOneWidget);
    expect(blood.pendingOffers, 0);
  });
}
