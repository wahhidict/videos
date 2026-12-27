import 'package:flutter_test/flutter_test.dart';
import 'package:wasel_mobile/api/wasel_api.dart';

void main() {
  test('AuthSession parses roles and tokens from the API response', () {
    final session = AuthSession.fromJson({
      'accessToken': 'access',
      'refreshToken': 'refresh',
      'userId': 'user-1',
      'email': 'driver@example.com',
      'roles': ['DRIVER'],
    });

    expect(session.accessToken, 'access');
    expect(session.refreshToken, 'refresh');
    expect(session.userId, 'user-1');
    expect(session.email, 'driver@example.com');
    expect(session.roles, ['DRIVER']);
  });
}
