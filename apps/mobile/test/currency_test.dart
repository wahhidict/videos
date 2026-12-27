import 'package:flutter_test/flutter_test.dart';
import 'package:wasel_mobile/utils/currency.dart';

void main() {
  test('formats whole Syrian pound amounts with grouping', () {
    expect(formatSyp(125000), '125,000 ل.س');
  });

  test('keeps meaningful fractional amounts and removes trailing zeroes', () {
    expect(formatSyp('125000.50'), '125,000.5 ل.س');
    expect(formatSyp('125000.00'), '125,000 ل.س');
  });

  test('returns a placeholder for missing or invalid values', () {
    expect(formatSyp(null), '—');
    expect(formatSyp('not-a-number'), '—');
  });
}
