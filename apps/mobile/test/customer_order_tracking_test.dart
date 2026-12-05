import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wasel_mobile/api/wasel_api.dart';
import 'package:wasel_mobile/screens/order_tracking_screen.dart';

class _TrackingSessionStore implements WaselSessionStore {
  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<void> delete(String key) async {}
}

void main() {
  testWidgets('customer can view order progress and delivery details',
      (tester) async {
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
    });
    const order = {
      'id': 'order-1',
      'order_number': 'WSL-100001',
      'status': 'ON_THE_WAY',
      'delivery_address_text': 'دمشق - شارع بغداد',
      'total_customer_due': '65000',
      'status_history': [
        {
          'to_status': 'PENDING',
          'created_at': '2026-12-05T10:00:00.000Z',
          'note': 'تم استلام الطلب',
        },
        {
          'to_status': 'ON_THE_WAY',
          'created_at': '2026-12-05T10:20:00.000Z',
          'note': 'الكابتن في الطريق',
        },
      ],
    };

    final client = MockClient((request) async {
      if (request.url.path.endsWith('/orders')) {
        return http.Response(
          jsonEncode([order]),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('not found', 404);
    });
    final api = WaselApi(
      httpClient: client,
      sessionStore: _TrackingSessionStore(),
    );
    api.session = const AuthSession(
      accessToken: 'access',
      refreshToken: 'refresh',
      userId: 'customer-1',
      email: 'customer@example.com',
      roles: ['CUSTOMER'],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: OrderTrackingScreen(
            api: api,
            order: order,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.drag(find.byType(ListView), const Offset(0, -520));
    await tester.pumpAndSettle();

    expect(find.text('تتبّع الطلب'), findsOneWidget);
    expect(find.text('الكابتن في الطريق إليك'), findsOneWidget);
    expect(find.text('دمشق - شارع بغداد'), findsOneWidget);
    expect(find.text('سجل التحديثات'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
