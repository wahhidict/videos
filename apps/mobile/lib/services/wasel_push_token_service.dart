import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'wasel_supabase.dart';

/// Optional FCM token lifecycle. It intentionally does not initialize Firebase:
/// without real native Firebase configuration this service is a safe no-op.
class WaselPushTokenService {
  StreamSubscription<String>? _refreshSubscription;
  String? _lastRegisteredToken;

  bool get isConfigured {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return false;
    try {
      return Firebase.apps.isNotEmpty && WaselSupabase.isInitialized;
    } catch (_) {
      return false;
    }
  }

  Future<bool> registerCurrentDevice() async {
    if (!isConfigured || WaselSupabase.client.auth.currentUser == null) {
      return false;
    }
    try {
      final messaging = FirebaseMessaging.instance;
      final permission = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (permission.authorizationStatus == AuthorizationStatus.denied) {
        return false;
      }
      final token = await messaging.getToken();
      if (token == null || token.trim().isEmpty) return false;
      await _saveToken(token);
      _refreshSubscription ??= messaging.onTokenRefresh.listen((next) {
        unawaited(_saveToken(next));
      });
      return true;
    } catch (error) {
      debugPrint('WASEL push registration skipped: $error');
      return false;
    }
  }

  Future<void> _saveToken(String token) async {
    if (!isConfigured || WaselSupabase.client.auth.currentUser == null) return;
    final platform = Platform.isAndroid ? 'ANDROID' : 'IOS';
    await WaselSupabase.client.from('device_push_tokens').upsert({
      'token': token,
      'provider': 'FCM',
      'platform': platform,
      'last_seen_at': DateTime.now().toUtc().toIso8601String(),
      'revoked_at': null,
    }, onConflict: 'token');
    _lastRegisteredToken = token;
  }

  Future<void> revokeCurrentDevice() async {
    await _refreshSubscription?.cancel();
    _refreshSubscription = null;
    if (!isConfigured) return;
    try {
      final token = _lastRegisteredToken ??
          await FirebaseMessaging.instance.getToken();
      _lastRegisteredToken = null;
      if (token == null || token.isEmpty) return;
      await WaselSupabase.client
          .from('device_push_tokens')
          .update({'revoked_at': DateTime.now().toUtc().toIso8601String()})
          .eq('token', token);
    } catch (error) {
      debugPrint('WASEL push token revoke deferred: $error');
    }
  }

  Future<void> dispose() async {
    await _refreshSubscription?.cancel();
    _refreshSubscription = null;
  }
}
