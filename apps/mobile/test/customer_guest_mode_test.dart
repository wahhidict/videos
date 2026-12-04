import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wasel_mobile/api/wasel_api.dart';
import 'package:wasel_mobile/screens/customer_home_screen.dart';

class _GuestSessionStore implements WaselSessionStore {
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> write(String key, String value) async {}
  @override
  Future<void> delete(String key) async {}
}

void main() {
  testWidgets('guest can browse but needs login to access order history',
      (tester) async {
    var authRequested = false;
    var protectedRequests = 0;
    final client = MockClient((request) async {
      if (request.headers.containsKey('authorization')) protectedRequests++;
      if (request.url.path.endsWith('/restaurants')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'restaurant-1',
              'name_ar': 'مطعم التجربة',
              'description_ar': 'وجبات طازجة',
              'address_text': 'دمشق',
              'city_name': 'دمشق',
              'is_open_now': true,
              'is_temporarily_closed': false,
              'delivery_fee_paid_by': 'CUSTOMER',
              'delivery_fee': '10000',
              'min_order_amount': '50000',
              'rating_avg': '4.8',
              'rating_count': 12,
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path.endsWith('/restaurants/service-zones')) {
        return http.Response('[]', 200);
      }
      return http.Response('not found', 404);
    });
    final api = WaselApi(
      httpClient: client,
      sessionStore: _GuestSessionStore(),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: CustomerHomeScreen(
            api: api,
            session: null,
            onRequireAuth: () => authRequested = true,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    await tester.drag(
      find.byType(ListView).first,
      const Offset(0, -700),
    );
    await tester.pumpAndSettle();

    expect(find.text('مطعم التجربة'), findsOneWidget);
    expect(find.text('4.8'), findsOneWidget);
    expect(protectedRequests, 0);

    await tester.tap(find.text('طلباتي'));
    await tester.pumpAndSettle();
    expect(find.text('طلبك أقرب مما تتوقع'), findsOneWidget);
    await tester.tap(find.text('تسجيل الدخول أو إنشاء حساب'));
    expect(authRequested, isTrue);
    expect(protectedRequests, 0);
  });
}
