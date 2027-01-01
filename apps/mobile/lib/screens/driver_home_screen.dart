import 'package:flutter/widgets.dart';

import '../api/wasel_api.dart';
import 'home_screen.dart';

/// Driver-only route entry. Shared order workflow primitives remain in
/// WaselHomeScreen so the driver and merchant cannot diverge on status rules.
class DriverHomeScreen extends WaselHomeScreen {
  const DriverHomeScreen({
    super.key,
    required super.api,
    required super.session,
    required super.onLogout,
  }) : assert(session.roles.contains('DRIVER'));
}
