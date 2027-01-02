import 'package:flutter_test/flutter_test.dart';
import 'package:wasel_mobile/api/wasel_api.dart';

void main() {
  group('AuthSession null safety', () {
    test('rejects missing access token with a domain exception', () {
      expect(
        () => AuthSession.fromJson({
          'refreshToken': 'refresh',
          'userId': 'user-id',
          'email': 'user@example.com',
          'roles': ['CUSTOMER'],
        }),
        throwsA(isA<WaselApiException>()),
      );
    });

    test('rejects null and non-string required fields without TypeError', () {
      expect(
        () => AuthSession.fromJson({
          'accessToken': null,
          'refreshToken': 7,
          'userId': 'user-id',
          'email': 'user@example.com',
        }),
        throwsA(isA<WaselApiException>()),
      );
    });

    test('ignores malformed optional roles while preserving valid session', () {
      final session = AuthSession.fromJson({
        'accessToken': 'access',
        'refreshToken': 'refresh',
        'userId': 'user-id',
        'email': 'user@example.com',
        'roles': ['CUSTOMER', null, 9, 'DRIVER'],
      });
      expect(session.roles, ['CUSTOMER', 'DRIVER']);
    });
  });
}
