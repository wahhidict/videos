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

class FlakyReadSessionStore extends MemorySessionStore {
  bool failNextRead = true;
  bool deleteCalled = false;

  @override
  Future<String?> read(String key) async {
    if (failNextRead) {
      failNextRead = false;
      throw const FileSystemException('temporary secure storage failure');
    }
    return super.read(key);
  }

  @override
  Future<void> delete(String key) async {
    deleteCalled = true;
    await super.delete(key);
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

  test(
      'preserves stored credentials after a transient secure-storage read failure',
      () async {
    final store = FlakyReadSessionStore()
      ..values[storageKey] = jsonEncode(sessionJson());
    final client = MockClient((request) async {
      expect(request.url.path, endsWith('/auth/me'));
      return http.Response('{}', 200);
    });
    final api = WaselApi(httpClient: client, sessionStore: store);

    await api.restoreSession();
    expect(api.session, isNull);
    expect(store.deleteCalled, isFalse);
    expect(store.values, contains(storageKey));

    await api.restoreSession();
    expect(api.session?.userId, 'user-1');
    expect(store.deleteCalled, isFalse);
    expect(store.values, contains(storageKey));
  });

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

  test('creates an order with the restored session bearer token', () async {
    final store = MemorySessionStore()
      ..values[storageKey] = jsonEncode(sessionJson());
    var orderRequestSeen = false;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/auth/me')) {
        expect(request.headers['authorization'], 'Bearer access-1');
        return http.Response('{}', 200);
      }
      if (request.url.path.endsWith('/orders')) {
        orderRequestSeen = true;
        expect(request.method, 'POST');
        expect(request.headers['authorization'], 'Bearer access-1');
        return http.Response('{"orderNumber":"W-1001"}', 201);
      }
      return http.Response('not found', 404);
    });

    final api = WaselApi(httpClient: client, sessionStore: store);
    await api.restoreSession();
    final order = await api.createOrder(
      restaurantId: 'restaurant-1',
      zoneId: 'zone-1',
      addressText: 'شارع الاختبار',
      lat: 33.5,
      lng: 36.3,
      phone: '0990000000',
      items: const [
        {'productId': 'product-1', 'quantity': 1, 'selectedOptionIds': []},
      ],
    );

