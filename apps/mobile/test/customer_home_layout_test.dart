import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wasel_mobile/api/wasel_api.dart';
import 'package:wasel_mobile/screens/customer_home_screen.dart';

class _MemorySessionStore implements WaselSessionStore {
  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<void> delete(String key) async {}
}

void main() {
  testWidgets(
    'customer home banner and restaurant cards fit common phone widths',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      const restaurant = {
        'id': 'restaurant-1',
        'name_ar': 'مطعم التجربة',
        'description_ar': 'وجبات طازجة يومياً',
        'address_text': 'دمشق - شارع الاختبار',
        'city_name': 'دمشق',
        'is_open_now': true,
        'is_temporarily_closed': false,
        'delivery_fee_paid_by': 'RESTAURANT',
        'delivery_fee': '0',
        'min_order_amount': '50000',
      };

      for (final size in const [Size(320, 800), Size(393, 852)]) {
        tester.view.physicalSize = size;
        final client = MockClient((request) async {
          if (request.url.path.endsWith('/restaurants')) {
            return http.Response(
              jsonEncode([restaurant]),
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
          sessionStore: _MemorySessionStore(),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: CustomerHomeScreen(
                key: ValueKey(size.width),
                api: api,
                session: const AuthSession(
                  accessToken: 'access',
                  refreshToken: 'refresh',
                  userId: 'customer-1',
                  email: 'customer@example.com',
                  roles: ['CUSTOMER'],
                ),
                onLogout: () {},
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.text('واصل | WASEL'), findsOneWidget);
        expect(find.text('التوصيل إلى'), findsOneWidget);
        expect(
          tester.takeException(),
          isNull,
          reason: 'Responsive layout must not overflow on a narrow phone',
        );
      }
    },
  );
}
