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
      backgroundColor: const Color(0xFFFFF9F3),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(22, 24, 22, 24),
                    decoration: BoxDecoration(
                      color: const Color(0xFF145C4C),
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: [
                        BoxShadow(
                            color: const Color(0xFF145C4C).withOpacity(.16),
                            blurRadius: 22,
                            offset: const Offset(0, 10)),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Container(
                            width: 66,
                            height: 66,
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(20)),
                            child: const WaselLogoMark(size: 56),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                              child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('واصل | WASEL',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w900)),
                              SizedBox(height: 4),
                              Text('توصيل بطعم مختلف',
                                  style: TextStyle(
                                      color: Colors.white70, fontSize: 10)),
                            ],
                          )),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 11, vertical: 7),
                            decoration: BoxDecoration(
                                color: Colors.white.withOpacity(.12),
                                borderRadius: BorderRadius.circular(30)),
                            child: const Text('واصل • سوريا',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700)),
                          ),
                        ]),
                        const SizedBox(height: 24),
                        const Text('الطعم اللي بتحبه،\nصار أقرب لبابك',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 27,
                                height: 1.25,
                                fontWeight: FontWeight.w900)),
                        const SizedBox(height: 8),
                        const Text('اطلب من مطاعمك المفضلة بكل سهولة',
                            style:
                                TextStyle(color: Colors.white70, fontSize: 12)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(26),
                      border: Border.all(color: const Color(0xFFEEE5DC)),
                      boxShadow: [
                        BoxShadow(
                            color: const Color(0xFF1F1C18).withOpacity(.035),
                            blurRadius: 18,
                            offset: const Offset(0, 6))
                      ],
                    ),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(_isRegister ? 'أنشئ حسابك' : 'أهلاً بعودتك',
                              style: const TextStyle(
                                  color: Color(0xFF1F1C18),
                                  fontSize: 22,
                                  fontWeight: FontWeight.w900)),
                          const SizedBox(height: 6),
                          Text(
                              _isRegister
                                  ? 'أدخل بياناتك للبدء باستخدام واصل'
                                  : 'سجّل الدخول وتابع طلباتك بسهولة',
                              style: const TextStyle(
                                  color: Color(0xFF827A72), fontSize: 11)),
                          const SizedBox(height: 20),
                          if (_isRegister) ...[
                            TextFormField(
                              controller: _fullName,
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                  labelText: 'الاسم الكامل',
                                  prefixIcon:
                                      Icon(Icons.person_outline_rounded)),
                              validator: (value) =>
                                  value == null || value.trim().isEmpty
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
                                  value == null || value.trim().isEmpty
                                      ? 'رقم الهاتف مطلوب'
                                      : null,
                            ),
                            const SizedBox(height: 12),
                            DropdownButtonFormField<String>(
                              value: _role,
                              decoration: const InputDecoration(
                                  labelText: 'نوع الحساب',
                                  prefixIcon: Icon(Icons.badge_outlined)),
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
                                prefixIcon:
                                    Icon(Icons.alternate_email_rounded)),
                            validator: (value) =>
                                value == null || !value.contains('@')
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
                                prefixIcon:
                                    const Icon(Icons.lock_outline_rounded),
                                suffixIcon: IconButton(
                                  onPressed: () =>
                                      setState(() => _obscure = !_obscure),
                                  icon: Icon(_obscure
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined),
                                )),
                            validator: (value) =>
                                value == null || value.length < 8
                                    ? 'كلمة المرور 8 أحرف على الأقل'
                                    : null,
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 14),
                            Container(
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(
                                  color: const Color(0xFFFFEEE7),
                                  borderRadius: BorderRadius.circular(12)),
                              child: Text(_error!,
                                  style: TextStyle(
                                      color: colors.error, fontSize: 11)),
                            ),
                          ],
                          const SizedBox(height: 18),
                          FilledButton(
                            onPressed: _isLoading ? null : _submit,
                            style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(54),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16))),
                            child: _isLoading
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: Colors.white))
                                : Text(
                                    _isRegister
                                        ? 'إنشاء الحساب'
                                        : 'تسجيل الدخول',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 14)),
                          ),
                          const SizedBox(height: 7),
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
                                    color: Color(0xFF145C4C),
                                    fontWeight: FontWeight.w800)),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.location_on_outlined,
                            color: Color(0xFF827A72), size: 14),
                        SizedBox(width: 4),
                        Text('دمشق • سوريا',
                            style: TextStyle(
                                color: Color(0xFF827A72), fontSize: 11)),
                      ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
