import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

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

class WaselApi {
  static const _sessionStorageKey = 'wasel.auth.session.v1';

  WaselApi({
    String? baseUrl,
    this.onSessionExpired,
    http.Client? httpClient,
    WaselSessionStore? sessionStore,
  })  : _httpClient = httpClient ?? http.Client(),
        _sessionStore = sessionStore ?? const _SecureWaselSessionStore(),
        baseUrl = (baseUrl ??
                const String.fromEnvironment(
                  'API_BASE_URL',
                  defaultValue: 'https://videos.ethiodeploy.app/api/v1',
                ))
            .replaceAll(RegExp(r'/+$'), '');

  final String baseUrl;
  final void Function()? onSessionExpired;
  final http.Client _httpClient;
  final WaselSessionStore _sessionStore;
  AuthSession? session;
  Future<AuthSession?>? _refreshInFlight;

  Future<void> restoreSession() async {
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

  Future<AuthSession> login(String email, String password) async {
    final data = await _request(
      '/auth/login',
      method: 'POST',
      body: {'email': email.trim(), 'password': password},
      retryWithRefresh: false,
      requiresAuth: false,
    ) as Map<String, dynamic>;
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
  }) async {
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
    ) as Map<String, dynamic>;
    session = AuthSession.fromJson(data);
    await _persistSession();
    return session!;
  }

  Future<Set<String>> loadFavoriteRestaurantIds() async {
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
    const key = 'wasel.favorite-restaurants';
    final normalized = restaurantIds
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toList()
      ..sort();
    await _sessionStore.write(key, jsonEncode(normalized));
  }

  Future<List<Map<String, dynamic>>> listRestaurants() async {
    final data =
        await _request('/restaurants', requiresAuth: false) as List<dynamic>;
    return data.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>?> getMyRestaurant() async {
    final data = await _request('/restaurants/mine');
    return data is Map<String, dynamic> ? data : null;
  }

  Future<List<Map<String, dynamic>>> listServiceZones() async {
    final data =
        await _request('/restaurants/service-zones', requiresAuth: false)
            as List<dynamic>;
    return data.cast<Map<String, dynamic>>();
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
    ) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> updateRestaurantAvailability({
    required String restaurantId,
    required bool isTemporarilyClosed,
    required String opensAt,
    required String closesAt,
  }) async {
    return await _request(
      '/restaurants/$restaurantId/availability',
      method: 'PATCH',
      body: {
        'isTemporarilyClosed': isTemporarilyClosed,
        'workingHoursJson': {'open': opensAt, 'close': closesAt},
      },
    ) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> getRestaurantManageMenu(
      String restaurantId) async {
    return await _request('/restaurants/$restaurantId/manage-menu')
        as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> createRestaurantCategory({
    required String restaurantId,
    required String nameAr,
    int sortOrder = 0,
  }) async {
    return await _request(
      '/restaurants/$restaurantId/categories',
      method: 'POST',
      body: {'nameAr': nameAr, 'sortOrder': sortOrder},
    ) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> createRestaurantProduct({
    required String restaurantId,
    required String categoryId,
    required String nameAr,
    required String descriptionAr,
    required double price,
  }) async {
    return await _request(
      '/restaurants/$restaurantId/products',
      method: 'POST',
      body: {
        'categoryId': categoryId,
        'nameAr': nameAr,
        'descriptionAr': descriptionAr,
        'price': price,
      },
    ) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> createRestaurantProductOption({
    required String restaurantId,
    required String productId,
    required String optionNameAr,
    required String extraPrice,
  }) async {
    return await _request(
      '/restaurants/$restaurantId/products/$productId/options',
      method: 'POST',
      body: {
        'optionNameAr': optionNameAr,
        'extraPrice': extraPrice,
      },
    ) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> setRestaurantProductAvailability({
    required String restaurantId,
    required String productId,
    required bool isAvailable,
  }) async {
    return await _request(
      '/restaurants/$restaurantId/products/$productId/availability',
      method: 'PATCH',
      body: {'isAvailable': isAvailable},
    ) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> getRestaurantMenu(String restaurantId) async {
    return await _request('/restaurants/$restaurantId/menu',
        requiresAuth: false) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> uploadRestaurantProductImage({
    required String restaurantId,
    required String productId,
    required String fileName,
    required List<int> bytes,
  }) async {
    if (bytes.isEmpty || bytes.length > 8 * 1024 * 1024) {
      throw const WaselApiException('حجم الصورة يجب ألا يتجاوز 8 ميغابايت.');
    }
    final extension = fileName.toLowerCase().split('.').last;
    switch (extension) {
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'webp':
        break;
      default:
        throw const WaselApiException(
            'صيغة الصورة غير مدعومة. استخدم JPG أو PNG أو WebP.');
    }

    final signed = await _request(
      '/restaurants/$restaurantId/products/$productId/image-upload',
      method: 'POST',
      body: {
        'contentType': switch (extension) {
          'jpg' || 'jpeg' => 'image/jpeg',
          'png' => 'image/png',
          'webp' => 'image/webp',
          _ => 'application/octet-stream',
        },
        'size': bytes.length
      },
    ) as Map<String, dynamic>;

    final uploadUrl = signed['uploadUrl']?.toString();
    final apiKey = signed['apiKey']?.toString();
    final timestamp = signed['timestamp']?.toString();
    final publicId = signed['publicId']?.toString();
    final assetFolder = signed['assetFolder']?.toString();
    final signature = signed['signature']?.toString();
    if (uploadUrl == null ||
        apiKey == null ||
        timestamp == null ||
        publicId == null ||
        assetFolder == null ||
        signature == null) {
      throw const WaselApiException(
          'لم يتمكن الخادم من تجهيز بيانات رفع الصورة.');
    }

    late http.Response uploaded;
    try {
      final uploadRequest = http.MultipartRequest('POST', Uri.parse(uploadUrl))
        ..fields['api_key'] = apiKey
        ..fields['timestamp'] = timestamp
        ..fields['public_id'] = publicId
        ..fields['asset_folder'] = assetFolder
        ..fields['signature'] = signature
        ..files.add(http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: fileName,
        ));
      final streamed = await _httpClient
          .send(uploadRequest)
          .timeout(const Duration(seconds: 60));
      uploaded = await http.Response.fromStream(streamed)
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw const WaselApiException(
          'تعذر رفع الصورة إلى Cloudinary. تحقق من الإنترنت وحاول مجدداً.');
    }

    dynamic uploadPayload;
    try {
      uploadPayload = jsonDecode(uploaded.body);
    } catch (_) {
      uploadPayload = null;
    }
    if (uploaded.statusCode < 200 || uploaded.statusCode >= 300) {
      final cloudinaryError =
          uploadPayload is Map<String, dynamic> ? uploadPayload['error'] : null;
      final message = cloudinaryError is Map<String, dynamic>
          ? cloudinaryError['message']?.toString()
          : null;
      throw WaselApiException(
        message?.isNotEmpty == true
            ? 'رفض Cloudinary الصورة: $message'
            : 'فشل رفع الصورة إلى Cloudinary (${uploaded.statusCode}).',
        statusCode: uploaded.statusCode,
      );
    }
    if (uploadPayload is! Map<String, dynamic>) {
      throw const WaselApiException(
          'وصل رد غير صالح من Cloudinary بعد رفع الصورة.');
    }

    final responsePublicId = uploadPayload['public_id']?.toString();
    final responseVersion = uploadPayload['version'];
    final responseSignature = uploadPayload['signature']?.toString();
    if (responsePublicId != publicId ||
        responseVersion is! num ||
        responseSignature == null) {
      throw const WaselApiException(
          'بيانات الصورة المرفوعة غير مكتملة أو لا تطابق طلب الرفع.');
    }

    return await _request(
      '/restaurants/$restaurantId/products/$productId/image-complete',
      method: 'POST',
      body: {
        'publicId': publicId,
        'version': responseVersion.toInt(),
        'signature': responseSignature,
      },
    ) as Map<String, dynamic>;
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

    final response = await _request(
      '/orders',
      method: 'POST',
      body: body,
      extraHeaders: {'Idempotency-Key': idempotencyKey},
    ) as Map<String, dynamic>;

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
    return await _request(
      '/orders/$orderId/status',
      method: 'PATCH',
      body: {
        'targetStatus': targetStatus,
        if (reason != null) 'reason': reason,
        if (prepMinutes != null) 'prepMinutes': prepMinutes,
      },
    ) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> completeDelivery(
      String orderId, String cashCollected) async {
    return await _request(
      '/orders/$orderId/complete-delivery',
      method: 'POST',
      body: {'cashCollected': cashCollected},
    ) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> declineDriverOffer(
      String orderId, String reason) async {
    return await _request(
      '/orders/$orderId/decline-driver-offer',
      method: 'POST',
      body: {'reason': reason},
    ) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> submitTopup({
    required String amount,
    required String method,
    required String proofReference,
  }) async {
    return await _request(
      '/driver/topup-requests',
      method: 'POST',
      body: {
        'amount': double.parse(amount),
        'method': method,
        'proofReference': proofReference,
      },
    ) as Map<String, dynamic>;
  }

  Future<List<Map<String, dynamic>>> listAdminDrivers() async {
    final data = await _request('/admin/drivers') as List<dynamic>;
    return data.cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> listAdminRestaurants() async {
    final data = await _request('/admin/restaurants') as List<dynamic>;
    return data.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> reviewRestaurantApplication(
    String restaurantId,
    String status,
    String reason,
  ) async {
    return await _request(
      '/admin/restaurants/$restaurantId/review',
      method: 'PATCH',
      body: {'status': status, 'reason': reason},
    ) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> assignDriver(
      String orderId, String driverId) async {
    return await _request(
      '/orders/$orderId/assign-driver',
      method: 'POST',
      body: {'driverId': driverId},
    ) as Map<String, dynamic>;
  }

  Future<List<Map<String, dynamic>>> listOrders() async {
    final data = await _request('/orders') as List<dynamic>;
    return data.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> getDriverWallet() async {
    return await _request('/driver/wallet') as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> setDriverOnline(bool online) async {
    return await _request(
      '/driver/online-status',
      method: 'PATCH',
      body: {'isOnline': online},
    ) as Map<String, dynamic>;
  }

  void signOut() {
    session = null;
    unawaited(_clearStoredSession());
  }
}
