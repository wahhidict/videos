import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wasel_mobile/api/wasel_api.dart';
import 'package:wasel_mobile/screens/home_screen.dart';

class _PendingDriverApi extends WaselApi {
  _PendingDriverApi();

  bool? requestedDriverOffers;
  bool setOnlineCalled = false;

  @override
  Future<Map<String, dynamic>> getDriverWallet() async => {
    'profile': {
      'is_active': true,
      'is_verified': false,
      'zone_id': 'damascus-test-zone',
      'zone_is_active': true,
      'zone_name_ar': 'دمشق - نطاق اختبار تجريبي',
      'is_online': false,
    },
    'wallet': {'prepaid_balance_p': '0.00'},
    'receivables': <Map<String, dynamic>>[],
    'topupRequests': <Map<String, dynamic>>[],
    'transactions': <Map<String, dynamic>>[],
  };

  @override
  Future<List<Map<String, dynamic>>> listOrders({
    bool includeDriverOffers = false,
  }) async {
    requestedDriverOffers = includeDriverOffers;
    return <Map<String, dynamic>>[];
  }

  @override
  Future<Map<String, dynamic>> setDriverOnline(bool online) async {
    setOnlineCalled = true;
    return {'is_online': online};
  }
}

void main() {
  testWidgets(
    'pending driver cannot go online, top up, or load dispatch offers',
    (tester) async {
      final api = _PendingDriverApi();
      final session = AuthSession(
        accessToken: 'access',
        refreshToken: 'refresh',
        userId: 'pending-driver',
        email: 'pending.driver@example.com',
        roles: const ['DRIVER'],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: WaselHomeScreen(
            api: api,
            session: session,
            onLogout: () {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('حسابك قيد مراجعة الإدارة'), findsOneWidget);
      expect(
        find.text('استقبال الطلبات غير متاح حالياً'),
        findsOneWidget,
      );
      final toggle = tester.widget<SwitchListTile>(
        find.byType(SwitchListTile).first,
      );
      expect(toggle.onChanged, isNull);

      final topUp = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'طلب شحن الرصيد'),
      );
      expect(topUp.onPressed, isNull);
      expect(api.requestedDriverOffers, isFalse);
      expect(api.setOnlineCalled, isFalse);
    },
  );
}
