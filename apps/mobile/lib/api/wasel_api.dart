import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../services/wasel_supabase.dart';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class AuthSession {
  const AuthSession({
    required this.accessToken,
    required this.refreshToken,
    required this.userId,
    required this.email,
    required this.roles,
  });

  final String accessToken;
  final String refreshToken;
  final String userId;
  final String email;
  final List<String> roles;

  Map<String, dynamic> toJson() => {
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'userId': userId,
        'email': email,
        'roles': roles,
      };

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    final rolesJson = json['roles'];
    return AuthSession(
      accessToken: json['accessToken'] as String,
      refreshToken: json['refreshToken'] as String,
      userId: json['userId'] as String,
      email: json['email'] as String,
      roles: rolesJson is List
          ? rolesJson.map((value) => value.toString()).toList()
          : const [],
    );
  }
}

class WaselApiException implements Exception {
  const WaselApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

abstract class WaselSessionStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class _SecureWaselSessionStore implements WaselSessionStore {
  const _SecureWaselSessionStore();
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

String _stripTrailingSlashes(String value) {
  var result = value;
  while (result.endsWith('/')) {
    result = result.substring(0, result.length - 1);
  }
  return result;
}

class WaselApi {
  static const _sessionStorageKey = 'wasel.auth.session.v1';
  // The Android CI artifact explicitly enables Supabase with --dart-define;
  // keeping the default off lets isolated widget tests run without network config.
  static const bool _useSupabaseBackend =
      bool.fromEnvironment('WASEL_USE_SUPABASE', defaultValue: true);

  AuthSession _sessionFromSupabase(dynamic value) {
    final user = value.user;
    final metadata = user.appMetadata as Map<String, dynamic>? ?? const {};
    final rawRoles = metadata['roles'];
    final roles = rawRoles is List
        ? rawRoles.map((role) => role.toString()).toList(growable: false)
        : const <String>[];
    return AuthSession(
      accessToken: value.accessToken.toString(),
      refreshToken: value.refreshToken.toString(),
      userId: (metadata['app_user_id'] ?? user.id).toString(),
      email: (user.email ?? '').toString(),
      roles: roles,
    );
  }

  Future<dynamic> _supabaseRpc(String name, Map<String, dynamic> params) async {
    try {
      return await WaselSupabase.client.rpc(name, params: params);
    } catch (error) {
      throw WaselApiException(_supabaseErrorMessage(error));
    }
  }

  String _supabaseErrorMessage(Object error) {
    final raw = error.toString();
    if (raw.contains('DELIVERY_ADDRESS_OUTSIDE_SERVICE_ZONE')) {
      return 'عنوان التوصيل خارج نطاق الخدمة المعتمد حالياً.';
    }
    if (raw.contains('RESTAURANT_UNAVAILABLE')) return 'المطعم مغلق حالياً.';
    if (raw.contains('MINIMUM_ORDER_NOT_MET')) return 'قيمة الطلب أقل من الحد الأدنى للمطعم.';
    if (raw.contains('RESTAURANT_CLOSED_BY_HOURS')) return 'المطعم خارج ساعات العمل المحددة حالياً.';
    if (raw.contains('COMMISSION_RATE_NOT_CONFIGURED')) return 'لم تحدد الإدارة نسبة عمولة المنصة بعد؛ لا يمكن استقبال طلبات جديدة قبل ضبطها.';
    if (raw.contains('COMMISSION_RATE_CONFIGURATION_INVALID')) return 'إعداد نسبة العمولة غير صالح. راجع لوحة الإدارة.';
    if (raw.contains('CASH_AMOUNT_MISMATCH')) return 'المبلغ المحصّل لا يطابق إجمالي المبلغ المطلوب من الزبون.';
    if (raw.contains('CUSTOMER_AUTH_REQUIRED') || raw.contains('AUTH_REQUIRED')) {
      return 'سجّل الدخول بحساب زبون موثّق للمتابعة.';
    }
    if (raw.contains('VERIFIED_EMAIL_REQUIRED')) {
      return 'يجب تأكيد البريد الإلكتروني قبل استخدام الحساب.';
    }
    if (raw.toLowerCase().contains('invalid login credentials')) {
      return 'البريد الإلكتروني أو كلمة المرور غير صحيحة.';
    }
    if (raw.contains('INVALID_OR_EXPIRED_INVITE') || raw.contains('INVALID_INVITE')) {
      return 'رمز الدعوة غير صحيح أو انتهت صلاحيته. اطلب رمزاً جديداً من الإدارة.';
    }
    if (raw.contains('PROFILE_ALREADY_CLAIMED')) {
      return 'ملف واصل مربوط بحساب آخر بالفعل. تواصل مع الإدارة.';
    }
    if (raw.contains('AUTH_IDENTITY_ALREADY_LINKED')) {
      return 'حساب الدخول مربوط بملف واصل مختلف. تواصل مع الإدارة.';
    }
    if (raw.contains('PHONE_ALREADY_REGISTERED')) {
      return 'رقم الهاتف مسجّل مسبقاً في واصل.';
    }
    if (raw.contains('email_or_phone_already_registered') || raw.contains('EMAIL_PROFILE_EXISTS_USE_CLAIM')) {
      return 'البريد أو رقم الهاتف مستخدم مسبقاً. استخدم حسابك الحالي أو تواصل مع الإدارة لربط ملف قديم.';
    }
    if (raw.contains('invalid_password_length')) return 'كلمة المرور يجب ألا تقل عن 8 أحرف.';
    if (raw.contains('invalid_email')) return 'أدخل بريداً إلكترونياً صحيحاً.';
    if (raw.contains('signup_service_not_configured')) return 'خدمة إنشاء الحساب غير مهيأة على Supabase.';
    if (raw.contains('restaurant_details_required')) return 'اسم المطعم وعنوانه مطلوبان.';
    return 'تعذرت العملية على Supabase. تحقق من البيانات والصلاحيات ثم حاول مجدداً.';
  }

  WaselApi({
    String? baseUrl,
    this.onSessionExpired,
    http.Client? httpClient,
    WaselSessionStore? sessionStore,
  })  : _httpClient = httpClient ?? http.Client(),
        _sessionStore = sessionStore ?? const _SecureWaselSessionStore(),
        baseUrl = _stripTrailingSlashes(baseUrl ?? '');

  final String baseUrl;
  final void Function()? onSessionExpired;
  final http.Client _httpClient;
  final WaselSessionStore _sessionStore;
  AuthSession? session;
  Future<AuthSession?>? _refreshInFlight;

  Future<void> restoreSession() async {
    if (_useSupabaseBackend) {
      if (!WaselSupabase.isInitialized) {
        throw const WaselApiException('إعداد Supabase غير مكتمل في هذه النسخة.');
      }
      final current = WaselSupabase.session;
      if (current == null) { session = null; return; }
      try {
        final refreshed = await WaselSupabase.client.auth.refreshSession();
        session = _sessionFromSupabase(refreshed.session ?? current);
      } catch (_) {
        session = _sessionFromSupabase(current);
      }
      if (session?.roles.isEmpty ?? false) {
        await WaselSupabase.signOut();
        session = null;
      }
      return;
    }
    String? stored;
    try {
      stored = await _sessionStore.read(_sessionStorageKey);
    } catch (_) {
      // A transient secure-storage/platform-channel error must never erase the
      // user's persisted credentials. A later restore attempt can retry the read.
      return;
    }
    if (stored == null || stored.isEmpty) return;

    try {
      final decoded = jsonDecode(stored);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Stored session is invalid.');
      }
      session = AuthSession.fromJson(decoded);
    } catch (_) {
      // Clear only data that was successfully read but is structurally invalid.
      session = null;
      await _clearStoredSession();
      return;
    }

    try {
      await _request('/auth/me');
    } catch (_) {
      // A temporary network/server failure must not discard a valid local session.
    }
  }

  Future<void> _persistSession() async {
    final current = session;
    if (current == null) return;
    await _sessionStore.write(_sessionStorageKey, jsonEncode(current.toJson()));
  }

  Future<void> _clearStoredSession() async {
    try {
      await _sessionStore.delete(_sessionStorageKey);
    } catch (_) {
      // Keep session recovery resilient if device storage is unavailable.
    }
  }

  Future<AuthSession?> _refreshSession() async {
    final inFlight = _refreshInFlight;
    if (inFlight != null) return inFlight;

    final current = session;
    if (current == null) return null;

    final operation = _performRefresh(current);
    _refreshInFlight = operation;
    try {
      return await operation;
    } finally {
      if (identical(_refreshInFlight, operation)) {
        _refreshInFlight = null;
      }
    }
  }

  Future<AuthSession?> _performRefresh(AuthSession current) async {
    late http.Response refreshed;
    try {
      refreshed = await _httpClient
          .post(
            Uri.parse('$baseUrl/auth/refresh'),
            headers: const {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'refreshToken': current.refreshToken}),
          )
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      throw const WaselApiException(
          'تعذر الاتصال بالخادم لتجديد الجلسة. تحقق من الإنترنت وحاول مجدداً.',
          statusCode: 503);
    }

    if (refreshed.statusCode == 200) {
      try {
        session = AuthSession.fromJson(
          jsonDecode(refreshed.body) as Map<String, dynamic>,
        );
        await _persistSession();
        return session;
      } catch (_) {
        throw const WaselApiException(
            'استجابة تجديد الجلسة غير مكتملة. حاول مجدداً.',
            statusCode: 502);
      }
    }

    // Only an explicit 401 from the auth endpoint means the refresh token was rejected.
    // A 403 can be produced by an edge proxy or deployment policy and must not erase
    // a user's locally stored session.
    if (refreshed.statusCode == 401) {
      session = null;
      await _clearStoredSession();
      onSessionExpired?.call();
    }
    return null;
  }

