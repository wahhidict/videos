import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wasel_mobile/api/wasel_api.dart';

class MemorySessionStore implements WaselSessionStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

Map<String, dynamic> sessionJson({
  String access = 'access-1',
  String refresh = 'refresh-1',
}) =>
    {
      'accessToken': access,
      'refreshToken': refresh,
      'userId': 'user-1',
      'email': 'restaurant@example.com',
      'roles': ['RESTAURANT_OWNER'],
    };

void main() {
  const storageKey = 'wasel.auth.session.v1';

  test('restores a saved session after creating a new API instance', () async {
    final store = MemorySessionStore()
      ..values[storageKey] = jsonEncode(sessionJson());
    final client = MockClient((request) async {
      expect(request.url.path, endsWith('/auth/me'));
      expect(request.headers['authorization'], 'Bearer access-1');
      return http.Response('{}', 200);
    });

    final api = WaselApi(httpClient: client, sessionStore: store);
    await api.restoreSession();

    expect(api.session?.userId, 'user-1');
    expect(api.session?.roles, ['RESTAURANT_OWNER']);
    expect(store.values, contains(storageKey));
  });

  test('refreshes an expired access token and persists token rotation',
      () async {
    final store = MemorySessionStore()
      ..values[storageKey] = jsonEncode(sessionJson());
    var meCalls = 0;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/auth/me')) {
        meCalls++;
        return meCalls == 1
            ? http.Response('{"message":"expired"}', 401)
            : http.Response('{}', 200);
      }
      if (request.url.path.endsWith('/auth/refresh')) {
        return http.Response(
            jsonEncode(sessionJson(
              access: 'access-2',
              refresh: 'refresh-2',
            )),
            200);
      }
      return http.Response('not found', 404);
    });

    final api = WaselApi(httpClient: client, sessionStore: store);
    await api.restoreSession();

    expect(meCalls, 2);
    expect(api.session?.accessToken, 'access-2');
    expect(api.session?.refreshToken, 'refresh-2');
    expect(jsonDecode(store.values[storageKey]!)['refreshToken'], 'refresh-2');
  });

  test('keeps the saved session when the network is temporarily unavailable',
      () async {
    final store = MemorySessionStore()
      ..values[storageKey] = jsonEncode(sessionJson());
    final client =
        MockClient((_) async => throw const SocketException('offline'));

    final api = WaselApi(httpClient: client, sessionStore: store);
    await api.restoreSession();

    expect(api.session?.userId, 'user-1');
    expect(store.values, contains(storageKey));
  });

  test('preserves the session if refresh cannot reach the server', () async {
    final store = MemorySessionStore()
      ..values[storageKey] = jsonEncode(sessionJson());
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/auth/me')) {
        return http.Response('{"message":"expired"}', 401);
      }
      throw const SocketException('offline during refresh');
    });

    final api = WaselApi(httpClient: client, sessionStore: store);
    await api.restoreSession();

    expect(api.session?.userId, 'user-1');
    expect(store.values, contains(storageKey));
  });

  test('clears the app session only when the refresh token is rejected',
      () async {
    final store = MemorySessionStore()
      ..values[storageKey] = jsonEncode(sessionJson());
    var expiredCallbackCalled = false;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/auth/me')) {
        return http.Response('{"message":"unauthorized"}', 401);
      }
      return http.Response('{"message":"refresh rejected"}', 401);
    });

    final api = WaselApi(
      httpClient: client,
      sessionStore: store,
      onSessionExpired: () => expiredCallbackCalled = true,
    );
    await api.restoreSession();

    expect(api.session, isNull);
    expect(store.values, isNot(contains(storageKey)));
    expect(expiredCallbackCalled, isTrue);
  });
}
