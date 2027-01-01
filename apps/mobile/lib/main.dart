import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:google_fonts/google_fonts.dart';

import 'api/wasel_api.dart';
import 'services/wasel_supabase.dart';
import 'screens/auth_screen.dart';
import 'screens/customer_home_screen.dart';
import 'screens/home_screen.dart';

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
  }

  void _onSessionExpired() {
    if (!mounted || _session == null) return;
    setState(() {
      _session = null;
      _isGuestMode = false;
    });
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

  void _onAuthenticated(AuthSession session) {
    if (!mounted) return;
    setState(() {
      _session = session;
      _isGuestMode = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _navigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute<void>(
          builder: (_) => _isAdminRole(session) ? AdminWebOnlyScreen(onLogout: _onLogout) : WaselHomeScreen(api: _api, session: session, onLogout: _onLogout),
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

  void _onLogout() {
    _api.signOut();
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
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'واصل | WASEL',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xFFEEE5DC)),
          ),
        ),
        dividerTheme: const DividerThemeData(
          color: Color(0xFFEEE5DC),
          thickness: 1,
        ),
        listTileTheme: const ListTileThemeData(
          iconColor: Color(0xFF145C4C),
          contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 3),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFFFF9F3),
          foregroundColor: Color(0xFF1F1C18),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFF1592A),
            foregroundColor: Colors.white,
            minimumSize: const Size(0, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(14)),
            ),
          ),
        ),
        useMaterial3: true,
        fontFamily: GoogleFonts.ibmPlexSansArabic().fontFamily,
        colorScheme: ColorScheme.fromSeed(
          seedColor: WaselApp.terracotta,
          primary: WaselApp.terracotta,
          secondary: WaselApp.pine,
          surface: const Color(0xFFFAF8F5),
        ),
        scaffoldBackgroundColor: const Color(0xFFFAF8F5),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFEEE5DC)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFE9E1D8)),
          ),
        ),
      ),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: _restoringSession
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : _session != null
          ? _isAdminRole(_session!) ? AdminWebOnlyScreen(onLogout: _onLogout) : WaselHomeScreen(api: _api, session: _session!, onLogout: _onLogout)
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