  Future<dynamic> _request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
    bool retryWithRefresh = true,
    bool requiresAuth = true,
    Map<String, String>? extraHeaders,
  }) async {
    if (!_useSupabaseBackend) {
      throw const WaselApiException(
        'واصل يعمل عبر Supabase فقط. أعد بناء التطبيق بإعداد WASEL_USE_SUPABASE=true.',
      );
    }
    if (_useSupabaseBackend) {
      throw WaselApiException('هذه العملية لم تُنقل بعد إلى Supabase: $path');
    }
    final currentSession = session;
    if (requiresAuth &&
        (currentSession == null || currentSession.accessToken.trim().isEmpty)) {
      throw const WaselApiException(
        'انتهت جلسة الدخول. سجّل الدخول مجدداً قبل متابعة العملية.',
        statusCode: 401,
      );
    }
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      ...?extraHeaders,
    };
    if (requiresAuth &&
        currentSession != null &&
        currentSession.accessToken.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${currentSession.accessToken}';
    }

    final uri = Uri.parse('$baseUrl$path');
    late http.Response response;
    final encodedBody = body == null ? null : jsonEncode(body);
    switch (method) {
      case 'POST':
        response = await _httpClient
            .post(uri, headers: headers, body: encodedBody)
            .timeout(const Duration(seconds: 20));
        break;
      case 'PATCH':
        response = await _httpClient
            .patch(uri, headers: headers, body: encodedBody)
            .timeout(const Duration(seconds: 20));
        break;
      default:
        response = await _httpClient
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 20));
        break;
    }

    if (requiresAuth &&
        response.statusCode == 401 &&
        retryWithRefresh &&
        session != null) {
      final refreshed = await _refreshSession();
      if (refreshed != null) {
        return _request(
          path,
          method: method,
          body: body,
          retryWithRefresh: false,
          requiresAuth: requiresAuth,
          extraHeaders: extraHeaders,
        );
      }
    }

    dynamic decoded;
    if (response.body.isNotEmpty) {
      try {
        decoded = jsonDecode(response.body);
      } catch (_) {
        decoded = null;
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final rawMessage =
          decoded is Map<String, dynamic> ? decoded['message'] : null;
      final message =
          rawMessage is List ? rawMessage.join('، ') : rawMessage?.toString();
      final fallback =
          'تعذر الاتصال بالخادم (' + response.statusCode.toString() + ').';
      throw WaselApiException(
        message?.isNotEmpty == true ? message! : fallback,
        statusCode: response.statusCode,
      );
    }
    return decoded;
  }

  Future<AuthSession> login(
    String email,
    String password, {
    String? inviteToken,
  }) async {
    if (_useSupabaseBackend) {
      try {
        final response = await WaselSupabase.signIn(email: email, password: password);
        var current = response.session ?? WaselSupabase.session;
        if (current == null) throw const WaselApiException('لم يتم إنشاء جلسة دخول صالحة.');
        try {
          final refreshed = await WaselSupabase.client.auth.refreshSession();
          current = refreshed.session ?? current;
        } catch (_) {}
        var mapped = _sessionFromSupabase(current);
        if (inviteToken != null && inviteToken.trim().isNotEmpty) {
          return await claimProfileInvite(inviteToken.trim());
        }
        if (mapped.roles.isEmpty) {
          await WaselSupabase.signOut();
          throw const WaselApiException(
            'هذا الحساب غير مربوط بملف واصل. أدخل رمز دعوة الإدارة ثم سجّل الدخول.',
          );
        }
        session = mapped;
        return mapped;
      } catch (error) {
        if (error is WaselApiException) rethrow;
        throw WaselApiException(_supabaseErrorMessage(error));
      }
    }
    final data = await _request(
      '/auth/login',
      method: 'POST',
      body: {'email': email.trim(), 'password': password},
      retryWithRefresh: false,
      requiresAuth: false,
    );
    session = AuthSession.fromJson(data);
    await _persistSession();
    return session!;
  }

  Future<AuthSession> register({
    required String fullName,
    required String email,
    required String phone,
    required String password,
    required String role,
    String? restaurantName,
    String? restaurantAddress,
    String? inviteToken,
  }) async {
    if (_useSupabaseBackend) {
      const allowedRoles = {'CUSTOMER', 'DRIVER', 'RESTAURANT_OWNER'};
      if (!allowedRoles.contains(role)) {
        throw const WaselApiException('نوع الحساب غير مدعوم.');
      }
      try {
        final response = await WaselSupabase.signUpAccount(
          email: email,
          password: password,
          fullName: fullName,
          phone: phone,
          role: role,
          restaurantName: restaurantName,
          restaurantAddress: restaurantAddress,
        );
        var current = response.session;
        if (current == null) {
          throw const WaselApiException(
            'تم إنشاء الحساب لكن Supabase لم يُصدر جلسة دخول. إعداد تأكيد البريد ما زال مفعّلاً؛ عطّله لبيئة الاختبار فقط من إعدادات Auth.',
          );
        }
        try {
          final refreshed = await WaselSupabase.client.auth.refreshSession();
          current = refreshed.session ?? current;
        } catch (_) {}
        session = _sessionFromSupabase(current);
        if (session!.roles.isEmpty) {
          await WaselSupabase.signOut();
          session = null;
          throw const WaselApiException('تم إنشاء الحساب لكن لم يصل دور واصل من قاعدة البيانات. راجع إعداد التسجيل.');
        }
        return session!;
      } catch (error) {
        if (error is WaselApiException) rethrow;
        throw WaselApiException(_supabaseErrorMessage(error));
      }
    }
    final data = await _request(
      '/auth/register',
      method: 'POST',
      body: {
        'fullName': fullName.trim(),
        'email': email.trim(),
        'phone': phone.trim(),
        'password': password,
        'role': role,
      },
      retryWithRefresh: false,
      requiresAuth: false,
    );
    session = AuthSession.fromJson(data);
    await _persistSession();
    return session!;
  }

  Future<AuthSession> claimProfileInvite(String inviteToken) async {
    if (!_useSupabaseBackend) {
      throw const WaselApiException('ربط دعوات الحساب متاح عبر Supabase فقط.');
    }
    if (inviteToken.trim().length < 32 || inviteToken.trim().length > 512) {
      throw const WaselApiException('رمز دعوة ربط الحساب غير صالح.');
    }
    try {
      await WaselSupabase.claimPreprovisionedProfile(inviteToken.trim());
      final refreshed = await WaselSupabase.client.auth.refreshSession();
      final current = refreshed.session ?? WaselSupabase.session;
      if (current == null) {
        throw const WaselApiException('تم ربط الحساب. سجّل الدخول مجدداً لتحديث الجلسة.');
      }
      final mapped = _sessionFromSupabase(current);
      if (mapped.roles.isEmpty) {
        throw const WaselApiException('تمت محاولة ربط الحساب لكن لم يظهر الدور. سجّل الخروج ثم الدخول.');
      }
      session = mapped;
      return mapped;
    } catch (error) {
      if (error is WaselApiException) rethrow;
      throw WaselApiException(_supabaseErrorMessage(error));
    }
  }

  Future<void> requestPasswordReset(String email) async {
    if (!_useSupabaseBackend) {
      throw const WaselApiException('استعادة كلمة المرور غير متاحة في هذا الخادم.');
    }
    try {
      await WaselSupabase.client.auth.resetPasswordForEmail(
        email.trim().toLowerCase(),
      );
    } catch (error) {
      throw WaselApiException(_supabaseErrorMessage(error));
    }
  }

  Future<AuthSession> bootstrapSuperAdmin({
    required String email,
    required String password,
    required String bootstrapToken,
  }) async {
    if (!_useSupabaseBackend) {
      throw const WaselApiException(
        'تهيئة المدير الأول متاحة فقط عند استخدام Supabase.',
      );
    }
    if (bootstrapToken.trim().length != 64) {
      throw const WaselApiException('رمز تهيئة المدير غير صالح.');
    }
    try {
      await WaselSupabase.signIn(email: email, password: password);
      final result = await WaselSupabase.claimFirstSuperAdmin(
        bootstrapToken.trim(),
      );
      if (result['claimed'] != true) {
        throw const WaselApiException('لم يتم قبول تهيئة المدير الأول.');
      }
      final refreshed = await WaselSupabase.client.auth.refreshSession();
      final current = refreshed.session ?? WaselSupabase.session;
      if (current == null) {
        throw const WaselApiException(
          'تمت التهيئة، لكن تعذر تحديث جلسة الدخول. سجّل الدخول مجدداً.',
        );
      }
      final mapped = _sessionFromSupabase(current);
      if (!mapped.roles.contains('SUPER_ADMIN')) {
        throw const WaselApiException(
          'لم يظهر دور المدير الأعلى بعد التهيئة. سجّل الخروج ثم الدخول.',
        );
      }
      session = mapped;
      return mapped;
    } catch (error) {
      if (error is WaselApiException) rethrow;
      throw WaselApiException(_supabaseErrorMessage(error));
    }
  }

  Future<Set<String>> loadFavoriteRestaurantIds() async {
    if (_useSupabaseBackend && session != null) {
      try {
        final rows = await WaselSupabase.client.from('favorites')
            .select('restaurant_id').eq('user_id', session!.userId);
        return (rows as List)
            .map((row) => row['restaurant_id'].toString())
            .toSet();
      } catch (error) {
        throw WaselApiException(_supabaseErrorMessage(error));
      }
    }
    const key = 'wasel.favorite-restaurants';
    try {
      final stored = await _sessionStore.read(key);
      if (stored == null || stored.isEmpty) return <String>{};
      final decoded = jsonDecode(stored);
      if (decoded is! List) return <String>{};
      return decoded
          .whereType<String>()
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toSet();
    } catch (_) {
      return <String>{};
    }
  }

  Future<void> saveFavoriteRestaurantIds(Set<String> restaurantIds) async {
    final normalized = restaurantIds
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toSet();
    if (_useSupabaseBackend && session != null) {
      try {
        final client = WaselSupabase.client;
        final userId = session!.userId;
        final existingRows = await client.from('favorites')
            .select('restaurant_id').eq('user_id', userId);
        final existing = (existingRows as List)
            .map((row) => row['restaurant_id'].toString()).toSet();
        final additions = normalized.difference(existing);
        final removals = existing.difference(normalized);
        if (additions.isNotEmpty) {
          await client.from('favorites').insert(additions.map((id) => {
            'user_id': userId, 'restaurant_id': id,
          }).toList());
        }
        for (final id in removals) {
          await client.from('favorites').delete()
              .eq('user_id', userId).eq('restaurant_id', id);
        }
        return;
      } catch (error) {
        throw WaselApiException(_supabaseErrorMessage(error));
      }
    }
    const key = 'wasel.favorite-restaurants';
    final sorted = normalized.toList()..sort();
    await _sessionStore.write(key, jsonEncode(sorted));
  }

  bool _isRestaurantOpenNow(Map<String, dynamic> restaurant) {
    if (restaurant['status'] != 'ACTIVE' || restaurant['is_temporarily_closed'] == true) {
      return false;
    }
    final hours = restaurant['working_hours_json'];
    if (hours is! Map) return true;
    final daily = hours['daily'];
    if (daily is! Map) return true;
    final open = _clockMinutes(daily['open']?.toString());
    final close = _clockMinutes(daily['close']?.toString());
    if (open == null || close == null) return true;
    final damascusNow = DateTime.now().toUtc().add(const Duration(hours: 3));
    final now = damascusNow.hour * 60 + damascusNow.minute;
    return open <= close ? now >= open && now < close : now >= open || now < close;
  }

  int? _clockMinutes(String? value) {
    if (value == null) return null;
    final parts = value.split(':');
    if (parts.length != 2) return null;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null || hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      return null;
    }
    return hour * 60 + minute;
  }

  Future<List<Map<String, dynamic>>> listRestaurants() async {
    if (_useSupabaseBackend) {
      try {
        final data = await WaselSupabase.client.from('restaurants')
            .select('id,zone_id,name_ar,description_ar,address_text,logo_url,cover_image_url,status,is_temporarily_closed,working_hours_json,min_order_amount,delivery_fee,delivery_fee_paid_by,location,service_zones(city_name,name_ar)')
            .eq('status', 'ACTIVE').isFilter('deleted_at', null)
            .order('created_at', ascending: false);
        return (data as List).map((source) {
          final row = Map<String, dynamic>.from(source);
          final zone = row.remove('service_zones');
          if (zone is Map) {
            row['city_name'] = zone['city_name'];
            row['zone_name_ar'] = zone['name_ar'];
          }
          row['is_open_now'] = _isRestaurantOpenNow(row);
          return row;
        }).toList();
      } catch (error) {
        throw WaselApiException(_supabaseErrorMessage(error));
      }
    }
    final data = await _request('/restaurants', requiresAuth: false) as List<dynamic>;
    return data.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>?> getMyRestaurant() async {
    if (_useSupabaseBackend) {
      try {
        final data = await WaselSupabase.client.from('restaurants').select('*')
            .eq('owner_user_id', session?.userId ?? '').isFilter('deleted_at', null).maybeSingle();
        return data == null ? null : Map<String, dynamic>.from(data);
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    final data = await _request('/restaurants/mine');
    return data is Map<String, dynamic> ? data : null;
  }

  Future<List<Map<String, dynamic>>> listServiceZones() async {
    if (_useSupabaseBackend) {
      try {
        final data = await WaselSupabase.client.from('service_zones')
            .select('id,city_name,name_ar,base_delivery_fee,is_active,coverage_polygon')
            .eq('is_active', true).order('city_name');
        return (data).map((row) => Map<String, dynamic>.from(row)).toList();
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    final data =
        await _request('/restaurants/service-zones', requiresAuth: false)
            as List<dynamic>;
    return data.cast<Map<String, dynamic>>();
  }

  Future<String> getMyPhone() async {
    if (_useSupabaseBackend) {
      try {
        final userId = session?.userId ?? '';
        if (userId.isEmpty) return '';
        final row = await WaselSupabase.client.from('users')
            .select('phone').eq('id', userId).maybeSingle();
        return row?['phone']?.toString() ?? '';
      } catch (error) {
        throw WaselApiException(_supabaseErrorMessage(error));
      }
    }
    return '';
  }

  Future<void> updateMyPhone(String phone) async {
    if (_useSupabaseBackend) {
      await _supabaseRpc('wasel_update_my_phone', {'p_phone': phone.trim()});
      return;
    }
    throw const WaselApiException('تحديث رقم التواصل متاح عبر Supabase فقط.');
  }

  Future<Map<String, dynamic>> submitRestaurantApplication({
    required String zoneId,
    required String nameAr,
    required String descriptionAr,
    required String addressText,
    required double lat,
    required double lng,
    required String minOrderAmount,
    required String deliveryFee,
    required String deliveryFeePaidBy,
  }) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_submit_restaurant_application', {
        'p_zone_id': zoneId, 'p_name_ar': nameAr, 'p_description_ar': descriptionAr,
        'p_address_text': addressText, 'p_lat': lat, 'p_lng': lng,
        'p_min_order_amount': minOrderAmount, 'p_delivery_fee': deliveryFee,
        'p_delivery_fee_paid_by': deliveryFeePaidBy,
      });
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/restaurants/applications',
      method: 'POST',
      body: {
        'zoneId': zoneId,
        'nameAr': nameAr,
        'descriptionAr': descriptionAr,
        'addressText': addressText,
        'lat': lat,
        'lng': lng,
        'minOrderAmount': minOrderAmount,
        'deliveryFee': deliveryFee,
        'deliveryFeePaidBy': deliveryFeePaidBy,
      },
    );
  }

  Future<Map<String, dynamic>> updateRestaurantAvailability({
    required String restaurantId,
    required bool isTemporarilyClosed,
    required String opensAt,
    required String closesAt,
  }) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_set_restaurant_availability', {
        'p_restaurant_id': restaurantId,
        'p_is_temporarily_closed': isTemporarilyClosed,
      });
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/restaurants/$restaurantId/availability',
      method: 'PATCH',
      body: {
        'isTemporarilyClosed': isTemporarilyClosed,
        'workingHoursJson': {'open': opensAt, 'close': closesAt},
      },
    );
  }

  Future<Map<String, dynamic>> getRestaurantManageMenu(
      String restaurantId) async {
    if (_useSupabaseBackend) {
      try {
        final client = WaselSupabase.client;
        final categories = await client.from('categories').select('*').eq('restaurant_id', restaurantId).order('sort_order');
        final products = await client.from('products').select('*').eq('restaurant_id', restaurantId).order('name_ar');
        final ids = (products).map((p) => p['id'].toString()).toList();
        final options = ids.isEmpty ? <dynamic>[] : await client.from('product_options').select('*').inFilter('product_id', ids);
        final images = ids.isEmpty ? <dynamic>[] : await client.from('product_images').select('*').inFilter('product_id', ids).order('sort_order');
        final optionsByProduct = <String, List<Map<String, dynamic>>>{};
        final imagesByProduct = <String, List<Map<String, dynamic>>>{};
        for (final item in options) {
          final row = Map<String, dynamic>.from(item);
          (optionsByProduct[row['product_id'].toString()] ??= []).add(row);
        }
        for (final item in images) {
          final row = Map<String, dynamic>.from(item);
          final storedPath = row['image_url']?.toString() ?? '';
          if (storedPath.startsWith('http')) {
            (imagesByProduct[row['product_id'].toString()] ??= []).add(row);
          } else if (storedPath.isNotEmpty) {
            try {
              row['image_url'] = await WaselSupabase.createMenuImageSignedUrl(storedPath);
              (imagesByProduct[row['product_id'].toString()] ??= []).add(row);
            } catch (_) {}
          }
        }
        return {
          'categories': (categories as List).map((row) => Map<String, dynamic>.from(row)).toList(),
          'products': (products).map((item) {
            final row = Map<String, dynamic>.from(item);
            row['options'] = optionsByProduct[row['id'].toString()] ?? <Map<String, dynamic>>[];
            row['images'] = imagesByProduct[row['id'].toString()] ?? <Map<String, dynamic>>[];
            return row;
          }).toList(),
        };
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    return await _request('/restaurants/$restaurantId/manage-menu');
  }

  Future<Map<String, dynamic>> createRestaurantCategory({
    required String restaurantId,
    required String nameAr,
    int sortOrder = 0,
  }) async {
    if (_useSupabaseBackend) {
      try {
        final row = await WaselSupabase.client.from('categories').insert({
          'restaurant_id': restaurantId, 'name_ar': nameAr, 'sort_order': sortOrder,
        }).select().single();
        return Map<String, dynamic>.from(row);
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    return await _request(
      '/restaurants/$restaurantId/categories',
      method: 'POST',
      body: {'nameAr': nameAr, 'sortOrder': sortOrder},
    );
  }

  Future<Map<String, dynamic>> createRestaurantProduct({
    required String restaurantId,
    required String categoryId,
    required String nameAr,
    required String descriptionAr,
    required double price,
  }) async {
    if (_useSupabaseBackend) {
      try {
        final row = await WaselSupabase.client.from('products').insert({
          'restaurant_id': restaurantId, 'category_id': categoryId,
          'name_ar': nameAr, 'description_ar': descriptionAr, 'price': price,
        }).select().single();
        return Map<String, dynamic>.from(row);
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    return await _request(
      '/restaurants/$restaurantId/products',
      method: 'POST',
      body: {
        'categoryId': categoryId,
        'nameAr': nameAr,
        'descriptionAr': descriptionAr,
        'price': price,
      },
    );
  }

  Future<Map<String, dynamic>> createRestaurantProductOption({
    required String restaurantId,
    required String productId,
    required String optionNameAr,
    required String extraPrice,
  }) async {
    if (_useSupabaseBackend) {
      try {
        final row = await WaselSupabase.client.from('product_options').insert({
          'product_id': productId, 'option_name_ar': optionNameAr,
          'extra_price': double.parse(extraPrice),
        }).select().single();
        return Map<String, dynamic>.from(row);
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    return await _request(
      '/restaurants/$restaurantId/products/$productId/options',
      method: 'POST',
      body: {
        'optionNameAr': optionNameAr,
        'extraPrice': extraPrice,
      },
    );
  }

  Future<Map<String, dynamic>> setRestaurantProductAvailability({
    required String restaurantId,
    required String productId,
    required bool isAvailable,
  }) async {
    if (_useSupabaseBackend) {
      try {
        final row = await WaselSupabase.client.from('products').update({
          'is_available': isAvailable,
        }).eq('id', productId).eq('restaurant_id', restaurantId).select().single();
        return Map<String, dynamic>.from(row);
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    return await _request(
      '/restaurants/$restaurantId/products/$productId/availability',
      method: 'PATCH',
      body: {'isAvailable': isAvailable},
    );
  }

  Future<Map<String, dynamic>> getRestaurantMenu(String restaurantId) async {
    if (_useSupabaseBackend) {
      try {
        final client = WaselSupabase.client;
        final categories = await client.from('categories').select('id,restaurant_id,name_ar,sort_order')
            .eq('restaurant_id', restaurantId).order('sort_order');
        final products = await client.from('products').select('id,restaurant_id,category_id,name_ar,description_ar,price,is_available,is_deleted')
            .eq('restaurant_id', restaurantId).eq('is_available', true).eq('is_deleted', false).order('name_ar');
        final ids = (products).map((p) => p['id'].toString()).toList();
        final options = ids.isEmpty ? <dynamic>[] : await client.from('product_options')
            .select('id,product_id,option_name_ar,extra_price').inFilter('product_id', ids);
        final images = ids.isEmpty ? <dynamic>[] : await client.from('product_images').select('*').inFilter('product_id', ids).order('sort_order');
        final imagesByProduct = <String, List<Map<String, dynamic>>>{};
        for (final item in images) {
          final row = Map<String, dynamic>.from(item);
          final storedPath = row['image_url']?.toString() ?? '';
          if (storedPath.startsWith('http')) {
            (imagesByProduct[row['product_id'].toString()] ??= []).add(row);
          } else if (storedPath.isNotEmpty) {
            try {
              row['image_url'] = await WaselSupabase.createMenuImageSignedUrl(storedPath);
              (imagesByProduct[row['product_id'].toString()] ??= []).add(row);
            } catch (_) {}
          }
        }
        final grouped = <String, List<Map<String, dynamic>>>{};
        for (final option in options) {
          final row = Map<String, dynamic>.from(option);
          (grouped[row['product_id'].toString()] ??= []).add({
            'id': row['id'], 'option_name_ar': row['option_name_ar'], 'extra_price': row['extra_price']});
        }
        return {
          'categories': (categories as List).map((row) => Map<String, dynamic>.from(row)).toList(),
          'products': (products).map((row) {
            final product = Map<String, dynamic>.from(row);
            product['options'] = grouped[product['id'].toString()] ?? <Map<String, dynamic>>[];
            product['images'] = imagesByProduct[product['id'].toString()] ?? <Map<String, dynamic>>[];
            return product;
          }).toList(),
        };
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    return await _request('/restaurants/$restaurantId/menu', requiresAuth: false);
  }

  Future<Map<String, dynamic>> uploadRestaurantProductImage({
    required String restaurantId,
    required String productId,
    required String fileName,
    required List<int> bytes,
  }) async {
    if (_useSupabaseBackend) {
      try {
        final extension = fileName.toLowerCase().split('.').last;
        final contentType = switch (extension) {
          'jpg' || 'jpeg' => 'image/jpeg', 'png' => 'image/png', 'webp' => 'image/webp', _ => null,
        };
        if (contentType == null) throw const WaselApiException('صيغة الصورة غير مدعومة.');
        final path = await WaselSupabase.uploadMenuImage(
          restaurantId: restaurantId, productId: productId,
          bytes: Uint8List.fromList(bytes), fileExtension: extension, contentType: contentType,
        );
        final existing = await WaselSupabase.client.from('product_images').select('id').eq('product_id', productId);
        await WaselSupabase.client.from('product_images').insert({
          'product_id': productId, 'image_url': path, 'sort_order': (existing).length,
        });
        final signedUrl = await WaselSupabase.createMenuImageSignedUrl(path);
        return {'storagePath': path, 'imageUrl': signedUrl};
      } catch (error) {
        if (error is WaselApiException) rethrow;
        throw WaselApiException(_supabaseErrorMessage(error));
      }
    }
    if (bytes.isEmpty || bytes.length > 8 * 1024 * 1024) {
      throw const WaselApiException('حجم الصورة يجب ألا يتجاوز 8 ميغابايت.');
    }
    final extension = fileName.toLowerCase().split('.').last;
    final contentType = switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => null,
    };
    if (contentType == null) {
      throw const WaselApiException(
          'صيغة الصورة غير مدعومة. استخدم JPG أو PNG أو WebP.');
    }

    final signed = await _request(
      '/restaurants/$restaurantId/products/$productId/image-upload',
      method: 'POST',
      body: {'contentType': contentType, 'size': bytes.length},
    );

    final uploadUrl = signed['signedUploadUrl']?.toString();
    final storagePath = signed['storagePath']?.toString();
    final bucket = signed['bucket']?.toString();
    if (uploadUrl == null ||
        storagePath == null ||
        bucket != 'wasel-menu-images') {
      throw const WaselApiException(
          'لم يتمكن الخادم من تجهيز رابط رفع آمن للصورة.');
    }

    late http.Response uploaded;
    try {
      uploaded = await _httpClient
          .put(
            Uri.parse(uploadUrl),
            headers: {
              'Content-Type': contentType,
              'x-upsert': 'false',
            },
            body: bytes,
          )
          .timeout(const Duration(seconds: 60));
    } catch (_) {
      throw const WaselApiException(
          'تعذر رفع الصورة إلى التخزين. تحقق من الإنترنت وحاول مجدداً.');
    }
    if (uploaded.statusCode < 200 || uploaded.statusCode >= 300) {
      throw WaselApiException(
        'فشل رفع الصورة إلى التخزين (${uploaded.statusCode}).',
        statusCode: uploaded.statusCode,
      );
    }

    return await _request(
      '/restaurants/$restaurantId/products/$productId/image-complete',
      method: 'POST',
      body: {
        'storagePath': storagePath,
        'contentType': contentType,
        'size': bytes.length,
      },
    );
  }

  String _newIdempotencyUuidV4() {
    final random = math.Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex =
        bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<Map<String, dynamic>> updateDriverLocation({
    required double lat,
    required double lng,
    required double accuracyMeters,
  }) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_record_driver_location', {
        'p_lat': lat, 'p_lng': lng,
      });
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/driver/location',
      method: 'POST',
      body: {
        'lat': lat,
        'lng': lng,
        'accuracyMeters': accuracyMeters,
      },
    );
  }

  Future<Map<String, dynamic>> getOrderDriverLocation(String orderId) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_order_tracking_snapshot', {'p_order_id': orderId});
      return Map<String, dynamic>.from(result);
    }
    return await _request('/orders/$orderId/driver-location');
  }

  Future<Map<String, dynamic>> getDrivingRoute({
    required double fromLat,
    required double fromLng,
    required double toLat,
    required double toLng,
  }) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_client_map_route', {
        'p_from_lat': fromLat, 'p_from_lng': fromLng,
        'p_to_lat': toLat, 'p_to_lng': toLng,
      });
      final rows = result is List ? result : const [];
      if (rows.isEmpty) throw const WaselApiException('لا يوجد مسار طرق صالح بين الموقعين.');
      return Map<String, dynamic>.from(rows.first);
    }
    final query = Uri(queryParameters: {
      'fromLat': fromLat.toString(),
      'fromLng': fromLng.toString(),
      'toLat': toLat.toString(),
      'toLng': toLng.toString(),
    }).query;
    return await _request('/maps/route?$query');
  }

  Future<Map<String, dynamic>> createOrder({
    required String restaurantId,
    required String zoneId,
    required String addressText,
    required double lat,
    required double lng,
    required String phone,
    String? deliveryNotes,
    required List<Map<String, dynamic>> items,
  }) async {
    final currentSession = session;
    if (currentSession == null) {
      throw const WaselApiException(
          'انتهت جلسة الدخول. سجّل الدخول مجدداً قبل متابعة العملية.',
          statusCode: 401);
    }

    final body = {
      'restaurantId': restaurantId,
      'zoneId': zoneId,
      'addressText': addressText,
      'lat': lat,
      'lng': lng,
      'phone': phone,
      'deliveryNotes': deliveryNotes,
      'items': items,
    };
    final storageKey = 'wasel.pending-order.${currentSession.userId}';
    final payloadFingerprint =
        sha256.convert(utf8.encode(jsonEncode(body))).toString();
    String? idempotencyKey;
    final pendingRaw = await _sessionStore.read(storageKey);
    if (pendingRaw != null) {
      try {
        final pending = jsonDecode(pendingRaw);
        if (pending is Map<String, dynamic> &&
            pending['payload'] == payloadFingerprint &&
            pending['key'] is String) {
          idempotencyKey = pending['key'] as String;
        }
      } catch (_) {
        // Replace malformed local state with a fresh request key below.
      }
    }
    idempotencyKey ??= _newIdempotencyUuidV4();
    await _sessionStore.write(
        storageKey,
        jsonEncode({
          'key': idempotencyKey,
          'payload': payloadFingerprint,
        }));

    if (_useSupabaseBackend) {
      try {
        final response = await _supabaseRpc('wasel_create_order', {
          'p_restaurant_id': restaurantId,
          'p_zone_id': zoneId,
          'p_address_text': addressText,
          'p_lat': lat,
          'p_lng': lng,
          'p_phone': phone,
          'p_delivery_notes': deliveryNotes,
          'p_items': items,
          'p_idempotency_key': idempotencyKey,
        });
        final latestPendingRaw = await _sessionStore.read(storageKey);
        if (latestPendingRaw != null) {
          try {
            final latestPending = jsonDecode(latestPendingRaw);
            if (latestPending is Map<String, dynamic> && latestPending['key'] == idempotencyKey) {
              await _sessionStore.delete(storageKey);
            }
          } catch (_) { await _sessionStore.delete(storageKey); }
        }
        return Map<String, dynamic>.from(response);
      } catch (error) {
        if (error is WaselApiException) rethrow;
        throw WaselApiException(_supabaseErrorMessage(error));
      }
    }
    final response = await _request(
      '/orders',
      method: 'POST',
      body: body,
      extraHeaders: {'Idempotency-Key': idempotencyKey},
    );

    final latestPendingRaw = await _sessionStore.read(storageKey);
    if (latestPendingRaw != null) {
      try {
        final latestPending = jsonDecode(latestPendingRaw);
        if (latestPending is Map<String, dynamic> &&
            latestPending['key'] == idempotencyKey) {
          await _sessionStore.delete(storageKey);
        }
      } catch (_) {
        await _sessionStore.delete(storageKey);
      }
    }
    return response;
  }

  Future<Map<String, dynamic>> transitionOrder(
    String orderId,
    String targetStatus, {
    String? reason,
    int? prepMinutes,
  }) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_transition_order_status', {
        'p_order_id': orderId, 'p_target_status': targetStatus,
        'p_reason': reason, 'p_prep_minutes': prepMinutes,
      });
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/orders/$orderId/status',
      method: 'PATCH',
      body: {
        'targetStatus': targetStatus,
        if (reason != null) 'reason': reason,
        if (prepMinutes != null) 'prepMinutes': prepMinutes,
      },
    );
  }

  Future<Map<String, dynamic>> completeDelivery(
      String orderId, String cashCollected) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_complete_delivery', {
        'p_order_id': orderId, 'p_cash_collected': cashCollected,
      });
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/orders/$orderId/complete-delivery',
      method: 'POST',
      body: {'cashCollected': cashCollected},
    );
  }

  Future<Map<String, dynamic>> declineDriverOffer(
      String orderId, String reason) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_decline_driver_offer', {
        'p_order_id': orderId, 'p_reason': reason,
      });
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/orders/$orderId/decline-driver-offer',
      method: 'POST',
      body: {'reason': reason},
    );
  }

  Future<Map<String, dynamic>> submitTopup({
    required String amount,
    required String method,
    required String proofReference,
  }) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_request_driver_topup', {
        'p_amount': amount, 'p_method': method,
        'p_proof_reference': proofReference, 'p_proof_file_url': null,
      });
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/driver/topup-requests',
      method: 'POST',
      body: {
        'amount': double.parse(amount),
        'method': method,
        'proofReference': proofReference,
      },
    );
  }

  Future<List<Map<String, dynamic>>> listAdminDrivers() async {
    if (_useSupabaseBackend) {
      try {
        final profiles = await WaselSupabase.client.from('driver_profiles').select('*').order('user_id');
        final ids = (profiles).map((row) => row['user_id'].toString()).toList();
        if (ids.isEmpty) return [];
        final users = await WaselSupabase.client.from('users').select('id,full_name,email,phone,is_active,is_verified').inFilter('id', ids);
        final zoneIds = (profiles).map((row) => row['zone_id']).whereType<String>().toList();
        final zones = zoneIds.isEmpty
            ? <dynamic>[]
            : await WaselSupabase.client.from('service_zones').select('id,name_ar').inFilter('id', zoneIds);
        final byId = {for (final row in users) row['id'].toString(): Map<String, dynamic>.from(row)};
        final zoneById = {for (final row in zones) row['id'].toString(): row['name_ar']};
        return profiles.map((row) {
          final profile = Map<String, dynamic>.from(row);
          final user = byId[profile['user_id'].toString()] ?? <String, dynamic>{};
          return {
            ...profile, ...user,
            'id': profile['user_id'],
            'zone_name_ar': zoneById[profile['zone_id']?.toString()],
          };
        }).toList();
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    final data = await _request('/admin/drivers') as List<dynamic>;
    return data.cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> listAdminRestaurants() async {
    if (_useSupabaseBackend) {
      try {
        final data = await WaselSupabase.client.from('restaurants').select('*').isFilter('deleted_at', null).order('created_at', ascending: false);
        return (data).map((row) => Map<String, dynamic>.from(row)).toList();
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    final data = await _request('/admin/restaurants') as List<dynamic>;
    return data.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> reviewRestaurantApplication(
    String restaurantId,
    String status,
    String reason,
  ) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_admin_review_restaurant', {
        'p_restaurant_id': restaurantId, 'p_decision': status, 'p_reason': reason,
      });
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/admin/restaurants/$restaurantId/review',
      method: 'PATCH',
      body: {'status': status, 'reason': reason},
    );
  }

  Future<Map<String, dynamic>> assignDriver(
      String orderId, String driverId) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_assign_driver', {
        'p_order_id': orderId, 'p_driver_id': driverId,
      });
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/orders/$orderId/assign-driver',
      method: 'POST',
      body: {'driverId': driverId},
    );
  }

  Future<List<Map<String, dynamic>>> listOrders() async {
    if (_useSupabaseBackend) {
      try {
        final data = await WaselSupabase.client.from('orders')
            .select('*,order_items(*),order_status_history(*)')
            .order('created_at', ascending: false);
        return (data).map((row) {
          final order = Map<String, dynamic>.from(row);
          order['status_history'] = order.remove('order_status_history') ?? [];
          return order;
        }).toList();
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    final data = await _request('/orders') as List<dynamic>;
    return data.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> getDriverWallet() async {
    if (_useSupabaseBackend) {
      try {
        final driverId = session?.userId ?? '';
        final client = WaselSupabase.client;
        final wallet = await client.from('driver_wallets').select('*').eq('driver_id', driverId).maybeSingle();
        final profile = await client.from('driver_profiles').select('*,users!inner(full_name,is_verified,is_active),service_zones(name_ar)').eq('user_id', driverId).maybeSingle();
        final transactions = await client.from('wallet_transactions').select('*').eq('driver_id', driverId).order('created_at', ascending: false).limit(100);
        final receivables = await client.from('driver_receivables').select('*').eq('driver_id', driverId).order('created_at', ascending: false).limit(100);
        final topups = await client.from('topup_requests').select('*').eq('driver_id', driverId).order('created_at', ascending: false).limit(100);
        final profileData = profile == null ? <String, dynamic>{} : Map<String, dynamic>.from(profile);
        final userData = profileData.remove('users');
        final zoneData = profileData.remove('service_zones');
        profileData['is_verified'] = userData is Map ? userData['is_verified'] == true : false;
        profileData['is_active'] = userData is Map ? userData['is_active'] == true : false;
        profileData['full_name'] = userData is Map ? userData['full_name'] : null;
        profileData['zone_name_ar'] = zoneData is Map ? zoneData['name_ar'] : null;
        return {'profile': profileData, 'wallet': wallet ?? {}, 'transactions': transactions, 'receivables': receivables, 'topupRequests': topups};
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    return await _request('/driver/wallet');
  }

  Future<Map<String, dynamic>> setDriverOnline(bool online) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_set_driver_online', {'p_is_online': online});
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/driver/online-status',
      method: 'PATCH',
      body: {'isOnline': online},
    );
  }

  void signOut() {
    if (_useSupabaseBackend && WaselSupabase.isInitialized) {
      unawaited(WaselSupabase.signOut());
    }
    session = null;
    unawaited(_clearStoredSession());
  }
}
), '');

  final String baseUrl;
  final void Function()? onSessionExpired;
  final http.Client _httpClient;
  final WaselSessionStore _sessionStore;
  AuthSession? session;
  Future<AuthSession?>? _refreshInFlight;

  Future<void> restoreSession() async {
    if (_useSupabaseBackend) {
      if (!WaselSupabase.isInitialized) {
        throw const WaselApiException('إعداد Supabase غير مكتمل في هذه النسخة.');
      }
      final current = WaselSupabase.session;
      if (current == null) { session = null; return; }
      try {
        final refreshed = await WaselSupabase.client.auth.refreshSession();
        session = _sessionFromSupabase(refreshed.session ?? current);
      } catch (_) {
        session = _sessionFromSupabase(current);
      }
      if (session?.roles.isEmpty ?? false) {
        await WaselSupabase.signOut();
        session = null;
      }
      return;
    }
    String? stored;
    try {
      stored = await _sessionStore.read(_sessionStorageKey);
    } catch (_) {
      // A transient secure-storage/platform-channel error must never erase the
      // user's persisted credentials. A later restore attempt can retry the read.
      return;
    }
    if (stored == null || stored.isEmpty) return;

    try {
      final decoded = jsonDecode(stored);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Stored session is invalid.');
      }
      session = AuthSession.fromJson(decoded);
    } catch (_) {
      // Clear only data that was successfully read but is structurally invalid.
      session = null;
      await _clearStoredSession();
      return;
    }

    try {
      await _request('/auth/me');
    } catch (_) {
      // A temporary network/server failure must not discard a valid local session.
    }
  }

  Future<void> _persistSession() async {
    final current = session;
    if (current == null) return;
    await _sessionStore.write(_sessionStorageKey, jsonEncode(current.toJson()));
  }

  Future<void> _clearStoredSession() async {
    try {
      await _sessionStore.delete(_sessionStorageKey);
    } catch (_) {
      // Keep session recovery resilient if device storage is unavailable.
    }
  }

  Future<AuthSession?> _refreshSession() async {
    final inFlight = _refreshInFlight;
    if (inFlight != null) return inFlight;

    final current = session;
    if (current == null) return null;

    final operation = _performRefresh(current);
    _refreshInFlight = operation;
    try {
      return await operation;
    } finally {
      if (identical(_refreshInFlight, operation)) {
        _refreshInFlight = null;
      }
    }
  }

  Future<AuthSession?> _performRefresh(AuthSession current) async {
    late http.Response refreshed;
    try {
      refreshed = await _httpClient
          .post(
            Uri.parse('$baseUrl/auth/refresh'),
            headers: const {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'refreshToken': current.refreshToken}),
          )
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      throw const WaselApiException(
          'تعذر الاتصال بالخادم لتجديد الجلسة. تحقق من الإنترنت وحاول مجدداً.',
          statusCode: 503);
    }

    if (refreshed.statusCode == 200) {
      try {
        session = AuthSession.fromJson(
          jsonDecode(refreshed.body) as Map<String, dynamic>,
        );
        await _persistSession();
        return session;
      } catch (_) {
        throw const WaselApiException(
            'استجابة تجديد الجلسة غير مكتملة. حاول مجدداً.',
            statusCode: 502);
      }
    }

    // Only an explicit 401 from the auth endpoint means the refresh token was rejected.
    // A 403 can be produced by an edge proxy or deployment policy and must not erase
    // a user's locally stored session.
    if (refreshed.statusCode == 401) {
      session = null;
      await _clearStoredSession();
      onSessionExpired?.call();
    }
    return null;
  }

  Future<dynamic> _request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
    bool retryWithRefresh = true,
    bool requiresAuth = true,
    Map<String, String>? extraHeaders,
  }) async {
    if (_useSupabaseBackend) {
      throw WaselApiException('هذه العملية لم تُنقل بعد إلى Supabase: $path');
    }
    final currentSession = session;
    if (requiresAuth &&
        (currentSession == null || currentSession.accessToken.trim().isEmpty)) {
      throw const WaselApiException(
        'انتهت جلسة الدخول. سجّل الدخول مجدداً قبل متابعة العملية.',
        statusCode: 401,
      );
    }
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      ...?extraHeaders,
    };
    if (requiresAuth &&
        currentSession != null &&
        currentSession.accessToken.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${currentSession.accessToken}';
    }

    final uri = Uri.parse('$baseUrl$path');
    late http.Response response;
    final encodedBody = body == null ? null : jsonEncode(body);
    switch (method) {
      case 'POST':
        response = await _httpClient
            .post(uri, headers: headers, body: encodedBody)
            .timeout(const Duration(seconds: 20));
        break;
      case 'PATCH':
        response = await _httpClient
            .patch(uri, headers: headers, body: encodedBody)
            .timeout(const Duration(seconds: 20));
        break;
      default:
        response = await _httpClient
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 20));
        break;
    }

    if (requiresAuth &&
        response.statusCode == 401 &&
        retryWithRefresh &&
        session != null) {
      final refreshed = await _refreshSession();
      if (refreshed != null) {
        return _request(
          path,
          method: method,
          body: body,
          retryWithRefresh: false,
          requiresAuth: requiresAuth,
          extraHeaders: extraHeaders,
        );
      }
    }

    dynamic decoded;
    if (response.body.isNotEmpty) {
      try {
        decoded = jsonDecode(response.body);
      } catch (_) {
        decoded = null;
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final rawMessage =
          decoded is Map<String, dynamic> ? decoded['message'] : null;
      final message =
          rawMessage is List ? rawMessage.join('، ') : rawMessage?.toString();
      final fallback =
          'تعذر الاتصال بالخادم (' + response.statusCode.toString() + ').';
      throw WaselApiException(
        message?.isNotEmpty == true ? message! : fallback,
        statusCode: response.statusCode,
      );
    }
    return decoded;
  }

  Future<AuthSession> login(
    String email,
    String password, {
    String? inviteToken,
  }) async {
    if (_useSupabaseBackend) {
      try {
        final response = await WaselSupabase.signIn(email: email, password: password);
        var current = response.session ?? WaselSupabase.session;
        if (current == null) throw const WaselApiException('لم يتم إنشاء جلسة دخول صالحة.');
        try {
          final refreshed = await WaselSupabase.client.auth.refreshSession();
          current = refreshed.session ?? current;
        } catch (_) {}
        var mapped = _sessionFromSupabase(current);
        if (inviteToken != null && inviteToken.trim().isNotEmpty) {
          return await claimProfileInvite(inviteToken.trim());
        }
        if (mapped.roles.isEmpty) {
          await WaselSupabase.signOut();
          throw const WaselApiException(
            'هذا الحساب غير مربوط بملف واصل. أدخل رمز دعوة الإدارة ثم سجّل الدخول.',
          );
        }
        session = mapped;
        return mapped;
      } catch (error) {
        if (error is WaselApiException) rethrow;
        throw WaselApiException(_supabaseErrorMessage(error));
      }
    }
    final data = await _request(
      '/auth/login',
      method: 'POST',
      body: {'email': email.trim(), 'password': password},
      retryWithRefresh: false,
      requiresAuth: false,
    );
    session = AuthSession.fromJson(data);
    await _persistSession();
    return session!;
  }

  Future<AuthSession> register({
    required String fullName,
    required String email,
    required String phone,
    required String password,
    required String role,
    String? restaurantName,
    String? restaurantAddress,
    String? inviteToken,
  }) async {
    if (_useSupabaseBackend) {
      const allowedRoles = {'CUSTOMER', 'DRIVER', 'RESTAURANT_OWNER'};
      if (!allowedRoles.contains(role)) {
        throw const WaselApiException('نوع الحساب غير مدعوم.');
      }
      try {
        final response = await WaselSupabase.signUpAccount(
          email: email,
          password: password,
          fullName: fullName,
          phone: phone,
          role: role,
          restaurantName: restaurantName,
          restaurantAddress: restaurantAddress,
        );
        var current = response.session;
        if (current == null) {
          throw const WaselApiException(
            'تم إنشاء الحساب لكن Supabase لم يُصدر جلسة دخول. إعداد تأكيد البريد ما زال مفعّلاً؛ عطّله لبيئة الاختبار فقط من إعدادات Auth.',
          );
        }
        try {
          final refreshed = await WaselSupabase.client.auth.refreshSession();
          current = refreshed.session ?? current;
        } catch (_) {}
        session = _sessionFromSupabase(current);
        if (session!.roles.isEmpty) {
          await WaselSupabase.signOut();
          session = null;
          throw const WaselApiException('تم إنشاء الحساب لكن لم يصل دور واصل من قاعدة البيانات. راجع إعداد التسجيل.');
        }
        return session!;
      } catch (error) {
        if (error is WaselApiException) rethrow;
        throw WaselApiException(_supabaseErrorMessage(error));
      }
    }
    final data = await _request(
      '/auth/register',
      method: 'POST',
      body: {
        'fullName': fullName.trim(),
        'email': email.trim(),
        'phone': phone.trim(),
        'password': password,
        'role': role,
      },
      retryWithRefresh: false,
      requiresAuth: false,
    );
    session = AuthSession.fromJson(data);
    await _persistSession();
    return session!;
  }

  Future<AuthSession> claimProfileInvite(String inviteToken) async {
    if (!_useSupabaseBackend) {
      throw const WaselApiException('ربط دعوات الحساب متاح عبر Supabase فقط.');
    }
    if (inviteToken.trim().length < 32 || inviteToken.trim().length > 512) {
      throw const WaselApiException('رمز دعوة ربط الحساب غير صالح.');
    }
    try {
      await WaselSupabase.claimPreprovisionedProfile(inviteToken.trim());
      final refreshed = await WaselSupabase.client.auth.refreshSession();
      final current = refreshed.session ?? WaselSupabase.session;
      if (current == null) {
        throw const WaselApiException('تم ربط الحساب. سجّل الدخول مجدداً لتحديث الجلسة.');
      }
      final mapped = _sessionFromSupabase(current);
      if (mapped.roles.isEmpty) {
        throw const WaselApiException('تمت محاولة ربط الحساب لكن لم يظهر الدور. سجّل الخروج ثم الدخول.');
      }
      session = mapped;
      return mapped;
    } catch (error) {
      if (error is WaselApiException) rethrow;
      throw WaselApiException(_supabaseErrorMessage(error));
    }
  }

  Future<void> requestPasswordReset(String email) async {
    if (!_useSupabaseBackend) {
      throw const WaselApiException('استعادة كلمة المرور غير متاحة في هذا الخادم.');
    }
    try {
      await WaselSupabase.client.auth.resetPasswordForEmail(
        email.trim().toLowerCase(),
      );
    } catch (error) {
      throw WaselApiException(_supabaseErrorMessage(error));
    }
  }

  Future<AuthSession> bootstrapSuperAdmin({
    required String email,
    required String password,
    required String bootstrapToken,
  }) async {
    if (!_useSupabaseBackend) {
      throw const WaselApiException(
        'تهيئة المدير الأول متاحة فقط عند استخدام Supabase.',
      );
    }
    if (bootstrapToken.trim().length != 64) {
      throw const WaselApiException('رمز تهيئة المدير غير صالح.');
    }
    try {
      await WaselSupabase.signIn(email: email, password: password);
      final result = await WaselSupabase.claimFirstSuperAdmin(
        bootstrapToken.trim(),
      );
      if (result['claimed'] != true) {
        throw const WaselApiException('لم يتم قبول تهيئة المدير الأول.');
      }
      final refreshed = await WaselSupabase.client.auth.refreshSession();
      final current = refreshed.session ?? WaselSupabase.session;
      if (current == null) {
        throw const WaselApiException(
          'تمت التهيئة، لكن تعذر تحديث جلسة الدخول. سجّل الدخول مجدداً.',
        );
      }
      final mapped = _sessionFromSupabase(current);
      if (!mapped.roles.contains('SUPER_ADMIN')) {
        throw const WaselApiException(
          'لم يظهر دور المدير الأعلى بعد التهيئة. سجّل الخروج ثم الدخول.',
        );
      }
      session = mapped;
      return mapped;
    } catch (error) {
      if (error is WaselApiException) rethrow;
      throw WaselApiException(_supabaseErrorMessage(error));
    }
  }

  Future<Set<String>> loadFavoriteRestaurantIds() async {
    if (_useSupabaseBackend && session != null) {
      try {
        final rows = await WaselSupabase.client.from('favorites')
            .select('restaurant_id').eq('user_id', session!.userId);
        return (rows as List)
            .map((row) => row['restaurant_id'].toString())
            .toSet();
      } catch (error) {
        throw WaselApiException(_supabaseErrorMessage(error));
      }
    }
    const key = 'wasel.favorite-restaurants';
    try {
      final stored = await _sessionStore.read(key);
      if (stored == null || stored.isEmpty) return <String>{};
      final decoded = jsonDecode(stored);
      if (decoded is! List) return <String>{};
      return decoded
          .whereType<String>()
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toSet();
    } catch (_) {
      return <String>{};
    }
  }

  Future<void> saveFavoriteRestaurantIds(Set<String> restaurantIds) async {
    final normalized = restaurantIds
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toSet();
    if (_useSupabaseBackend && session != null) {
      try {
        final client = WaselSupabase.client;
        final userId = session!.userId;
        final existingRows = await client.from('favorites')
            .select('restaurant_id').eq('user_id', userId);
        final existing = (existingRows as List)
            .map((row) => row['restaurant_id'].toString()).toSet();
        final additions = normalized.difference(existing);
        final removals = existing.difference(normalized);
        if (additions.isNotEmpty) {
          await client.from('favorites').insert(additions.map((id) => {
            'user_id': userId, 'restaurant_id': id,
          }).toList());
        }
        for (final id in removals) {
          await client.from('favorites').delete()
              .eq('user_id', userId).eq('restaurant_id', id);
        }
        return;
      } catch (error) {
        throw WaselApiException(_supabaseErrorMessage(error));
      }
    }
    const key = 'wasel.favorite-restaurants';
    final sorted = normalized.toList()..sort();
    await _sessionStore.write(key, jsonEncode(sorted));
  }

  bool _isRestaurantOpenNow(Map<String, dynamic> restaurant) {
    if (restaurant['status'] != 'ACTIVE' || restaurant['is_temporarily_closed'] == true) {
      return false;
    }
    final hours = restaurant['working_hours_json'];
    if (hours is! Map) return true;
    final daily = hours['daily'];
    if (daily is! Map) return true;
    final open = _clockMinutes(daily['open']?.toString());
    final close = _clockMinutes(daily['close']?.toString());
    if (open == null || close == null) return true;
    final damascusNow = DateTime.now().toUtc().add(const Duration(hours: 3));
    final now = damascusNow.hour * 60 + damascusNow.minute;
    return open <= close ? now >= open && now < close : now >= open || now < close;
  }

  int? _clockMinutes(String? value) {
    if (value == null) return null;
    final parts = value.split(':');
    if (parts.length != 2) return null;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null || hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      return null;
    }
    return hour * 60 + minute;
  }

  Future<List<Map<String, dynamic>>> listRestaurants() async {
    if (_useSupabaseBackend) {
      try {
        final data = await WaselSupabase.client.from('restaurants')
            .select('id,zone_id,name_ar,description_ar,address_text,logo_url,cover_image_url,status,is_temporarily_closed,working_hours_json,min_order_amount,delivery_fee,delivery_fee_paid_by,location,service_zones(city_name,name_ar)')
            .eq('status', 'ACTIVE').isFilter('deleted_at', null)
            .order('created_at', ascending: false);
        return (data as List).map((source) {
          final row = Map<String, dynamic>.from(source);
          final zone = row.remove('service_zones');
          if (zone is Map) {
            row['city_name'] = zone['city_name'];
            row['zone_name_ar'] = zone['name_ar'];
          }
          row['is_open_now'] = _isRestaurantOpenNow(row);
          return row;
        }).toList();
      } catch (error) {
        throw WaselApiException(_supabaseErrorMessage(error));
      }
    }
    final data = await _request('/restaurants', requiresAuth: false) as List<dynamic>;
    return data.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>?> getMyRestaurant() async {
    if (_useSupabaseBackend) {
      try {
        final data = await WaselSupabase.client.from('restaurants').select('*')
            .eq('owner_user_id', session?.userId ?? '').isFilter('deleted_at', null).maybeSingle();
        return data == null ? null : Map<String, dynamic>.from(data);
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    final data = await _request('/restaurants/mine');
    return data is Map<String, dynamic> ? data : null;
  }

  Future<List<Map<String, dynamic>>> listServiceZones() async {
    if (_useSupabaseBackend) {
      try {
        final data = await WaselSupabase.client.from('service_zones')
            .select('id,city_name,name_ar,base_delivery_fee,is_active,coverage_polygon')
            .eq('is_active', true).order('city_name');
        return (data).map((row) => Map<String, dynamic>.from(row)).toList();
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    final data =
        await _request('/restaurants/service-zones', requiresAuth: false)
            as List<dynamic>;
    return data.cast<Map<String, dynamic>>();
  }

  Future<String> getMyPhone() async {
    if (_useSupabaseBackend) {
      try {
        final userId = session?.userId ?? '';
        if (userId.isEmpty) return '';
        final row = await WaselSupabase.client.from('users')
            .select('phone').eq('id', userId).maybeSingle();
        return row?['phone']?.toString() ?? '';
      } catch (error) {
        throw WaselApiException(_supabaseErrorMessage(error));
      }
    }
    return '';
  }

  Future<void> updateMyPhone(String phone) async {
    if (_useSupabaseBackend) {
      await _supabaseRpc('wasel_update_my_phone', {'p_phone': phone.trim()});
      return;
    }
    throw const WaselApiException('تحديث رقم التواصل متاح عبر Supabase فقط.');
  }

  Future<Map<String, dynamic>> submitRestaurantApplication({
    required String zoneId,
    required String nameAr,
    required String descriptionAr,
    required String addressText,
    required double lat,
    required double lng,
    required String minOrderAmount,
    required String deliveryFee,
    required String deliveryFeePaidBy,
  }) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_submit_restaurant_application', {
        'p_zone_id': zoneId, 'p_name_ar': nameAr, 'p_description_ar': descriptionAr,
        'p_address_text': addressText, 'p_lat': lat, 'p_lng': lng,
        'p_min_order_amount': minOrderAmount, 'p_delivery_fee': deliveryFee,
        'p_delivery_fee_paid_by': deliveryFeePaidBy,
      });
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/restaurants/applications',
      method: 'POST',
      body: {
        'zoneId': zoneId,
        'nameAr': nameAr,
        'descriptionAr': descriptionAr,
        'addressText': addressText,
        'lat': lat,
        'lng': lng,
        'minOrderAmount': minOrderAmount,
        'deliveryFee': deliveryFee,
        'deliveryFeePaidBy': deliveryFeePaidBy,
      },
    );
  }

  Future<Map<String, dynamic>> updateRestaurantAvailability({
    required String restaurantId,
    required bool isTemporarilyClosed,
    required String opensAt,
    required String closesAt,
  }) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_set_restaurant_availability', {
        'p_restaurant_id': restaurantId,
        'p_is_temporarily_closed': isTemporarilyClosed,
      });
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/restaurants/$restaurantId/availability',
      method: 'PATCH',
      body: {
        'isTemporarilyClosed': isTemporarilyClosed,
        'workingHoursJson': {'open': opensAt, 'close': closesAt},
      },
    );
  }

  Future<Map<String, dynamic>> getRestaurantManageMenu(
      String restaurantId) async {
    if (_useSupabaseBackend) {
      try {
        final client = WaselSupabase.client;
        final categories = await client.from('categories').select('*').eq('restaurant_id', restaurantId).order('sort_order');
        final products = await client.from('products').select('*').eq('restaurant_id', restaurantId).order('name_ar');
        final ids = (products).map((p) => p['id'].toString()).toList();
        final options = ids.isEmpty ? <dynamic>[] : await client.from('product_options').select('*').inFilter('product_id', ids);
        final images = ids.isEmpty ? <dynamic>[] : await client.from('product_images').select('*').inFilter('product_id', ids).order('sort_order');
        final optionsByProduct = <String, List<Map<String, dynamic>>>{};
        final imagesByProduct = <String, List<Map<String, dynamic>>>{};
        for (final item in options) {
          final row = Map<String, dynamic>.from(item);
          (optionsByProduct[row['product_id'].toString()] ??= []).add(row);
        }
        for (final item in images) {
          final row = Map<String, dynamic>.from(item);
          final storedPath = row['image_url']?.toString() ?? '';
          if (storedPath.startsWith('http')) {
            (imagesByProduct[row['product_id'].toString()] ??= []).add(row);
          } else if (storedPath.isNotEmpty) {
            try {
              row['image_url'] = await WaselSupabase.createMenuImageSignedUrl(storedPath);
              (imagesByProduct[row['product_id'].toString()] ??= []).add(row);
            } catch (_) {}
          }
        }
        return {
          'categories': (categories as List).map((row) => Map<String, dynamic>.from(row)).toList(),
          'products': (products).map((item) {
            final row = Map<String, dynamic>.from(item);
            row['options'] = optionsByProduct[row['id'].toString()] ?? <Map<String, dynamic>>[];
            row['images'] = imagesByProduct[row['id'].toString()] ?? <Map<String, dynamic>>[];
            return row;
          }).toList(),
        };
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    return await _request('/restaurants/$restaurantId/manage-menu');
  }

  Future<Map<String, dynamic>> createRestaurantCategory({
    required String restaurantId,
    required String nameAr,
    int sortOrder = 0,
  }) async {
    if (_useSupabaseBackend) {
      try {
        final row = await WaselSupabase.client.from('categories').insert({
          'restaurant_id': restaurantId, 'name_ar': nameAr, 'sort_order': sortOrder,
        }).select().single();
        return Map<String, dynamic>.from(row);
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    return await _request(
      '/restaurants/$restaurantId/categories',
      method: 'POST',
      body: {'nameAr': nameAr, 'sortOrder': sortOrder},
    );
  }

  Future<Map<String, dynamic>> createRestaurantProduct({
    required String restaurantId,
    required String categoryId,
    required String nameAr,
    required String descriptionAr,
    required double price,
  }) async {
    if (_useSupabaseBackend) {
      try {
        final row = await WaselSupabase.client.from('products').insert({
          'restaurant_id': restaurantId, 'category_id': categoryId,
          'name_ar': nameAr, 'description_ar': descriptionAr, 'price': price,
        }).select().single();
        return Map<String, dynamic>.from(row);
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    return await _request(
      '/restaurants/$restaurantId/products',
      method: 'POST',
      body: {
        'categoryId': categoryId,
        'nameAr': nameAr,
        'descriptionAr': descriptionAr,
        'price': price,
      },
    );
  }

  Future<Map<String, dynamic>> createRestaurantProductOption({
    required String restaurantId,
    required String productId,
    required String optionNameAr,
    required String extraPrice,
  }) async {
    if (_useSupabaseBackend) {
      try {
        final row = await WaselSupabase.client.from('product_options').insert({
          'product_id': productId, 'option_name_ar': optionNameAr,
          'extra_price': double.parse(extraPrice),
        }).select().single();
        return Map<String, dynamic>.from(row);
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    return await _request(
      '/restaurants/$restaurantId/products/$productId/options',
      method: 'POST',
      body: {
        'optionNameAr': optionNameAr,
        'extraPrice': extraPrice,
      },
    );
  }

  Future<Map<String, dynamic>> setRestaurantProductAvailability({
    required String restaurantId,
    required String productId,
    required bool isAvailable,
  }) async {
    if (_useSupabaseBackend) {
      try {
        final row = await WaselSupabase.client.from('products').update({
          'is_available': isAvailable,
        }).eq('id', productId).eq('restaurant_id', restaurantId).select().single();
        return Map<String, dynamic>.from(row);
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    return await _request(
      '/restaurants/$restaurantId/products/$productId/availability',
      method: 'PATCH',
      body: {'isAvailable': isAvailable},
    );
  }

  Future<Map<String, dynamic>> getRestaurantMenu(String restaurantId) async {
    if (_useSupabaseBackend) {
      try {
        final client = WaselSupabase.client;
        final categories = await client.from('categories').select('id,restaurant_id,name_ar,sort_order')
            .eq('restaurant_id', restaurantId).order('sort_order');
        final products = await client.from('products').select('id,restaurant_id,category_id,name_ar,description_ar,price,is_available,is_deleted')
            .eq('restaurant_id', restaurantId).eq('is_available', true).eq('is_deleted', false).order('name_ar');
        final ids = (products).map((p) => p['id'].toString()).toList();
        final options = ids.isEmpty ? <dynamic>[] : await client.from('product_options')
            .select('id,product_id,option_name_ar,extra_price').inFilter('product_id', ids);
        final images = ids.isEmpty ? <dynamic>[] : await client.from('product_images').select('*').inFilter('product_id', ids).order('sort_order');
        final imagesByProduct = <String, List<Map<String, dynamic>>>{};
        for (final item in images) {
          final row = Map<String, dynamic>.from(item);
          final storedPath = row['image_url']?.toString() ?? '';
          if (storedPath.startsWith('http')) {
            (imagesByProduct[row['product_id'].toString()] ??= []).add(row);
          } else if (storedPath.isNotEmpty) {
            try {
              row['image_url'] = await WaselSupabase.createMenuImageSignedUrl(storedPath);
              (imagesByProduct[row['product_id'].toString()] ??= []).add(row);
            } catch (_) {}
          }
        }
        final grouped = <String, List<Map<String, dynamic>>>{};
        for (final option in options) {
          final row = Map<String, dynamic>.from(option);
          (grouped[row['product_id'].toString()] ??= []).add({
            'id': row['id'], 'option_name_ar': row['option_name_ar'], 'extra_price': row['extra_price']});
        }
        return {
          'categories': (categories as List).map((row) => Map<String, dynamic>.from(row)).toList(),
          'products': (products).map((row) {
            final product = Map<String, dynamic>.from(row);
            product['options'] = grouped[product['id'].toString()] ?? <Map<String, dynamic>>[];
            product['images'] = imagesByProduct[product['id'].toString()] ?? <Map<String, dynamic>>[];
            return product;
          }).toList(),
        };
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    return await _request('/restaurants/$restaurantId/menu', requiresAuth: false);
  }

  Future<Map<String, dynamic>> uploadRestaurantProductImage({
    required String restaurantId,
    required String productId,
    required String fileName,
    required List<int> bytes,
  }) async {
    if (_useSupabaseBackend) {
      try {
        final extension = fileName.toLowerCase().split('.').last;
        final contentType = switch (extension) {
          'jpg' || 'jpeg' => 'image/jpeg', 'png' => 'image/png', 'webp' => 'image/webp', _ => null,
        };
        if (contentType == null) throw const WaselApiException('صيغة الصورة غير مدعومة.');
        final path = await WaselSupabase.uploadMenuImage(
          restaurantId: restaurantId, productId: productId,
          bytes: Uint8List.fromList(bytes), fileExtension: extension, contentType: contentType,
        );
        final existing = await WaselSupabase.client.from('product_images').select('id').eq('product_id', productId);
        await WaselSupabase.client.from('product_images').insert({
          'product_id': productId, 'image_url': path, 'sort_order': (existing).length,
        });
        final signedUrl = await WaselSupabase.createMenuImageSignedUrl(path);
        return {'storagePath': path, 'imageUrl': signedUrl};
      } catch (error) {
        if (error is WaselApiException) rethrow;
        throw WaselApiException(_supabaseErrorMessage(error));
      }
    }
    if (bytes.isEmpty || bytes.length > 8 * 1024 * 1024) {
      throw const WaselApiException('حجم الصورة يجب ألا يتجاوز 8 ميغابايت.');
    }
    final extension = fileName.toLowerCase().split('.').last;
    final contentType = switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => null,
    };
    if (contentType == null) {
      throw const WaselApiException(
          'صيغة الصورة غير مدعومة. استخدم JPG أو PNG أو WebP.');
    }

    final signed = await _request(
      '/restaurants/$restaurantId/products/$productId/image-upload',
      method: 'POST',
      body: {'contentType': contentType, 'size': bytes.length},
    );

    final uploadUrl = signed['signedUploadUrl']?.toString();
    final storagePath = signed['storagePath']?.toString();
    final bucket = signed['bucket']?.toString();
    if (uploadUrl == null ||
        storagePath == null ||
        bucket != 'wasel-menu-images') {
      throw const WaselApiException(
          'لم يتمكن الخادم من تجهيز رابط رفع آمن للصورة.');
    }

    late http.Response uploaded;
    try {
      uploaded = await _httpClient
          .put(
            Uri.parse(uploadUrl),
            headers: {
              'Content-Type': contentType,
              'x-upsert': 'false',
            },
            body: bytes,
          )
          .timeout(const Duration(seconds: 60));
    } catch (_) {
      throw const WaselApiException(
          'تعذر رفع الصورة إلى التخزين. تحقق من الإنترنت وحاول مجدداً.');
    }
    if (uploaded.statusCode < 200 || uploaded.statusCode >= 300) {
      throw WaselApiException(
        'فشل رفع الصورة إلى التخزين (${uploaded.statusCode}).',
        statusCode: uploaded.statusCode,
      );
    }

    return await _request(
      '/restaurants/$restaurantId/products/$productId/image-complete',
      method: 'POST',
      body: {
        'storagePath': storagePath,
        'contentType': contentType,
        'size': bytes.length,
      },
    );
  }

  String _newIdempotencyUuidV4() {
    final random = math.Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex =
        bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<Map<String, dynamic>> updateDriverLocation({
    required double lat,
    required double lng,
    required double accuracyMeters,
  }) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_record_driver_location', {
        'p_lat': lat, 'p_lng': lng,
      });
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/driver/location',
      method: 'POST',
      body: {
        'lat': lat,
        'lng': lng,
        'accuracyMeters': accuracyMeters,
      },
    );
  }

  Future<Map<String, dynamic>> getOrderDriverLocation(String orderId) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_order_tracking_snapshot', {'p_order_id': orderId});
      return Map<String, dynamic>.from(result);
    }
    return await _request('/orders/$orderId/driver-location');
  }

  Future<Map<String, dynamic>> getDrivingRoute({
    required double fromLat,
    required double fromLng,
    required double toLat,
    required double toLng,
  }) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_client_map_route', {
        'p_from_lat': fromLat, 'p_from_lng': fromLng,
        'p_to_lat': toLat, 'p_to_lng': toLng,
      });
      final rows = result is List ? result : const [];
      if (rows.isEmpty) throw const WaselApiException('لا يوجد مسار طرق صالح بين الموقعين.');
      return Map<String, dynamic>.from(rows.first);
    }
    final query = Uri(queryParameters: {
      'fromLat': fromLat.toString(),
      'fromLng': fromLng.toString(),
      'toLat': toLat.toString(),
      'toLng': toLng.toString(),
    }).query;
    return await _request('/maps/route?$query');
  }

  Future<Map<String, dynamic>> createOrder({
    required String restaurantId,
    required String zoneId,
    required String addressText,
    required double lat,
    required double lng,
    required String phone,
    String? deliveryNotes,
    required List<Map<String, dynamic>> items,
  }) async {
    final currentSession = session;
    if (currentSession == null) {
      throw const WaselApiException(
          'انتهت جلسة الدخول. سجّل الدخول مجدداً قبل متابعة العملية.',
          statusCode: 401);
    }

    final body = {
      'restaurantId': restaurantId,
      'zoneId': zoneId,
      'addressText': addressText,
      'lat': lat,
      'lng': lng,
      'phone': phone,
      'deliveryNotes': deliveryNotes,
      'items': items,
    };
    final storageKey = 'wasel.pending-order.${currentSession.userId}';
    final payloadFingerprint =
        sha256.convert(utf8.encode(jsonEncode(body))).toString();
    String? idempotencyKey;
    final pendingRaw = await _sessionStore.read(storageKey);
    if (pendingRaw != null) {
      try {
        final pending = jsonDecode(pendingRaw);
        if (pending is Map<String, dynamic> &&
            pending['payload'] == payloadFingerprint &&
            pending['key'] is String) {
          idempotencyKey = pending['key'] as String;
        }
      } catch (_) {
        // Replace malformed local state with a fresh request key below.
      }
    }
    idempotencyKey ??= _newIdempotencyUuidV4();
    await _sessionStore.write(
        storageKey,
        jsonEncode({
          'key': idempotencyKey,
          'payload': payloadFingerprint,
        }));

    if (_useSupabaseBackend) {
      try {
        final response = await _supabaseRpc('wasel_create_order', {
          'p_restaurant_id': restaurantId,
          'p_zone_id': zoneId,
          'p_address_text': addressText,
          'p_lat': lat,
          'p_lng': lng,
          'p_phone': phone,
          'p_delivery_notes': deliveryNotes,
          'p_items': items,
          'p_idempotency_key': idempotencyKey,
        });
        final latestPendingRaw = await _sessionStore.read(storageKey);
        if (latestPendingRaw != null) {
          try {
            final latestPending = jsonDecode(latestPendingRaw);
            if (latestPending is Map<String, dynamic> && latestPending['key'] == idempotencyKey) {
              await _sessionStore.delete(storageKey);
            }
          } catch (_) { await _sessionStore.delete(storageKey); }
        }
        return Map<String, dynamic>.from(response);
      } catch (error) {
        if (error is WaselApiException) rethrow;
        throw WaselApiException(_supabaseErrorMessage(error));
      }
    }
    final response = await _request(
      '/orders',
      method: 'POST',
      body: body,
      extraHeaders: {'Idempotency-Key': idempotencyKey},
    );

    final latestPendingRaw = await _sessionStore.read(storageKey);
    if (latestPendingRaw != null) {
      try {
        final latestPending = jsonDecode(latestPendingRaw);
        if (latestPending is Map<String, dynamic> &&
            latestPending['key'] == idempotencyKey) {
          await _sessionStore.delete(storageKey);
        }
      } catch (_) {
        await _sessionStore.delete(storageKey);
      }
    }
    return response;
  }

  Future<Map<String, dynamic>> transitionOrder(
    String orderId,
    String targetStatus, {
    String? reason,
    int? prepMinutes,
  }) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_transition_order_status', {
        'p_order_id': orderId, 'p_target_status': targetStatus,
        'p_reason': reason, 'p_prep_minutes': prepMinutes,
      });
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/orders/$orderId/status',
      method: 'PATCH',
      body: {
        'targetStatus': targetStatus,
        if (reason != null) 'reason': reason,
        if (prepMinutes != null) 'prepMinutes': prepMinutes,
      },
    );
  }

  Future<Map<String, dynamic>> completeDelivery(
      String orderId, String cashCollected) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_complete_delivery', {
        'p_order_id': orderId, 'p_cash_collected': cashCollected,
      });
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/orders/$orderId/complete-delivery',
      method: 'POST',
      body: {'cashCollected': cashCollected},
    );
  }

  Future<Map<String, dynamic>> declineDriverOffer(
      String orderId, String reason) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_decline_driver_offer', {
        'p_order_id': orderId, 'p_reason': reason,
      });
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/orders/$orderId/decline-driver-offer',
      method: 'POST',
      body: {'reason': reason},
    );
  }

  Future<Map<String, dynamic>> submitTopup({
    required String amount,
    required String method,
    required String proofReference,
  }) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_request_driver_topup', {
        'p_amount': amount, 'p_method': method,
        'p_proof_reference': proofReference, 'p_proof_file_url': null,
      });
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/driver/topup-requests',
      method: 'POST',
      body: {
        'amount': double.parse(amount),
        'method': method,
        'proofReference': proofReference,
      },
    );
  }

  Future<List<Map<String, dynamic>>> listAdminDrivers() async {
    if (_useSupabaseBackend) {
      try {
        final profiles = await WaselSupabase.client.from('driver_profiles').select('*').order('user_id');
        final ids = (profiles).map((row) => row['user_id'].toString()).toList();
        if (ids.isEmpty) return [];
        final users = await WaselSupabase.client.from('users').select('id,full_name,email,phone,is_active,is_verified').inFilter('id', ids);
        final zoneIds = (profiles).map((row) => row['zone_id']).whereType<String>().toList();
        final zones = zoneIds.isEmpty
            ? <dynamic>[]
            : await WaselSupabase.client.from('service_zones').select('id,name_ar').inFilter('id', zoneIds);
        final byId = {for (final row in users) row['id'].toString(): Map<String, dynamic>.from(row)};
        final zoneById = {for (final row in zones) row['id'].toString(): row['name_ar']};
        return profiles.map((row) {
          final profile = Map<String, dynamic>.from(row);
          final user = byId[profile['user_id'].toString()] ?? <String, dynamic>{};
          return {
            ...profile, ...user,
            'id': profile['user_id'],
            'zone_name_ar': zoneById[profile['zone_id']?.toString()],
          };
        }).toList();
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    final data = await _request('/admin/drivers') as List<dynamic>;
    return data.cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> listAdminRestaurants() async {
    if (_useSupabaseBackend) {
      try {
        final data = await WaselSupabase.client.from('restaurants').select('*').isFilter('deleted_at', null).order('created_at', ascending: false);
        return (data).map((row) => Map<String, dynamic>.from(row)).toList();
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    final data = await _request('/admin/restaurants') as List<dynamic>;
    return data.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> reviewRestaurantApplication(
    String restaurantId,
    String status,
    String reason,
  ) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_admin_review_restaurant', {
        'p_restaurant_id': restaurantId, 'p_decision': status, 'p_reason': reason,
      });
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/admin/restaurants/$restaurantId/review',
      method: 'PATCH',
      body: {'status': status, 'reason': reason},
    );
  }

  Future<Map<String, dynamic>> assignDriver(
      String orderId, String driverId) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_assign_driver', {
        'p_order_id': orderId, 'p_driver_id': driverId,
      });
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/orders/$orderId/assign-driver',
      method: 'POST',
      body: {'driverId': driverId},
    );
  }

  Future<List<Map<String, dynamic>>> listOrders() async {
    if (_useSupabaseBackend) {
      try {
        final data = await WaselSupabase.client.from('orders')
            .select('*,order_items(*),order_status_history(*)')
            .order('created_at', ascending: false);
        return (data).map((row) {
          final order = Map<String, dynamic>.from(row);
          order['status_history'] = order.remove('order_status_history') ?? [];
          return order;
        }).toList();
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    final data = await _request('/orders') as List<dynamic>;
    return data.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> getDriverWallet() async {
    if (_useSupabaseBackend) {
      try {
        final driverId = session?.userId ?? '';
        final client = WaselSupabase.client;
        final wallet = await client.from('driver_wallets').select('*').eq('driver_id', driverId).maybeSingle();
        final profile = await client.from('driver_profiles').select('*,users!inner(full_name,is_verified,is_active),service_zones(name_ar)').eq('user_id', driverId).maybeSingle();
        final transactions = await client.from('wallet_transactions').select('*').eq('driver_id', driverId).order('created_at', ascending: false).limit(100);
        final receivables = await client.from('driver_receivables').select('*').eq('driver_id', driverId).order('created_at', ascending: false).limit(100);
        final topups = await client.from('topup_requests').select('*').eq('driver_id', driverId).order('created_at', ascending: false).limit(100);
        final profileData = profile == null ? <String, dynamic>{} : Map<String, dynamic>.from(profile);
        final userData = profileData.remove('users');
        final zoneData = profileData.remove('service_zones');
        profileData['is_verified'] = userData is Map ? userData['is_verified'] == true : false;
        profileData['is_active'] = userData is Map ? userData['is_active'] == true : false;
        profileData['full_name'] = userData is Map ? userData['full_name'] : null;
        profileData['zone_name_ar'] = zoneData is Map ? zoneData['name_ar'] : null;
        return {'profile': profileData, 'wallet': wallet ?? {}, 'transactions': transactions, 'receivables': receivables, 'topupRequests': topups};
      } catch (error) { throw WaselApiException(_supabaseErrorMessage(error)); }
    }
    return await _request('/driver/wallet');
  }

  Future<Map<String, dynamic>> setDriverOnline(bool online) async {
    if (_useSupabaseBackend) {
      final result = await _supabaseRpc('wasel_set_driver_online', {'p_is_online': online});
      return Map<String, dynamic>.from(result);
    }
    return await _request(
      '/driver/online-status',
      method: 'PATCH',
      body: {'isOnline': online},
    );
  }

  void signOut() {
    if (_useSupabaseBackend && WaselSupabase.isInitialized) {
      unawaited(WaselSupabase.signOut());
    }
    session = null;
    unawaited(_clearStoredSession());
  }
}
