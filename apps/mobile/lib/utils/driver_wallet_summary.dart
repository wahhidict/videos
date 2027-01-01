class DriverWalletSummary {
  static double unpaidReceivablesTotal(dynamic receivables) {
    if (receivables is! List) return 0;
    return receivables.whereType<Map>().where((row) {
      return (row['status']?.toString() ?? 'UNPAID') == 'UNPAID';
    }).fold<double>(0, (total, row) {
      final amount = double.tryParse(row['amount_d']?.toString() ?? '');
      return total + (amount ?? 0);
    });
  }
}
