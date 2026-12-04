import 'package:flutter/material.dart';

import '../api/wasel_api.dart';
import '../widgets/wasel_logo.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    required this.api,
    required this.onAuthenticated,
    required this.onBrowseAsGuest,
  });

  final WaselApi api;
  final ValueChanged<AuthSession> onAuthenticated;
  final VoidCallback onBrowseAsGuest;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _fullName = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  bool _isRegister = false;
  bool _isLoading = false;
  bool _obscure = true;
  String _role = 'CUSTOMER';
  String? _error;

  @override
  void dispose() {
    _fullName.dispose();
    _phone.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final session = _isRegister
          ? await widget.api.register(
              fullName: _fullName.text,
              email: _email.text,
              phone: _phone.text,
              password: _password.text,
              role: _role,
            )
          : await widget.api.login(_email.text, _password.text);
      if (!mounted) return;
      widget.onAuthenticated(session);
    } on WaselApiException catch (error) {
      if (mounted) setState(() => _error = _friendlyError(error));
    } catch (_) {
      if (mounted)
        setState(
            () => _error = 'تعذر الاتصال بالخادم. تحقق من عنوان API والشبكة.');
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

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const cream = Color(0xFFFFF9F3);
    const pine = Color(0xFF145C4C);
    const orange = Color(0xFFF1592A);
    const line = Color(0xFFD8E5DE);

    InputDecoration fieldDecoration({
      required String hint,
      required IconData icon,
      Widget? suffix,
    }) {
      return InputDecoration(
        hintText: hint,
        prefixIcon: Icon(icon, color: pine, size: 21),
        suffixIcon: suffix,
        filled: true,
        fillColor: Colors.white,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        hintStyle: const TextStyle(color: Color(0xFF827A72), fontSize: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: line, width: 1.1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: pine, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.error),
        ),
      );
    }

    return Scaffold(
      backgroundColor: cream,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(26, 24, 26, 30),
                decoration: const BoxDecoration(
                  color: pine,
                  borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(32),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const WaselLogoMark(size: 78),
                    const SizedBox(height: 12),
                    const Text(
                      'واصل | WASEL',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 25,
                        fontWeight: FontWeight.w800,
                        letterSpacing: .2,
                      ),
                    ),
                    const SizedBox(height: 9),
                    const Text(
                      'الطعم اللي بتحبه، صار أقرب لبابك',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 27, 24, 28),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            _isRegister ? 'أنشئ حسابك' : 'أهلاً بعودتك',
                            style: const TextStyle(
                              color: pine,
                              fontSize: 27,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _isRegister
                                ? 'أدخل بياناتك للبدء باستخدام واصل'
                                : 'سجّل الدخول وتابع طلباتك بسهولة',
                            style: const TextStyle(
                              color: Color(0xFF827A72),
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 22),
                          if (_isRegister) ...[
                            TextFormField(
                              controller: _fullName,
                              textInputAction: TextInputAction.next,
                              decoration: fieldDecoration(
                                hint: 'الاسم الكامل',
                                icon: Icons.person_outline_rounded,
                              ),
                              validator: (value) =>
                                  value == null || value.trim().isEmpty
                                      ? 'الاسم مطلوب'
                                      : null,
                            ),
                            const SizedBox(height: 13),
                            TextFormField(
                              controller: _phone,
                              keyboardType: TextInputType.phone,
                              textInputAction: TextInputAction.next,
                              decoration: fieldDecoration(
                                hint: 'رقم الهاتف',
                                icon: Icons.phone_outlined,
                              ),
                              validator: (value) =>
                                  value == null || value.trim().isEmpty
                                      ? 'رقم الهاتف مطلوب'
                                      : null,
                            ),
                            const SizedBox(height: 13),
                            DropdownButtonFormField<String>(
                              value: _role,
                              decoration: fieldDecoration(
                                hint: 'نوع الحساب',
                                icon: Icons.badge_outlined,
                              ),
                              items: const [
                                DropdownMenuItem(
                                    value: 'CUSTOMER', child: Text('زبون')),
                                DropdownMenuItem(
                                    value: 'DRIVER', child: Text('سائق توصيل')),
                                DropdownMenuItem(
                                    value: 'RESTAURANT_OWNER',
                                    child: Text('صاحب مطعم')),
                              ],
                              onChanged: (value) =>
                                  setState(() => _role = value ?? 'CUSTOMER'),
                            ),
                            const SizedBox(height: 13),
                          ],
                          TextFormField(
                            controller: _email,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            decoration: fieldDecoration(
                              hint: 'البريد الإلكتروني',
                              icon: Icons.alternate_email_rounded,
                            ),
                            validator: (value) =>
                                value == null || !value.contains('@')
                                    ? 'أدخل بريداً إلكترونياً صحيحاً'
                                    : null,
                          ),
                          const SizedBox(height: 13),
                          TextFormField(
                            controller: _password,
                            obscureText: _obscure,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _submit(),
                            decoration: fieldDecoration(
                              hint: 'كلمة المرور',
                              icon: Icons.lock_outline_rounded,
                              suffix: IconButton(
                                onPressed: () =>
                                    setState(() => _obscure = !_obscure),
                                color: pine,
                                icon: Icon(
                                  _obscure
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                              ),
                            ),
                            validator: (value) =>
                                value == null || value.length < 8
                                    ? 'كلمة المرور 8 أحرف على الأقل'
                                    : null,
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 14),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFEEE7),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                _error!,
                                style: TextStyle(
                                  color: colors.error,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: _isLoading ? null : _submit,
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(54),
                              backgroundColor: orange,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(15),
                              ),
                            ),
                            child: _isLoading
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Text(
                                    _isRegister
                                        ? 'إنشاء الحساب'
                                        : 'تسجيل الدخول',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed:
                                _isLoading ? null : widget.onBrowseAsGuest,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(54),
                              foregroundColor: pine,
                              side: const BorderSide(color: pine, width: 1.2),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(15),
                              ),
                            ),
                            child: const Text(
                              'تصفح كزائر',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(height: 13),
                          TextButton(
                            onPressed: _isLoading
                                ? null
                                : () => setState(() {
                                      _isRegister = !_isRegister;
                                      _error = null;
                                    }),
                            child: Text(
                              _isRegister
                                  ? 'لديك حساب؟ سجّل الدخول'
                                  : 'ليس لديك حساب؟ أنشئ حساباً',
                              style: const TextStyle(
                                color: pine,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.location_on_outlined,
                                color: Color(0xFF827A72),
                                size: 14,
                              ),
                              SizedBox(width: 4),
                              Text(
                                'دمشق • سوريا',
                                style: TextStyle(
                                  color: Color(0xFF827A72),
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
