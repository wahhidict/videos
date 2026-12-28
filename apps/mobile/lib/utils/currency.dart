String formatSyp(dynamic value, {bool withSymbol = true}) {
  final raw = value?.toString().trim().replaceAll(',', '') ?? '';
  final amount = num.tryParse(raw);
  if (amount == null) return '—';

  final negative = amount < 0;
  final fixed = amount.abs().toStringAsFixed(2).split('.');
  final integer = fixed.first.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  final fraction = fixed[1].replaceFirst(RegExp(r'0+$'), '');
  final number =
      '${negative ? '-' : ''}$integer'
      '${fraction.isEmpty ? '' : '.$fraction'}';
  return withSymbol ? '$number ل.س' : number;
}
