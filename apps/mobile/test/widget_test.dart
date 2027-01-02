import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wasel_mobile/main.dart';

void _noop() {}

void main() {
  testWidgets('admin entry is web-only and exposes the administration URL', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: AdminWebOnlyScreen(onLogout: _noop)),
    );
    expect(find.text('لوحة الإدارة متاحة عبر الويب فقط'), findsOneWidget);
    expect(find.text('https://videos-dh7.pages.dev'), findsOneWidget);
  });

  testWidgets('renders the Arabic WASEL login screen', (tester) async {
    const storageChannel = MethodChannel(
      'plugins.it_nomads.com/flutter_secure_storage',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(storageChannel, (call) async => null);
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(storageChannel, null);
    });

    await tester.pumpWidget(const WaselApp());
    await tester.pumpAndSettle();

    expect(find.text('واصل | WASEL'), findsOneWidget);
    expect(find.text('أهلاً بعودتك'), findsOneWidget);
    expect(find.text('سجّل الدخول وتابع طلباتك بسهولة'), findsOneWidget);
    expect(find.text('البريد الإلكتروني'), findsOneWidget);
    expect(find.text('كلمة المرور'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsOneWidget);
    expect(find.text('تصفح كزائر'), findsOneWidget);
    expect(find.text('دمشق • سوريا'), findsOneWidget);

    final passwordEditor = tester.widget<EditableText>(
      find.descendant(
        of: find.byKey(const Key('wasel_password_field')),
        matching: find.byType(EditableText),
      ),
    );
    expect(passwordEditor.obscureText, isTrue);

    await tester.tap(find.byKey(const Key('wasel_password_visibility')));
    await tester.pumpAndSettle();

    final visiblePasswordEditor = tester.widget<EditableText>(
      find.descendant(
        of: find.byKey(const Key('wasel_password_field')),
        matching: find.byType(EditableText),
      ),
    );
    expect(visiblePasswordEditor.obscureText, isFalse);
  });
}


