import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'api/wasel_api.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const WaselApp());
}

class WaselApp extends StatefulWidget {
  const WaselApp({super.key});

  static const terracotta = Color(0xFFF1592A);
  static const pine = Color(0xFF145C4C);

  @override
  State<WaselApp> createState() => _WaselAppState();
}

class _WaselAppState extends State<WaselApp> {
  late final WaselApi _api = WaselApi(onSessionExpired: _onSessionExpired);
  AuthSession? _session;
  bool _restoringSession = true;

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
    setState(() => _session = null);
  }

  void _onAuthenticated(AuthSession session) {
    setState(() => _session = session);
  }

  void _onLogout() {
    _api.signOut();
    setState(() => _session = null);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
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
        dividerTheme:
            const DividerThemeData(color: Color(0xFFEEE5DC), thickness: 1),
        listTileTheme: const ListTileThemeData(
          iconColor: Color(0xFF145C4C),
          contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 3),
        ),
        appBarTheme: const AppBarTheme(
            backgroundColor: Color(0xFFFFF9F3),
            foregroundColor: Color(0xFF1F1C18),
            surfaceTintColor: Colors.transparent,
            elevation: 0),
        filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFF1592A),
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 48),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.all(Radius.circular(14))))),
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: WaselApp.terracotta,
          primary: WaselApp.terracotta,
          secondary: WaselApp.pine,
          surface: const Color(0xFFFFF9F3),
        ),
        scaffoldBackgroundColor: const Color(0xFFFFF9F3),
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
          ? const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            )
          : _session == null
              ? AuthScreen(api: _api, onAuthenticated: _onAuthenticated)
              : WaselHomeScreen(
                  api: _api,
                  session: _session!,
                  onLogout: _onLogout,
                ),
    );
  }
}
