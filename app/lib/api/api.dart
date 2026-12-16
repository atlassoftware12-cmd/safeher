import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../config.dart';

class ApiException implements Exception {
  final int? status;
  final String message;
  ApiException(this.status, this.message);

  bool get isNetwork => status == null;
  @override
  String toString() => message;
}

/// REST client. Keeps the JWT pair in the Android Keystore-backed secure storage and
/// refreshes the access token once on 401, so a user is never signed out mid-emergency
/// just because a 30-minute token expired.
class Api {
  Api({http.Client? client, FlutterSecureStorage? storage})
      : _http = client ?? http.Client(),
        _storage = storage ?? const FlutterSecureStorage();

  final http.Client _http;
  final FlutterSecureStorage _storage;
  String? _access;
  String? _refresh;
  Future<bool>? _refreshing;

  /// Called when the refresh token is rejected: the app goes back to sign-in.
  void Function()? onSessionExpired;

  bool get hasSession => _refresh != null;
  String? get refreshToken => _refresh;

  Future<void> loadTokens() async {
    _access = await _storage.read(key: 'access');
    _refresh = await _storage.read(key: 'refresh');
  }

  Future<void> saveTokens(Map<String, dynamic> pair) async {
    _access = pair['access_token'] as String;
    _refresh = pair['refresh_token'] as String;
    await _storage.write(key: 'access', value: _access);
    await _storage.write(key: 'refresh', value: _refresh);
  }

  Future<void> clearTokens() async {
    _access = _refresh = null;
    await _storage.delete(key: 'access');
    await _storage.delete(key: 'refresh');
  }

  Future<dynamic> get(String path, {Duration timeout = const Duration(seconds: 15)}) =>
      _send('GET', path, timeout: timeout);
  Future<dynamic> post(String path, [Object? body, Duration timeout = const Duration(seconds: 15)]) =>
      _send('POST', path, body: body, timeout: timeout);
  Future<dynamic> put(String path, [Object? body]) => _send('PUT', path, body: body);
  Future<dynamic> patch(String path, [Object? body]) => _send('PATCH', path, body: body);
  Future<dynamic> delete(String path, [Object? body]) => _send('DELETE', path, body: body);

  /// Revokes this phone's SOS key (the key itself is the credential).
  Future<void> revokeSosKey(String key) =>
      _send('DELETE', '/me/sos-key', auth: false, headers: {'X-SOS-Key': key}, timeout: const Duration(seconds: 10));

  /// Uploads a file's bytes as-is (audio clips). Long timeout for slow mobile data.
  Future<dynamic> putBytes(String path, List<int> bytes, String contentType) =>
      _send('PUT', path, bytes: bytes, contentType: contentType, timeout: const Duration(seconds: 60));

  /// For endpoints that don't need a signed-in user (login, register). Long timeout:
  /// a free-tier server can take ~30-50 s to wake up.
  Future<dynamic> postPublic(String path, Object body) =>
      _send('POST', path, body: body, auth: false, timeout: const Duration(seconds: 60));

  /// Wakes a sleeping free-tier server at launch, so it's ready before an SOS.
  void warmUp() {
    _http.get(Uri.parse('${Config.apiBaseUrl}/health')).timeout(const Duration(seconds: 60)).ignore();
  }

  Future<dynamic> _send(String method, String path,
      {Object? body, List<int>? bytes, String? contentType, bool auth = true, Map<String, String>? headers,
      Duration timeout = const Duration(seconds: 15), bool retried = false}) async {
    final req = http.Request(method, Uri.parse('${Config.apiBaseUrl}$path'));
    req.headers['Accept'] = 'application/json';
    if (headers != null) req.headers.addAll(headers);
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    } else if (bytes != null) {
      req.bodyBytes = bytes;
      req.headers['Content-Type'] = contentType ?? 'application/octet-stream';
    }
    if (auth && _access != null) req.headers['Authorization'] = 'Bearer $_access';

    http.Response res;
    try {
      res = await http.Response.fromStream(await _http.send(req).timeout(timeout));
    } on TimeoutException {
      throw ApiException(null, 'The server took too long to respond');
    } on SocketException {
      throw ApiException(null, 'No connection to the SafeHer server');
    } on http.ClientException {
      throw ApiException(null, 'No connection to the SafeHer server');
    }

    if (res.statusCode == 401 && auth && !retried && _refresh != null) {
      if (await _refreshTokens()) {
        return _send(method, path,
            body: body, bytes: bytes, contentType: contentType, auth: auth, timeout: timeout, retried: true);
      }
    }
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return res.body.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
    }
    throw ApiException(res.statusCode, _errorMessage(res));
  }

  Future<bool> _refreshTokens() {
    // Several requests can hit 401 together; refresh once and let them all wait on it.
    return _refreshing ??= () async {
      try {
        final pair = await _send('POST', '/auth/refresh', body: {'refresh_token': _refresh}, auth: false);
        await saveTokens(pair as Map<String, dynamic>);
        return true;
      } on ApiException catch (e) {
        if (e.status == 401) {
          await clearTokens();
          onSessionExpired?.call();
        }
        return false;
      } finally {
        _refreshing = null;
      }
    }();
  }

  static String _errorMessage(http.Response res) {
    try {
      final detail = (jsonDecode(utf8.decode(res.bodyBytes)) as Map)['detail'];
      if (detail is String) return detail;
      if (detail is List && detail.isNotEmpty) {
        // FastAPI validation errors: "Value error, Enter a valid phone number"
        final msg = (detail.first as Map)['msg'] as String;
        return msg.replaceFirst('Value error, ', '');
      }
    } catch (_) {}
    return 'Something went wrong (${res.statusCode})';
  }
}
