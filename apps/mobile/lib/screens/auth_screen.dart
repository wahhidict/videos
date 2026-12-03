import 'package:flutter/material.dart';

import '../api/wasel_api.dart';
import '../widgets/wasel_logo.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    required this.api,
    required this.onAuthenticated,
  });

  final WaselApi api;
  final ValueChanged<AuthSession> onAuthenticated;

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
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      height: 76,
                      width: 76,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFE9DF),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: const WaselLogoMark(size: 60),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      'واصل | WASEL',
                      style: Theme.of(context)
                          .textTheme
                          .headlineMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'طلبات مطاعمك… أقرب وأسهل',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(color: colors.secondary),
                    ),
                    const SizedBox(height: 30),
                    Text(
                      _isRegister ? 'إنشاء حساب جديد' : 'أهلاً بعودتك',
                      style: Theme.of(context)
                          .textTheme
                          .headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 18),
                    if (_isRegister) ...[
                      TextFormField(
                        controller: _fullName,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                            labelText: 'الاسم الكامل',
                            prefixIcon: Icon(Icons.person_outline)),
                        validator: (value) =>
                            (value == null || value.trim().isEmpty)
                                ? 'الاسم مطلوب'
                                : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                            labelText: 'رقم الهاتف',
                            prefixIcon: Icon(Icons.phone_outlined)),
                        validator: (value) =>
                            (value == null || value.trim().isEmpty)
                                ? 'رقم الهاتف مطلوب'
                                : null,
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value: _role,
                        decoration:
                            const InputDecoration(labelText: 'نوع الحساب'),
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
                      const SizedBox(height: 12),
                    ],
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                          labelText: 'البريد الإلكتروني',
                          prefixIcon: Icon(Icons.email_outlined)),
                      validator: (value) =>
                          (value == null || !value.contains('@'))
                              ? 'أدخل بريداً إلكترونياً صحيحاً'
                              : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _password,
                      obscureText: _obscure,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: 'كلمة المرور',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          onPressed: () => setState(() => _obscure = !_obscure),
                          icon: Icon(_obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined),
                        ),
                      ),
                      validator: (value) => (value == null || value.length < 8)
                          ? 'كلمة المرور 8 أحرف على الأقل'
                          : null,
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Text(_error!, style: TextStyle(color: colors.error)),
                    ],
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: _isLoading ? null : _submit,
                      style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16)),
                      child: _isLoading
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(_isRegister ? 'إنشاء الحساب' : 'تسجيل الدخول'),
                    ),
                    TextButton(
                      onPressed: _isLoading
                          ? null
                          : () => setState(() {
                                _isRegister = !_isRegister;
                                _error = null;
                              }),
                      child: Text(_isRegister
                          ? 'لديك حساب؟ تسجيل الدخول'
                          : 'ليس لديك حساب؟ أنشئ حساباً'),
                    ),
                    const SizedBox(height: 26),
                    const Text('مدينة النبك • سوريا',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Color(0xFF77716B))),
                    const SizedBox(height: 8),
                    const Text(
                      'يلزم تشغيل الخادم وإعداده للوصول الفعلي.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFF77716B), fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
