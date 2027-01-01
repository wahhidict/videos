import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Supabase client boundary for WASEL.
///
/// This client is deliberately separate from the legacy WaselApi until every
/// application workflow has been migrated and verified. Do not put secret keys
/// here; only the project's publishable key is accepted.
class WaselSupabase {
  WaselSupabase._();

  static const String _url = String.fromEnvironment('SUPABASE_URL');
  static const String _publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );

  static bool _initialized = false;

  static bool get isConfigured =>
      _url.startsWith('https://') &&
      _url.endsWith('.supabase.co') &&
      _publishableKey.isNotEmpty &&
      !_publishableKey.startsWith('sb_secret_');

  static bool get isInitialized => _initialized;

  static Future<bool> initializeIfConfigured() async {
    if (!isConfigured) return false;
    if (_initialized) return true;

    await Supabase.initialize(
      url: _url,
      publishableKey: _publishableKey,
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
      ),
    );
    _initialized = true;
    return true;
  }

  static SupabaseClient get client {
    if (!_initialized) {
      throw StateError(
        'Supabase is not initialized. Provide SUPABASE_URL and '
        'SUPABASE_PUBLISHABLE_KEY at build time.',
      );
    }
    return Supabase.instance.client;
  }

  static Session? get session =>
      _initialized ? client.auth.currentSession : null;

  static User? get currentUser => _initialized ? client.auth.currentUser : null;

  static List<String> get currentRoles {
    final roles = currentUser?.appMetadata['roles'];
    if (roles is! List) return const [];
    return roles.whereType<String>().toList(growable: false);
  }

  static Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) {
    return client.auth.signInWithPassword(
      email: email.trim().toLowerCase(),
      password: password,
    );
  }

  /// Public onboarding is limited to the three non-privileged app roles.
  /// The database trigger validates the allow-list and assigns app_metadata;
  /// client-supplied metadata is never used directly for authorization.
  static Future<AuthResponse> signUpAccount({
    required String email,
    required String password,
    required String fullName,
    required String phone,
    required String role,
    String? restaurantName,
    String? restaurantAddress,
  }) async {
    const allowedRoles = {'CUSTOMER', 'DRIVER', 'RESTAURANT_OWNER'};
    if (!allowedRoles.contains(role)) {
      throw ArgumentError.value(role, 'role', 'Unsupported public WASEL role');
    }
    final normalizedEmail = email.trim().toLowerCase();
    final response = await client.functions.invoke(
      'wasel-public-signup',
      body: {
        'email': normalizedEmail,
        'password': password,
        'fullName': fullName.trim(),
        'phone': phone.trim(),
        'role': role,
        if (restaurantName != null && restaurantName.trim().isNotEmpty)
          'restaurantName': restaurantName.trim(),
        if (restaurantAddress != null && restaurantAddress.trim().isNotEmpty)
          'restaurantAddress': restaurantAddress.trim(),
      },
    );
    if (response.status < 200 || response.status >= 300) {
      final data = response.data;
      final code = data is Map ? data['error']?.toString() : null;
      throw StateError(code ?? 'تعذر إنشاء الحساب التجريبي.');
    }
    final data = response.data;
    if (data is! Map || data['created'] != true) {
      throw StateError('استجابة إنشاء الحساب غير صالحة.');
    }

    // The Edge Function creates the user with email_confirm=true. Signing in
    // immediately gives the test user a normal Supabase Auth session without
    // email OTP or a confirmation message.
    return client.auth.signInWithPassword(
      email: normalizedEmail,
      password: password,
    );
  }

  static Future<void> signOut() => client.auth.signOut();

  static Future<Map<String, dynamic>> claimFirstSuperAdmin(
    String bootstrapToken,
  ) async {
    final response = await client.functions.invoke(
      'wasel-bootstrap-admin',
      body: {'bootstrapToken': bootstrapToken},
    );
    if (response.status < 200 || response.status >= 300) {
      throw StateError('تعذر تفعيل حساب المدير الأعلى في Supabase.');
    }
    final data = response.data;
    if (data is! Map) {
      throw StateError('استجابة تهيئة المدير غير صالحة.');
    }
    return Map<String, dynamic>.from(data);
  }

  static Future<Map<String, dynamic>> claimPreprovisionedProfile(
    String inviteToken,
  ) async {
    final data = await client.rpc(
      'claim_preprovisioned_wasel_profile',
      params: {'p_invite_token': inviteToken},
    );
    if (data is! Map) {
      throw StateError('استجابة ربط الحساب غير صالحة.');
    }
    return Map<String, dynamic>.from(data);
  }

  static Future<Map<String, dynamic>> issueProfileInvite(
    String appUserId,
  ) async {
    final response = await client.functions.invoke(
      'wasel-issue-profile-invite',
      body: {'appUserId': appUserId},
    );
    if (response.status < 200 || response.status >= 300) {
      throw StateError('تعذر إصدار دعوة ربط الحساب.');
    }
    final data = response.data;
    if (data is! Map) {
      throw StateError('استجابة دعوة الحساب غير صالحة.');
    }
    return Map<String, dynamic>.from(data);
  }

  static Future<dynamic> rpc(
    String functionName, {
    Map<String, dynamic> params = const {},
  }) {
    return client.rpc(functionName, params: params);
  }

  static Future<String> uploadMenuImage({
    required String restaurantId,
    required String productId,
    required Uint8List bytes,
    required String fileExtension,
    required String contentType,
  }) async {
    final safeExtension = fileExtension.toLowerCase().replaceAll('.', '');
    if (!const {'jpg', 'jpeg', 'png', 'webp'}.contains(safeExtension)) {
      throw ArgumentError.value(
        fileExtension,
        'extension',
        'Unsupported image type',
      );
    }
    if (!const {
      'image/jpeg',
      'image/png',
      'image/webp',
    }.contains(contentType)) {
      throw ArgumentError.value(
        contentType,
        'contentType',
        'Unsupported image MIME',
      );
    }
    if (bytes.isEmpty || bytes.length > 8 * 1024 * 1024) {
      throw ArgumentError('Image must be non-empty and no larger than 8 MiB.');
    }

    final fileName =
        '${DateTime.now().toUtc().microsecondsSinceEpoch}-${client.auth.currentUser!.id}.$safeExtension';
    final path = '${restaurantId}/${productId}/$fileName';

    await client.storage
        .from('wasel-menu-images')
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: contentType, upsert: false),
        );
    return path;
  }

  static Future<String> createMenuImageSignedUrl(
    String objectPath, {
    int expiresInSeconds = 3600,
  }) {
    if (expiresInSeconds < 60 || expiresInSeconds > 86400) {
      throw ArgumentError.value(
        expiresInSeconds,
        'expiresInSeconds',
        'Must be between 60 and 86400.',
      );
    }
    return client.storage
        .from('wasel-menu-images')
        .createSignedUrl(objectPath, expiresInSeconds);
  }

  static Future<RealtimeChannel> subscribeToOrder({
    required String orderId,
    required void Function(PostgresChangePayload payload) onChange,
    required void Function(RealtimeSubscribeStatus status) onStatus,
  }) async {
    final accessToken = client.auth.currentSession?.accessToken;
    if (accessToken == null || accessToken.isEmpty) {
      throw StateError(
        'A signed-in session is required for private order updates.',
      );
    }

    // Private Realtime topics use the caller's JWT for realtime.messages RLS.
    await client.realtime.setAuth(accessToken);

    final channel = client.channel(
      'wasel:order:$orderId',
      opts: const RealtimeChannelConfig(private: true),
    );
    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'orders',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'id',
            value: orderId,
          ),
          callback: onChange,
        )
        .subscribe((status, [_]) => onStatus(status));
    return channel;
  }

  static Future<void> unsubscribe(RealtimeChannel channel) async {
    await client.removeChannel(channel);
  }
}
