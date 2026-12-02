import 'package:flutter/material.dart';

import '../api/wasel_api.dart';

class RestaurantMenuScreen extends StatefulWidget {
  const RestaurantMenuScreen(
      {super.key, required this.api, required this.restaurant});
  final WaselApi api;
  final Map<String, dynamic> restaurant;

  @override
  State<RestaurantMenuScreen> createState() => _RestaurantMenuScreenState();
}

class _RestaurantMenuScreenState extends State<RestaurantMenuScreen> {
  final Map<String, int> _quantities = {};
  final Map<String, Set<String>> _selectedOptions = {};
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _lat = TextEditingController();
  final _lng = TextEditingController();
  final _notes = TextEditingController();
  List<Map<String, dynamic>> _products = [];
  bool _loading = true;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadMenu();
  }

  @override
  void dispose() {
    _address.dispose();
    _phone.dispose();
    _lat.dispose();
    _lng.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _loadMenu() async {
    try {
      final result = await widget.api
          .getRestaurantMenu(widget.restaurant['id'].toString());
      if (!mounted) return;
      setState(() {
        _products = (result['products'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();
      });
    } on WaselApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر تحميل قائمة المطعم.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String get _foodTotal {
    var total = 0.0;
    for (final product in _products) {
      final productId = product['id']?.toString() ?? '';
      final quantity = _quantities[productId] ?? 0;
      final basePrice =
          double.tryParse(product['price']?.toString() ?? '') ?? 0;
      final selected = _selectedOptions[productId] ?? <String>{};
      final options = product['options'] as List? ?? const [];
      var extras = 0.0;
      for (final option in options.whereType<Map<String, dynamic>>()) {
        if (selected.contains(option['id']?.toString())) {
          extras +=
              double.tryParse(option['extra_price']?.toString() ?? '') ?? 0;
        }
      }
      total += quantity * (basePrice + extras);
    }
    return total.toStringAsFixed(2);
  }

  int get _itemCount =>
      _quantities.values.fold(0, (total, value) => total + value);

  Future<void> _checkout() async {
    if (_itemCount == 0) return;
    if (widget.restaurant['zone_id'] == null) {
      setState(() =>
          _error = 'هذا المطعم لم يُربط بمنطقة خدمة بعد. تواصل مع الإدارة.');
      return;
    }
    final form = GlobalKey<FormState>();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('عنوان التسليم'),
          content: SizedBox(
            width: 420,
            child: Form(
              key: form,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: _address,
                      decoration:
                          const InputDecoration(labelText: 'العنوان بالتفصيل'),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                              ? 'العنوان مطلوب'
                              : null,
                    ),
                    TextFormField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                          labelText: 'رقم الهاتف للتواصل'),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                              ? 'رقم الهاتف مطلوب'
                              : null,
                    ),
                    TextFormField(
                      controller: _lat,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true, signed: true),
                      decoration:
                          const InputDecoration(labelText: 'خط العرض Latitude'),
                      validator: (value) {
                        final number = double.tryParse(value ?? '');
                        return number == null || number < -90 || number > 90
                            ? 'أدخل خط عرض صحيحاً'
                            : null;
                      },
                    ),
                    TextFormField(
                      controller: _lng,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true, signed: true),
                      decoration: const InputDecoration(
                          labelText: 'خط الطول Longitude'),
                      validator: (value) {
                        final number = double.tryParse(value ?? '');
                        return number == null || number < -180 || number > 180
                            ? 'أدخل خط طول صحيحاً'
                            : null;
                      },
                    ),
                    TextFormField(
                      controller: _notes,
                      decoration: const InputDecoration(
                          labelText: 'ملاحظات للسائق (اختياري)'),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                        'أدخل إحداثيات موقع التسليم. سيتحقق الخادم من وقوع الموقع داخل منطقة الخدمة.'),
                    const SizedBox(height: 8),
                    Align(
                        alignment: Alignment.centerRight,
                        child: Text('قيمة الطعام: $_foodTotal')),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('رجوع')),
            FilledButton(
              onPressed: () {
                if (form.currentState?.validate() ?? false)
                  Navigator.pop(dialogContext, true);
              },
              child: const Text('تأكيد العنوان'),
            ),
          ],
        ),
      ),
    );
    if (accepted != true || !mounted) return;

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final items = _quantities.entries
          .where((entry) => entry.value > 0)
          .map((entry) => {
                'productId': entry.key,
                'quantity': entry.value,
                'selectedOptionIds':
                    (_selectedOptions[entry.key] ?? <String>{}).toList(),
                'itemNotes': '',
              })
          .toList();
      final order = await widget.api.createOrder(
        restaurantId: widget.restaurant['id'].toString(),
        zoneId: widget.restaurant['zone_id'].toString(),
        addressText: _address.text.trim(),
        lat: double.parse(_lat.text),
        lng: double.parse(_lng.text),
        phone: _phone.text.trim(),
        deliveryNotes: _notes.text.trim(),
        items: items,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('تم إرسال الطلب ' +
                (order['orderNumber']?.toString() ?? '') +
                ' إلى المطعم.')),
      );
      Navigator.pop(context, true);
    } on WaselApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted)
        setState(() => _error = 'تعذر إرسال الطلب. تحقق من البيانات والاتصال.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.restaurant['name_ar']?.toString() ?? 'المطعم';
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (_error != null)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.all(12),
                    padding: const EdgeInsets.all(12),
                    color: Theme.of(context).colorScheme.errorContainer,
                    child: Text(_error!),
                  ),
                Expanded(
                  child: _products.isEmpty
                      ? const Center(
                          child: Text('لا توجد أصناف في القائمة حالياً.'))
                      : ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: _products.length,
                          itemBuilder: (context, index) {
                            final product = _products[index];
                            final id = product['id'].toString();
                            final available = product['is_available'] == true;
                            final quantity = _quantities[id] ?? 0;
                            return Card(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Row(
                                  children: [
                                    const CircleAvatar(
                                        child: Icon(Icons.restaurant_menu)),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                              product['name_ar']?.toString() ??
                                                  'صنف',
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.bold)),
                                          if ((product['description_ar']
                                                      ?.toString() ??
                                                  '')
                                              .isNotEmpty)
                                            Text(product['description_ar']
                                                .toString()),
                                          Text('السعر الأساسي: ' +
                                              (product['price']?.toString() ??
                                                  '—')),
                                          if (!available)
                                            const Text('غير متوفر',
                                                style: TextStyle(
                                                    color: Colors.red)),
                                          ...((product['options'] as List? ??
                                                  const [])
                                              .whereType<Map<String, dynamic>>()
                                              .map((option) {
                                            final selected =
                                                _selectedOptions[id]?.contains(
                                                        option['id']
                                                            ?.toString()) ??
                                                    false;
                                            return CheckboxListTile(
                                              dense: true,
                                              contentPadding: EdgeInsets.zero,
                                              value: selected,
                                              onChanged: !available
                                                  ? null
                                                  : (checked) {
                                                      setState(() {
                                                        final current = Set<
                                                                String>.from(
                                                            _selectedOptions[
                                                                    id] ??
                                                                <String>{});
                                                        final optionId =
                                                            option['id']
                                                                .toString();
                                                        if (checked == true) {
                                                          current.add(optionId);
                                                        } else {
                                                          current
                                                              .remove(optionId);
                                                        }
                                                        _selectedOptions[id] =
                                                            current;
                                                      });
                                                    },
                                              title: Text(
                                                  option['option_name_ar']
                                                          ?.toString() ??
                                                      'خيار'),
                                              subtitle: Text('إضافة: ' +
                                                  (option['extra_price']
                                                          ?.toString() ??
                                                      '0.00')),
                                            );
                                          })),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      onPressed: !available || quantity == 0
                                          ? null
                                          : () => setState(() =>
                                              _quantities[id] = quantity - 1),
                                      icon: const Icon(
                                          Icons.remove_circle_outline),
                                    ),
                                    Text(quantity.toString()),
                                    IconButton(
                                      onPressed: !available
                                          ? null
                                          : () => setState(() =>
                                              _quantities[id] = quantity + 1),
                                      icon:
                                          const Icon(Icons.add_circle_outline),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
                SafeArea(
                  top: false,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    child: FilledButton.icon(
                      onPressed:
                          _itemCount == 0 || _submitting ? null : _checkout,
                      icon: _submitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.shopping_bag_outlined),
                      label: Text(_submitting
                          ? 'جارٍ إرسال الطلب...'
                          : 'إتمام الطلب • $_itemCount أصناف • $_foodTotal'),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
