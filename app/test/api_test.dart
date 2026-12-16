import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:safeher/api/api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('refreshes an expired access token once and retries', () async {
    var refreshCalls = 0;
    final client = MockClient((req) async {
      if (req.url.path == '/auth/refresh') {
        refreshCalls++;
        expect(jsonDecode(req.body)['refresh_token'], 'r1');
        return http.Response(jsonEncode({'access_token': 'a2', 'refresh_token': 'r2'}), 200);
      }
      if (req.headers['Authorization'] == 'Bearer a2') return http.Response('{"ok":true}', 200);
      return http.Response('{"detail":"Not signed in"}', 401);
    });
    final api = Api(client: client);
    await api.saveTokens({'access_token': 'a1', 'refresh_token': 'r1'});

    final results = await Future.wait([api.get('/me'), api.get('/contacts')]);
    expect(results, everyElement({'ok': true}));
    expect(refreshCalls, 1, reason: 'parallel 401s share one refresh');
    expect(api.refreshToken, 'r2');
  });

  test('signs out when the refresh token is rejected', () async {
    var expired = false;
    final api = Api(client: MockClient((_) async => http.Response('{"detail":"Session expired"}', 401)))
      ..onSessionExpired = () => expired = true;
    await api.saveTokens({'access_token': 'a1', 'refresh_token': 'r1'});
    await expectLater(api.get('/me'), throwsA(isA<ApiException>().having((e) => e.status, 'status', 401)));
    expect(expired, isTrue);
    expect(api.hasSession, isFalse);
  });

  test('turns FastAPI errors into readable messages', () async {
    final api = Api(client: MockClient((req) async => req.url.path == '/a'
        ? http.Response('{"detail":"This number is already a trusted contact"}', 409)
        : http.Response('{"detail":[{"msg":"Value error, Enter a valid phone number"}]}', 422)));
    await expectLater(api.postPublic('/a', {}), throwsA(predicate((e) => e.toString() == 'This number is already a trusted contact')));
    await expectLater(api.postPublic('/b', {}), throwsA(predicate((e) => e.toString() == 'Enter a valid phone number')));
  });

  test('reports network failures as offline, not as server errors', () async {
    final api = Api(client: MockClient((_) async => throw http.ClientException('no route')));
    await expectLater(api.postPublic('/auth/login', {}), throwsA(isA<ApiException>().having((e) => e.isNetwork, 'isNetwork', true)));
  });
}
