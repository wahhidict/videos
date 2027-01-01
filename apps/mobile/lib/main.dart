import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'api/wasel_api.dart';
import 'services/wasel_supabase.dart';
import 'screens/auth_screen.dart';
import 'screens/customer_home_screen.dart';
import 'screens/driver_home_screen.dart';
import 'screens/restaurant_home_screen.dart';
import 'theme/wasel_theme.dart';
import 'widgets/wasel_state_widgets.dart';
import 'utils/wasel_role_destination.dart';
import 'services/wasel_push_token_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await WaselSupabase.initializeIfConfigured();
  runApp(const WaselApp());
}

class WaselApp extends StatefulWidget {
  const WaselApp({super.key});

  static const terracotta = Color(0xFFF25C2A);
  static const pine = Color(0xFF0E4D3B);

  @override
  State<WaselApp> createState() => _WaselAppState();
}

class _WaselAppState extends State<WaselApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final WaselApi _api = WaselApi(onSessionExpired: _onSessionExpired);
  final WaselPushTokenService _pushTokens = WaselPushTokenService();
  AuthSession? _session;
  bool _restoringSession = true;
  bool _isGuestMode = false;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    await _api.restoreSession();
    if (!mounted) return;
    setState(() {
      _session = _api.session;
      _restoringSession = false;
    });
    if (_session != null) unawaited(_pushTokens.registerCurrentDevice());
  }

  void _onSessionExpired() {
    if (!mounted || _session == null) return;
    setState(() {
      _session = null;
      _isGuestMode = false;
    });
    unawaited(_pushTokens.revokeCurrentDevice());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _navigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute<void>(
          builder: (_) => AuthScreen(
            api: _api,
            onAuthenticated: _onAuthenticated,
            onBrowseAsGuest: _onBrowseAsGuest,
          ),
        ),
        (route) => false,
      );
    });
  }

  bool _isAdminRole(AuthSession session) => session.roles.contains('ADMIN') || session.roles.contains('SUPER_ADMIN');

  Widget _roleHome(AuthSession session) {
    switch (resolveWaselRoleDestination(session.roles)) {
      case WaselRoleDestination.admin:
        return AdminWebOnlyScreen(onLogout: _onLogout);
      case WaselRoleDestination.driver:
        return DriverHomeScreen(api: _api, session: session, onLogout: _onLogout);
      case WaselRoleDestination.restaurant:
        return RestaurantHomeScreen(api: _api, session: session, onLogout: _onLogout);
      case WaselRoleDestination.customer:
        return CustomerHomeScreen(api: _api, session: session, onLogout: _onLogout);
    }
  }

  void _onAuthenticated(AuthSession session) {
    if (!mounted) return;
    setState(() {
      _session = session;
      _isGuestMode = false;
    });
    unawaited(_pushTokens.registerCurrentDevice());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _navigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute<void>(
          builder: (_) => _roleHome(session),
        ),
        (route) => false,
      );
    });
  }

  void _onBrowseAsGuest() {
    if (!mounted) return;
    setState(() => _isGuestMode = true);
  }

  void _showAuthFromGuest() {
    _navigatorKey.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => AuthScreen(
          api: _api,
          onAuthenticated: _onAuthenticated,
          onBrowseAsGuest: () {
            _navigatorKey.currentState?.pop();
          },
        ),
      ),
    );
  }

  Future<void> _onLogout() async {
    await _pushTokens.revokeCurrentDevice();
    await _api.signOut();
    if (mounted) {
      setState(() {
        _session = null;
        _isGuestMode = false;
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _navigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute<void>(
          builder: (_) => AuthScreen(
            api: _api,
            onAuthenticated: _onAuthenticated,
            onBrowseAsGuest: _onBrowseAsGuest,
          ),
        ),
        (route) => false,
      );
    });
  }

  @override
  void dispose() {
    unawaited(_pushTokens.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'واصل | WASEL',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: WaselTheme.light,
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: _restoringSession
          ? const Scaffold(body: WaselLoadingState(message: 'جارٍ استعادة الجلسة...'))
          : _session != null
          ? _roleHome(_session!)
          : _isGuestMode
          ? CustomerHomeScreen(
              api: _api,
              session: null,
              onRequireAuth: _showAuthFromGuest,
            )
          : AuthScreen(
              api: _api,
              onAuthenticated: _onAuthenticated,
              onBrowseAsGuest: _onBrowseAsGuest,
              ),
    );
  }
}


class AdminWebOnlyScreen extends StatelessWidget {
  const AdminWebOnlyScreen({super.key, required this.onLogout});
  final VoidCallback onLogout;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('إدارة واصل'), actions: [TextButton(onPressed: onLogout, child: const Text('تسجيل الخروج'))]),
    body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.admin_panel_settings_outlined, size: 56),
      const SizedBox(height: 16),
      const Text('لوحة الإدارة متاحة عبر الويب فقط', textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
      const SizedBox(height: 10),
      const Text('افتح لوحة إدارة واصل من المتصفح لإدارة المنصة.', textAlign: TextAlign.center),
      const SizedBox(height: 18),
      const SelectableText('https://videos-dh7.pages.dev', textAlign: TextAlign.center),
    ]))),
  );
}
