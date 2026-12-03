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

  static const terracotta = Color(0xFFC9431F);
  static const pine = Color(0xFF145C4C);

  @override
  State<WaselApp> createState() => _WaselAppState();
}

class _WaselAppState extends State<WaselApp> {
  final WaselApi _api = WaselApi();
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
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: WaselApp.terracotta,
          primary: WaselApp.terracotta,
          secondary: WaselApp.pine,
          surface: const Color(0xFFFFFBF7),
        ),
        scaffoldBackgroundColor: const Color(0xFFFFFBF7),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFE9E1D8)),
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
