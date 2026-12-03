import 'package:flutter_test/flutter_test.dart';
import 'package:wasel_mobile/main.dart';

void main() {
  testWidgets('renders the Arabic WASEL login screen', (tester) async {
    await tester.pumpWidget(const WaselApp());
    // Wait for the secure-storage session restore before asserting the login screen.
    await tester.pumpAndSettle();

    expect(find.text('واصل | WASEL'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsOneWidget);
    expect(find.text('مدينة النبك • سوريا'), findsOneWidget);
  });
}
