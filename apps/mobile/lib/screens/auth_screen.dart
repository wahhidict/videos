import 'package:flutter/material.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _isRegister = false;
  bool _obscure = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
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
                      height: 76, width: 76, alignment: Alignment.center,
                      decoration: BoxDecoration(color: colors.primary, borderRadius: BorderRadius.circular(24)),
                      child: const Icon(Icons.delivery_dining_rounded, color: Colors.white, size: 42),
                    ),
                    const SizedBox(height: 22),
                    Text('واصل | WASEL', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Text('طلبات مطاعمك… أقرب وأسهل', style: Theme.of(context).textTheme.titleMedium?.copyWith(color: colors.secondary)),
                    const SizedBox(height: 30),
                    Text(_isRegister ? 'إنشاء حساب' : 'أهلاً بعودتك', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 18),
                    TextFormField(
                      controller: _email, keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'البريد الإلكتروني', prefixIcon: Icon(Icons.email_outlined)),
                      validator: (v) => (v == null || !v.contains('@')) ? 'أدخل بريداً إلكترونياً صحيحاً' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _password, obscureText: _obscure,
                      decoration: InputDecoration(labelText: 'كلمة المرور', prefixIcon: const Icon(Icons.lock_outline), suffixIcon: IconButton(onPressed: () => setState(() => _obscure = !_obscure), icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined))),
                      validator: (v) => (v == null || v.length < 8) ? 'كلمة المرور 8 أحرف على الأقل' : null,
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: () {
                        if (_formKey.currentState?.validate() ?? false) {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('واجهة الدخول جاهزة؛ ربط API قيد التنفيذ.')));
                        }
                      },
                      style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                      child: Text(_isRegister ? 'متابعة إنشاء الحساب' : 'تسجيل الدخول'),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _isRegister = !_isRegister),
                      child: Text(_isRegister ? 'لديك حساب؟ تسجيل الدخول' : 'ليس لديك حساب؟ أنشئ حساباً'),
                    ),
                    const SizedBox(height: 26),
                    const Text('مدينة النبك • سوريا', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF77716B))),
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
