import 'package:flutter_test/flutter_test.dart';
import 'package:wasel_mobile/utils/currency.dart';
import 'package:wasel_mobile/utils/driver_wallet_summary.dart';

void main() {
  test('sums only unpaid driver receivables and displays currency', () {
    final total = DriverWalletSummary.unpaidReceivablesTotal([
      {'status': 'UNPAID', 'amount_d': '12500'},
      {'status': 'PAID', 'amount_d': '8000'},
      {'status': 'UNPAID', 'amount_d': 2500.5},
      {'status': 'UNPAID', 'amount_d': null},
    ]);

    expect(total, 15000.5);
    expect(formatSyp(total), '15,000.5 ل.س');
  });

  test('handles null or malformed receivables safely', () {
    expect(DriverWalletSummary.unpaidReceivablesTotal(null), 0);
    expect(DriverWalletSummary.unpaidReceivablesTotal('bad-data'), 0);
  });
}
