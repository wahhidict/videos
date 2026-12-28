import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../api/wasel_api.dart';
import '../widgets/wasel_logo.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    required this.api,
    required this.onAuthenticated,
    required this.onBrowseAsGuest,
    this.onDemo,
  });

  final WaselApi api;
  final ValueChanged<AuthSession> onAuthenticated;
  final VoidCallback onBrowseAsGuest;
  final VoidCallback? onDemo;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  static const bool _supabaseBackend = bool.fromEnvironment(
    'WASEL_USE_SUPABASE',
    defaultValue: true,
  );
  static const _cream = Color(0xFFFAF8F5);
  static const _emerald = Color(0xFF0E4D3B);
  static const _orange = Color(0xFFF25C2A);
  static const _fieldFill = Color(0xFFF4F2EE);
  static const _muted = Color(0xFF817C75);
  static const _heroImageUrl =
      'https://images.unsplash.com/photo-1555939594-58d7cb561ad1?auto=format&fit=crop&w=1400&q=85';

  final _formKey = GlobalKey<FormState>();
  final _fullName = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _bootstrapToken = TextEditingController();
  final _inviteToken = TextEditingController();
  final _restaurantName = TextEditingController();
  final _restaurantAddress = TextEditingController();

  bool _isRegister = false;
  bool _isBootstrap = false;
  bool _isLoading = false;
  bool _obscure = true;
  String _role = 'CUSTOMER';
  String? _error;
  String? _notice;

  @override
  void dispose() {
    _fullName.dispose();
    _phone.dispose();
    _email.dispose();
    _password.dispose();
    _bootstrapToken.dispose();
    _inviteToken.dispose();
    _restaurantName.dispose();
    _restaurantAddress.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isLoading = true;
      _error = null;
      _notice = null;
    });

    try {
      final session = _isBootstrap
          ? await widget.api.bootstrapSuperAdmin(
              email: _email.text.trim(),
              password: _password.text,
              bootstrapToken: _bootstrapToken.text.trim(),
            )
          : _isRegister
          ? await widget.api.register(
              fullName: _fullName.text.trim(),
              email: _email.text.trim(),
              phone: _phone.text.trim(),
              password: _password.text,
              role: _role,
              restaurantName: _restaurantName.text.trim(),
              restaurantAddress: _restaurantAddress.text.trim(),
              inviteToken: _inviteToken.text.trim().isEmpty
                  ? null
                  : _inviteToken.text.trim(),
            )
          : await widget.api.login(
              _email.text.trim(),
              _password.text,
              inviteToken: _inviteToken.text.trim().isEmpty
                  ? null
                  : _inviteToken.text.trim(),
            );

      if (!mounted) return;
      widget.onAuthenticated(session);
    } on WaselApiException catch (error) {
      if (mounted) setState(() => _error = _friendlyError(error));
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'تعذر الاتصال بالخادم. تحقق من عنوان API والشبكة.',
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _sendPasswordReset() async {
    final email = _email.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() {
        _error = 'أدخل بريدك الإلكتروني أولاً.';
        _notice = null;
      });
      return;
    }
    setState(() {
      _isLoading = true;
      _error = null;
      _notice = null;
    });
    try {
      await widget.api.requestPasswordReset(email);
      if (!mounted) return;
      setState(
        () => _notice = 'إذا كان البريد مسجلاً، سيصلك رابط استعادة كلمة المرور. افحص الوارد والرسائل غير المرغوبة.',
      );
    } on WaselApiException catch (error) {
      if (mounted) setState(() => _error = _friendlyError(error));
    } catch (_) {
      if (mounted)
        setState(() => _error = 'تعذر طلب استعادة كلمة المرور. حاول مجدداً.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _friendlyError(WaselApiException error) {
    final message = error.message.toLowerCase();

    if (message.contains('users_phone_key') ||
        (message.contains('phone') &&
            (message.contains('unique') ||
                message.contains('already') ||
                message.contains('exist'))) ||
        message.contains('رقم الهاتف مستخدم')) {
      return 'رقم الهاتف مسجّل مسبقاً. استخدم رقماً آخر أو سجّل الدخول إلى حسابك.';
    }

    if (message.contains('users_email_key') ||
        (message.contains('email') &&
            (message.contains('unique') ||
                message.contains('already') ||
                message.contains('exist')))) {
      return 'البريد الإلكتروني مستخدم مسبقاً. جرّب بريداً آخر أو سجّل الدخول.';
    }

    if (message.contains('password') &&
        (message.contains('short') ||
            message.contains('length') ||
            message.contains('8'))) {
      return 'كلمة المرور قصيرة. يجب أن تتكوّن من 8 أحرف على الأقل.';
    }

    if (error.statusCode == 401 ||
        message.contains('invalid credentials') ||
        message.contains('unauthorized')) {
      return 'بيانات تسجيل الدخول غير صحيحة. تأكد من البريد الإلكتروني وكلمة المرور.';
    }

    if (error.statusCode == 409 ||
        message.contains('duplicate key') ||
        message.contains('already exists')) {
      return 'هذه البيانات مسجّلة مسبقاً. راجع رقم الهاتف والبريد الإلكتروني.';
    }

    if (error.statusCode == 400 || error.statusCode == 422) {
      return 'البيانات المدخلة غير صحيحة. راجع الحقول وحاول مرة أخرى.';
    }

    if (error.statusCode != null && error.statusCode! >= 500) {
      return 'حدث خلل مؤقت في الخادم. حاول مرة أخرى بعد قليل.';
    }

    return error.message;
  }

  InputDecoration _fieldDecoration({
    required String hint,
    required IconData icon,
    Widget? suffix,
  }) {
    final outline = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14.r),
      borderSide: const BorderSide(color: Color(0xFFE6E1D9), width: 1),
    );

    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        color: _muted,
        fontSize: 13.sp,
        fontWeight: FontWeight.w500,
      ),
      prefixIcon: Icon(icon, color: _emerald, size: 20.r),
      prefixIconConstraints: BoxConstraints(minWidth: 52.w, minHeight: 52.h),
      suffixIcon: suffix,
      filled: true,
      fillColor: _fieldFill,
      contentPadding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 16.h),
      border: outline,
      enabledBorder: outline,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14.r),
        borderSide: BorderSide(color: _emerald, width: 1.4.w),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14.r),
        borderSide: const BorderSide(color: Color(0xFFD84343)),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14.r),
        borderSide: const BorderSide(color: Color(0xFFD84343), width: 1.3),
      ),
      errorStyle: TextStyle(fontSize: 10.sp, height: 1.3),
    );
  }

  Widget _buildHero(double height) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: ClipRRect(
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(30.r)),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CachedNetworkImage(
              imageUrl: _heroImageUrl,
              fit: BoxFit.cover,
              fadeInDuration: const Duration(milliseconds: 350),
              placeholder: (context, url) => const _HeroFallback(),
              errorWidget: (context, url, error) => const _HeroFallback(),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withOpacity(0.42),
                    const Color(0xFF0E4D3B).withOpacity(0.26),
                    _emerald.withOpacity(0.98),
                  ],
                  stops: const [0, 0.43, 1],
                ),
              ),
            ),
            Positioned(
              top: MediaQuery.paddingOf(context).top + 20.h,
              left: 22.w,
              right: 22.w,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 76.r,
                    height: 76.r,
                    padding: EdgeInsets.all(10.r),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAF8F0),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withOpacity(0.88),
                        width: 2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.22),
                          blurRadius: 22.r,
                          offset: Offset(0, 9.h),
                        ),
                      ],
                    ),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        const Center(child: WaselLogoMark(size: 50)),
                        Positioned(
                          bottom: -3.r,
                          right: -4.r,
                          child: Container(
                            width: 23.r,
                            height: 23.r,
                            decoration: const BoxDecoration(
                              color: _orange,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              LucideIcons.mapPin,
                              size: 13.r,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 15.h),
                  Text(
                    'واصل | WASEL',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 27.sp,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                      shadows: const [
                        Shadow(
                          color: Color(0x55000000),
                          blurRadius: 12,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 7.h),
                  Text(
                    'الطعم اللي بتحبه، صار أقرب لبابك',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.91),
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w500,
                      shadows: const [
                        Shadow(color: Color(0x66000000), blurRadius: 8),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNameField() {
    return TextFormField(
      key: const Key('wasel_full_name_field'),
      controller: _fullName,
      textInputAction: TextInputAction.next,
      decoration: _fieldDecoration(
        hint: 'الاسم الكامل',
        icon: LucideIcons.user,
      ),
      validator: (value) =>
          value == null || value.trim().isEmpty ? 'الاسم مطلوب' : null,
    );
  }

  Widget _buildPhoneField() {
    return TextFormField(
      key: const Key('wasel_phone_field'),
      controller: _phone,
      keyboardType: TextInputType.phone,
      textInputAction: TextInputAction.next,
      decoration: _fieldDecoration(hint: 'رقم الهاتف', icon: LucideIcons.phone),
      validator: (value) =>
          value == null || value.trim().isEmpty ? 'رقم الهاتف مطلوب' : null,
    );
  }

  Widget _buildRoleField() {
    return DropdownButtonFormField<String>(
      value: _role,
      decoration: _fieldDecoration(
        hint: 'نوع الحساب',
        icon: LucideIcons.badgeCheck,
      ),
      items: const [
        DropdownMenuItem(value: 'CUSTOMER', child: Text('زبون')),
        DropdownMenuItem(value: 'DRIVER', child: Text('سائق توصيل')),
        DropdownMenuItem(value: 'RESTAURANT_OWNER', child: Text('صاحب مطعم')),
      ],
      onChanged: _isLoading
          ? null
          : (value) => setState(() => _role = value ?? 'CUSTOMER'),
    );
  }

  Widget _buildEmailField() {
    return TextFormField(
      key: const Key('wasel_email_field'),
      controller: _email,
      keyboardType: TextInputType.emailAddress,
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.start,
      textInputAction: TextInputAction.next,
      decoration: _fieldDecoration(
        hint: 'البريد الإلكتروني',
        icon: LucideIcons.mail,
      ),
      validator: (value) =>
          value == null || !value.contains('@') || !value.contains('.')
          ? 'أدخل بريداً إلكترونياً صحيحاً'
          : null,
    );
  }

  Widget _buildPasswordField() {
    return TextFormField(
      key: const Key('wasel_password_field'),
      controller: _password,
      obscureText: _obscure,
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.start,
      textInputAction: TextInputAction.done,
      onFieldSubmitted: (_) => _submit(),
      decoration: _fieldDecoration(
        hint: 'كلمة المرور',
        icon: LucideIcons.lock,
        suffix: IconButton(
          key: const Key('wasel_password_visibility'),
          onPressed: () => setState(() => _obscure = !_obscure),
          color: _emerald,
          tooltip: _obscure ? 'إظهار كلمة المرور' : 'إخفاء كلمة المرور',
          icon: Icon(
            _obscure ? LucideIcons.eye : LucideIcons.eyeOff,
            size: 19.r,
          ),
        ),
      ),
      validator: (value) => value == null || value.length < 8
          ? 'كلمة المرور 8 أحرف على الأقل'
          : null,
    );
  }

  Widget _buildError() {
    if (_error == null) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(12.r),
      decoration: BoxDecoration(
        color: const Color(0xFFFFEFEB),
        borderRadius: BorderRadius.circular(13.r),
        border: Border.all(color: const Color(0xFFF3C7BA)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            LucideIcons.alertCircle,
            color: const Color(0xFFB63C2A),
            size: 18.r,
          ),
          SizedBox(width: 8.w),
          Expanded(
            child: Text(
              _error!,
              style: TextStyle(
                color: const Color(0xFF9E3024),
                fontSize: 11.sp,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPrimaryButton() {
    final radius = BorderRadius.circular(16.r);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _isLoading ? null : _submit,
        borderRadius: radius,
        child: Ink(
          height: 50.h,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.centerRight,
              end: Alignment.centerLeft,
              colors: [Color(0xFFF56A2E), Color(0xFFE64A19)],
            ),
            borderRadius: radius,
            boxShadow: [
              BoxShadow(
                color: _orange.withOpacity(0.23),
                blurRadius: 15.r,
                offset: Offset(0, 7.h),
              ),
            ],
          ),
          child: Center(
            child: _isLoading
                ? SizedBox(
                    width: 21.r,
                    height: 21.r,
                    child: const CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    _isBootstrap
                        ? 'تهيئة المدير الأعلى'
                        : _isRegister
                        ? 'إنشاء الحساب'
                        : 'تسجيل الدخول',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildGuestButton() {
    return OutlinedButton(
      onPressed: _isLoading ? null : widget.onBrowseAsGuest,
      style: OutlinedButton.styleFrom(
        minimumSize: Size.fromHeight(48.h),
        backgroundColor: Colors.white,
        foregroundColor: _emerald,
        side: BorderSide(color: _emerald, width: 1.2.w),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16.r),
        ),
      ),
      child: Text(
        'تصفح كزائر',
        style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _buildAccountSwitch() {
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: _isLoading
            ? null
            : () => setState(() {
                if (_isBootstrap) {
                  _isBootstrap = false;
                  _isRegister = false;
                } else {
                  _isRegister = !_isRegister;
                }
                _error = null;
              }),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 5.h, horizontal: 8.w),
          child: RichText(
            textAlign: TextAlign.center,
            text: TextSpan(
              style: TextStyle(
                color: _muted,
                fontSize: 12.sp,
                fontWeight: FontWeight.w500,
              ),
              children: [
                TextSpan(
                  text: _isBootstrap
                      ? 'العودة إلى '
                      : _isRegister
                      ? 'لديك حساب؟ '
                      : 'ليس لديك حساب؟ ',
                ),
                TextSpan(
                  text: _isBootstrap
                      ? 'تسجيل الدخول'
                      : _isRegister
                      ? 'تسجيل الدخول'
                      : 'أنشئ حساباً',
                  style: const TextStyle(
                    color: _orange,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLocationFooter() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(LucideIcons.mapPin, color: _muted, size: 13.r),
        SizedBox(width: 5.w),
        Text(
          'دمشق • سوريا',
          style: TextStyle(
            color: _muted,
            fontSize: 11.sp,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Widget _buildAuthSheet() {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 520.w),
        child: Transform.translate(
          offset: Offset(0, -28.h),
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(24.w, 27.h, 24.w, 28.h),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28.r)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0F000000),
                  blurRadius: 24,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _isBootstrap
                        ? 'تهيئة أول مدير لواصل'
                        : _isRegister
                        ? 'أنشئ حسابك'
                        : 'أهلاً بعودتك',
                    style: TextStyle(
                      color: _emerald,
                      fontSize: 25.sp,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(height: 6.h),
                  Text(
                    _isBootstrap
                        ? 'سجّل بحسابك الموثّق وأدخل رمز التهيئة لمرة واحدة.'
                        : _isRegister
                        ? 'أدخل بياناتك للبدء باستخدام واصل'
                        : 'سجّل الدخول وتابع طلباتك بسهولة',
                    style: TextStyle(
                      color: _muted,
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  SizedBox(height: 22.h),
                  if (_isRegister) ...[
                    _buildNameField(),
                    SizedBox(height: 12.h),
                    _buildPhoneField(),
                    SizedBox(height: 12.h),
                    _buildRoleField(),
                    SizedBox(height: 12.h),
                    if (_role == 'RESTAURANT_OWNER') ...[
                      TextFormField(
                        controller: _restaurantName,
                        textInputAction: TextInputAction.next,
                        decoration: _fieldDecoration(
                          hint: 'اسم المطعم',
                          icon: LucideIcons.utensils,
                        ),
                        validator: (value) =>
                            _role == 'RESTAURANT_OWNER' &&
                                (value == null || value.trim().isEmpty)
                            ? 'اسم المطعم مطلوب'
                            : null,
                      ),
                      SizedBox(height: 12.h),
                      TextFormField(
                        controller: _restaurantAddress,
                        textInputAction: TextInputAction.next,
                        decoration: _fieldDecoration(
                          hint: 'عنوان المطعم في دمشق',
                          icon: LucideIcons.mapPin,
                        ),
                        validator: (value) =>
                            _role == 'RESTAURANT_OWNER' &&
                                (value == null || value.trim().isEmpty)
                            ? 'عنوان المطعم مطلوب'
                            : null,
                      ),
                      SizedBox(height: 12.h),
                    ],
                  ],
                  _buildEmailField(),
                  SizedBox(height: 12.h),
                  _buildPasswordField(),
                  if (_supabaseBackend && !_isBootstrap && !_isRegister) ...[
                    SizedBox(height: 12.h),
                    TextFormField(
                      controller: _inviteToken,
                      keyboardType: TextInputType.visiblePassword,
                      autocorrect: false,
                      enableSuggestions: false,
                      minLines: 1,
                      maxLines: 2,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.start,
                      decoration: _fieldDecoration(
                        hint: 'رمز دعوة ربط الحساب (اختياري)',
                        icon: LucideIcons.ticketCheck,
                      ),
                    ),
                    if (!_isRegister)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: _isLoading ? null : _sendPasswordReset,
                          child: const Text('نسيت كلمة المرور؟'),
                        ),
                      ),
                  ],
                  if (_notice != null) ...[
                    SizedBox(height: 8.h),
                    Text(
                      _notice!,
                      style: TextStyle(
                        color: _emerald,
                        fontSize: 11.sp,
                        height: 1.5,
                      ),
                    ),
                  ],
                  if (_isBootstrap) ...[
                    SizedBox(height: 12.h),
                    TextFormField(
                      controller: _bootstrapToken,
                      keyboardType: TextInputType.visiblePassword,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: _fieldDecoration(
                        hint: 'رمز تهيئة المدير (64 خانة)',
                        icon: LucideIcons.lock,
                      ),
                      validator: (value) =>
                          value == null || value.trim().length != 64
                          ? 'أدخل رمز التهيئة الكامل المكوّن من 64 خانة.'
                          : null,
                    ),
                    SizedBox(height: 8.h),
                    Text(
                      'هذه الخطوة مخصّصة لمالك المشروع مرة واحدة فقط، وتتطلب تأكيد البريد الإلكتروني أولاً.',
                      style: TextStyle(
                        color: _muted,
                        fontSize: 11.sp,
                        height: 1.5,
                      ),
                    ),
                  ],
                  if (_supabaseBackend && !_isRegister && !_isBootstrap) ...[
                    TextButton(
                      onPressed: _isLoading
                          ? null
                          : () => setState(() {
                              _isBootstrap = true;
                              _isRegister = false;
                              _error = null;
                            }),
                      child: const Text('تهيئة أول مدير للمنصة'),
                    ),
                  ],
                  if (_error != null) ...[
                    SizedBox(height: 13.h),
                    _buildError(),
                  ],
                  SizedBox(height: 19.h),
                  _buildPrimaryButton(),
                  SizedBox(height: 11.h),
                  _buildGuestButton(),
                  if (widget.onDemo != null) ...[
                    SizedBox(height: 9.h),
                    OutlinedButton.icon(
                      onPressed: _isLoading ? null : widget.onDemo,
                      icon: const Icon(Icons.play_circle_outline_rounded),
                      label: const Text('جرّب واصل بالكامل — وضع تجريبي'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: Size.fromHeight(48.h),
                        foregroundColor: _orange,
                        backgroundColor: const Color(0xFFFFF1EA),
                        side: const BorderSide(color: Color(0xFFF6C9B8)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16.r),
                        ),
                      ),
                    ),
                  ],
                  SizedBox(height: 12.h),
                  _buildAccountSwitch(),
                  SizedBox(height: 14.h),
                  _buildLocationFooter(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ScreenUtilInit(
      designSize: const Size(393, 852),
      minTextAdapt: true,
      splitScreenMode: true,
      builder: (context, child) {
        final screenHeight = MediaQuery.sizeOf(context).height;
        final heroHeight = (screenHeight * 0.42).clamp(300.h, 430.h).toDouble();

        return Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: _cream,
            body: SafeArea(
              top: false,
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [_buildHero(heroHeight), _buildAuthSheet()],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HeroFallback extends StatelessWidget {
  const _HeroFallback();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF263D32), Color(0xFF0E4D3B)],
        ),
      ),
      child: Center(
        child: Icon(
          LucideIcons.utensils,
          color: Colors.white.withOpacity(0.72),
          size: 44,
        ),
      ),
    );
  }
}
