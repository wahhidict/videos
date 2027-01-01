import 'package:flutter_test/flutter_test.dart';
import 'package:wasel_mobile/utils/wasel_role_destination.dart';

void main() {
  group('WASEL role routing', () {
    test('customer opens customer home', () {
      expect(
        resolveWaselRoleDestination(['CUSTOMER']),
        WaselRoleDestination.customer,
      );
    });

    test('restaurant owner and staff open restaurant home', () {
      expect(
        resolveWaselRoleDestination(['RESTAURANT_OWNER']),
        WaselRoleDestination.restaurant,
      );
      expect(
        resolveWaselRoleDestination(['RESTAURANT_STAFF']),
        WaselRoleDestination.restaurant,
      );
    });

    test('driver opens driver home', () {
      expect(
        resolveWaselRoleDestination(['DRIVER']),
        WaselRoleDestination.driver,
      );
    });

    test('admin and super admin are routed to web-only admin screen', () {
      expect(
        resolveWaselRoleDestination(['ADMIN']),
        WaselRoleDestination.admin,
      );
      expect(
        resolveWaselRoleDestination(['SUPER_ADMIN']),
        WaselRoleDestination.admin,
      );
    });

    test('admin takes precedence over any operational role', () {
      expect(
        resolveWaselRoleDestination(['CUSTOMER', 'ADMIN']),
        WaselRoleDestination.admin,
      );
    });
  });
}
