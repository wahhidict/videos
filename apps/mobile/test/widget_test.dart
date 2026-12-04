import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wasel_mobile/main.dart';

void main() {
  testWidgets('renders the Arabic WASEL login screen', (tester) async {
    const storageChannel =
        MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(storageChannel, (call) async => null);
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(storageChannel, null);
    });

    await tester.pumpWidget(const WaselApp());
    await tester.pumpAndSettle();

    expect(find.text('واصل | WASEL'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsOneWidget);
    expect(find.text('تصفح كزائر'), findsOneWidget);
    expect(find.text('دمشق • سوريا'), findsOneWidget);
  });
}