    expect(orderRequestSeen, isTrue);
    expect(order['orderNumber'], 'W-1001');
  });

  test('reuses the persisted idempotency key after a lost response and app restart', () async {
    final store = MemorySessionStore();
    final observedKeys = <String>[];
    var loseFirstResponse = true;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/orders')) {
        final key = request.headers.entries
            .firstWhere((entry) => entry.key.toLowerCase() == 'idempotency-key')
            .value;
        observedKeys.add(key);
        if (loseFirstResponse) {
          loseFirstResponse = false;
          throw const SocketException('response lost after request dispatch');
        }
        return http.Response('{"orderNumber":"W-1002"}', 201);
      }
      return http.Response('not found', 404);
    });

    const List<Map<String, dynamic>> orderItems = [
      {'productId': 'product-1', 'quantity': 1, 'selectedOptionIds': []},
    ];
    final firstApi = WaselApi(httpClient: client, sessionStore: store)
      ..session = AuthSession.fromJson(sessionJson());

    await expectLater(
      firstApi.createOrder(
        restaurantId: 'restaurant-1',
        zoneId: 'zone-1',
        addressText: 'شارع الاختبار',
        lat: 33.5,
        lng: 36.3,
        phone: '0990000000',
        items: orderItems,
      ),
      throwsA(isA<SocketException>()),
    );

    final pendingStorageKey = 'wasel.pending-order.user-1';
    expect(store.values, contains(pendingStorageKey));
    final pending = jsonDecode(store.values[pendingStorageKey]!);
    expect((pending['payload'] as String).length, 64);
    expect(pending['key'], observedKeys.single);

    final restartedApi = WaselApi(httpClient: client, sessionStore: store)
      ..session = AuthSession.fromJson(sessionJson());
    final retriedOrder = await restartedApi.createOrder(
      restaurantId: 'restaurant-1',
      zoneId: 'zone-1',
      addressText: 'شارع الاختبار',
      lat: 33.5,
      lng: 36.3,
      phone: '0990000000',
      items: orderItems,
    );

    expect(retriedOrder['orderNumber'], 'W-1002');
    expect(observedKeys, hasLength(2));
    expect(observedKeys[1], observedKeys[0]);
    expect(store.values.containsKey(pendingStorageKey), isFalse);

    await restartedApi.createOrder(
      restaurantId: 'restaurant-1',
      zoneId: 'zone-1',
      addressText: 'شارع الاختبار',
      lat: 33.5,
      lng: 36.3,
      phone: '0990000000',
      items: orderItems,
    );
    expect(observedKeys, hasLength(3));
    expect(observedKeys[2], isNot(observedKeys[0]));
  });

  test('does not send a protected order request when the session is missing', () async {
    var requestCount = 0;
    final client = MockClient((request) async {
      requestCount++;
      return http.Response('{}', 201);
    });
    final api = WaselApi(
      httpClient: client,
      sessionStore: MemorySessionStore(),
    );

    await expectLater(
      api.createOrder(
        restaurantId: 'restaurant-1',
        zoneId: 'zone-1',
        addressText: 'شارع الاختبار',
        lat: 33.5,
        lng: 36.3,
        phone: '0990000000',
        items: const [],
      ),
      throwsA(
        isA<WaselApiException>().having(
          (error) => error.message,
          'message',
          contains('انتهت جلسة الدخول'),
        ),
      ),
    );
    expect(requestCount, 0);
  });

  test('keeps public restaurant discovery available without a session',
      () async {
    final client = MockClient((request) async {
      expect(request.url.path, endsWith('/restaurants'));
      expect(request.headers.containsKey('authorization'), isFalse);
      return http.Response('[]', 200);
    });
    final api = WaselApi(
      httpClient: client,
      sessionStore: MemorySessionStore(),
    );

    expect(await api.listRestaurants(), isEmpty);
  });

  test('public discovery never sends auth or refreshes a session after a 401',
      () async {
    final store = MemorySessionStore()
      ..values[storageKey] = jsonEncode(sessionJson());
    var refreshCalls = 0;
    var zoneCalls = 0;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/auth/me')) {
        expect(request.headers['authorization'], 'Bearer access-1');
        return http.Response('{}', 200);
      }
      if (request.url.path.endsWith('/restaurants')) {
        expect(request.headers.containsKey('authorization'), isFalse);
        return http.Response(
            '{"message":"temporary public endpoint error"}', 401);
      }
      if (request.url.path.endsWith('/restaurants/service-zones')) {
        zoneCalls++;
        expect(request.headers.containsKey('authorization'), isFalse);
        return http.Response('[]', 200);
      }
      if (request.url.path.endsWith('/auth/refresh')) {
        refreshCalls++;
        return http.Response('{"message":"refresh rejected"}', 401);
      }
      return http.Response('not found', 404);
    });

    final api = WaselApi(httpClient: client, sessionStore: store);
    await api.restoreSession();
    await expectLater(
      api.listRestaurants(),
      throwsA(isA<WaselApiException>()),
    );
    expect(await api.listServiceZones(), isEmpty);
    expect(zoneCalls, 1);
    expect(refreshCalls, 0);
    expect(api.session?.userId, 'user-1');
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

  test('preserves the saved session when refresh is denied with 403', () async {
    final store = MemorySessionStore()
      ..values[storageKey] = jsonEncode(sessionJson());
    var expiredCallbackCalled = false;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/auth/me')) {
        return http.Response('{"message":"unauthorized"}', 401);
      }
      return http.Response('{"message":"request blocked"}', 403);
    });

    final api = WaselApi(
      httpClient: client,
      sessionStore: store,
      onSessionExpired: () => expiredCallbackCalled = true,
    );
    await api.restoreSession();

    expect(api.session?.userId, 'user-1');
    expect(store.values, contains(storageKey));
    expect(expiredCallbackCalled, isFalse);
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
)));
    expect(pending['key'], observedKeys.single);

    // A new WaselApi instance simulates closing and reopening the application.
    final restartedApi = WaselApi(httpClient: client, sessionStore: store)
      ..session = AuthSession.fromJson(sessionJson());
    final retriedOrder = await restartedApi.createOrder(
      restaurantId: 'restaurant-1',
      zoneId: 'zone-1',
      addressText: 'شارع الاختبار',
      lat: 33.5,
      lng: 36.3,
      phone: '0990000000',
      items: orderItems,
    );

    expect(retriedOrder['orderNumber'], 'W-1002');
    expect(observedKeys, hasLength(2));
    expect(observedKeys[1], observedKeys[0]);
    expect(store.values, isNot(contains(pendingStorageKey)));

    // Once confirmed, a deliberate new checkout gets a fresh idempotency key.
    await restartedApi.createOrder(
      restaurantId: 'restaurant-1',
      zoneId: 'zone-1',
      addressText: 'شارع الاختبار',
      lat: 33.5,
      lng: 36.3,
      phone: '0990000000',
      items: orderItems,
    );
    expect(observedKeys, hasLength(3));
    expect(observedKeys[2], isNot(observedKeys[0]));
  });

  test('does not send a protected order request when the session is missing',
      () async {
    var requestCount = 0;
    final client = MockClient((request) async {
      requestCount++;
      return http.Response('{}', 201);
    });
    final api = WaselApi(
      httpClient: client,
      sessionStore: MemorySessionStore(),
    );

    await expectLater(
      api.createOrder(
        restaurantId: 'restaurant-1',
        zoneId: 'zone-1',
        addressText: 'شارع الاختبار',
        lat: 33.5,
        lng: 36.3,
        phone: '0990000000',
        items: const [],
      ),
      throwsA(
        isA<WaselApiException>().having(
          (error) => error.message,
          'message',
          contains('انتهت جلسة الدخول'),
        ),
      ),
    );
    expect(requestCount, 0);
  });

  test('keeps public restaurant discovery available without a session',
      () async {
    final client = MockClient((request) async {
      expect(request.url.path, endsWith('/restaurants'));
      expect(request.headers.containsKey('authorization'), isFalse);
      return http.Response('[]', 200);
    });
    final api = WaselApi(
      httpClient: client,
      sessionStore: MemorySessionStore(),
    );

    expect(await api.listRestaurants(), isEmpty);
  });

  test('public discovery never sends auth or refreshes a session after a 401',
      () async {
    final store = MemorySessionStore()
      ..values[storageKey] = jsonEncode(sessionJson());
    var refreshCalls = 0;
    var zoneCalls = 0;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/auth/me')) {
        expect(request.headers['authorization'], 'Bearer access-1');
        return http.Response('{}', 200);
      }
      if (request.url.path.endsWith('/restaurants')) {
        expect(request.headers.containsKey('authorization'), isFalse);
        return http.Response(
            '{"message":"temporary public endpoint error"}', 401);
      }
      if (request.url.path.endsWith('/restaurants/service-zones')) {
        zoneCalls++;
        expect(request.headers.containsKey('authorization'), isFalse);
        return http.Response('[]', 200);
      }
      if (request.url.path.endsWith('/auth/refresh')) {
        refreshCalls++;
        return http.Response('{"message":"refresh rejected"}', 401);
      }
      return http.Response('not found', 404);
    });

    final api = WaselApi(httpClient: client, sessionStore: store);
    await api.restoreSession();
    await expectLater(
      api.listRestaurants(),
      throwsA(isA<WaselApiException>()),
    );
    expect(await api.listServiceZones(), isEmpty);
    expect(zoneCalls, 1);
    expect(refreshCalls, 0);
    expect(api.session?.userId, 'user-1');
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

  test('preserves the saved session when refresh is denied with 403', () async {
    final store = MemorySessionStore()
      ..values[storageKey] = jsonEncode(sessionJson());
    var expiredCallbackCalled = false;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/auth/me')) {
        return http.Response('{"message":"unauthorized"}', 401);
      }
      return http.Response('{"message":"request blocked"}', 403);
    });

    final api = WaselApi(
      httpClient: client,
      sessionStore: store,
      onSessionExpired: () => expiredCallbackCalled = true,
    );
    await api.restoreSession();

    expect(api.session?.userId, 'user-1');
    expect(store.values, contains(storageKey));
    expect(expiredCallbackCalled, isFalse);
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
