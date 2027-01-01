import 'package:flutter/widgets.dart';

import '../api/wasel_api.dart';
import 'home_screen.dart';

/// Restaurant-only route entry. Shared order workflow primitives remain in
/// WaselHomeScreen while role-specific actions are gated by the session role.
class RestaurantHomeScreen extends WaselHomeScreen {
  const RestaurantHomeScreen({
    super.key,
    required super.api,
    required super.session,
    required super.onLogout,
  }) : assert(
          session.roles.contains('RESTAURANT_OWNER') ||
              session.roles.contains('RESTAURANT_STAFF'),
        );
}
