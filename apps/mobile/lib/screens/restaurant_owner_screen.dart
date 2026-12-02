import 'package:flutter/material.dart';

import '../api/wasel_api.dart';

class RestaurantOwnerScreen extends StatefulWidget {
  const RestaurantOwnerScreen({super.key, required this.api});
  final WaselApi api;

  @override
  State<RestaurantOwnerScreen> createState() => _RestaurantOwnerScreenState();
}

class _RestaurantOwnerScreenState extends State<RestaurantOwnerScreen> {
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _address = TextEditingController();
  final _lat = TextEditingController();
  final _lng = TextEditingController();
  final _minimum = TextEditingController();
  final _fee = TextEditingController();
  List<Map<String, dynamic>> _zones = [];
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _products = [];
  Map<String, dynamic>? _restaurant;
  String? _zoneId;
  String _feePayer = 'CUSTOMER';
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _address.dispose();
    _lat.dispose();
    _lng.dispose();
    _minimum.dispose();
    _fee.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final restaurant = await widget.api.getMyRestaurant();
      final zones = await widget.api.listServiceZones();
      List<Map<String, dynamic>> categories = [];
      List<Map<String, dynamic>> products = [];
      if (restaurant != null && restaurant['status'] == 'ACTIVE') {
        final menu = await widget.api
            .getRestaurantManageMenu(restaurant['id'].toString());
        categories = (menu['categories'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();
        products = (menu['products'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();
      }
      if (!mounted) return;
      setState(() {
        _restaurant = restaurant;
        _zones = zones;
        _categories = categories;
        _products = products;
        _zoneId ??= zones.isNotEmpty ? zones.first['id'].toString() : null;
      });
    } on WaselApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر تحميل بيانات المطعم.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _submitApplication() async {
    if (_zoneId == null ||
        _name.text.trim().isEmpty ||
        _address.text.trim().isEmpty ||
        double.tryParse(_lat.text) == null ||
        double.tryParse(_lng.text) == null ||
        double.tryParse(_minimum.text) == null ||
        double.tryParse(_fee.text) == null) {
      setState(() => _error = 'أكمل جميع الحقول بقيم صحيحة وحدد منطقة الخدمة.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.api.submitRestaurantApplication(
        zoneId: _zoneId!,
        nameAr: _name.text.trim(),
        descriptionAr: _description.text.trim(),
        addressText: _address.text.trim(),
        lat: double.parse(_lat.text),
        lng: double.parse(_lng.text),
        minOrderAmount: _minimum.text.trim(),
        deliveryFee: _fee.text.trim(),
        deliveryFeePaidBy: _feePayer,
      );
      await _load();
    } on WaselApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addCategory() async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة قسم'),
          content: TextField(
              controller: controller,
              decoration: const InputDecoration(labelText: 'اسم القسم')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('إلغاء')),
            FilledButton(
                onPressed: () =>
                    Navigator.pop(context, controller.text.trim().isNotEmpty),
                child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (ok == true && _restaurant != null) {
      try {
        await widget.api.createRestaurantCategory(
          restaurantId: _restaurant!['id'].toString(),
          nameAr: controller.text.trim(),
          sortOrder: _categories.length,
        );
        await _load();
      } on WaselApiException catch (error) {
        if (mounted) setState(() => _error = error.message);
      }
    }
    controller.dispose();
  }

  Future<void> _addProductOption(Map<String, dynamic> product) async {
    final name = TextEditingController();
    final price = TextEditingController(text: '0.00');
    final form = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(
              'إضافة خيار إلى ' + (product['name_ar']?.toString() ?? 'الصنف')),
          content: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'اسم الخيار'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'اسم الخيار مطلوب'
                      : null,
                ),
                TextFormField(
                  controller: price,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'السعر الإضافي'),
                  validator: (value) {
                    final amount = double.tryParse(value ?? '');
                    return amount == null || amount < 0
                        ? 'أدخل مبلغاً صحيحاً'
                        : null;
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                if (form.currentState?.validate() ?? false)
                  Navigator.pop(dialogContext, true);
              },
              child: const Text('إضافة الخيار'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && _restaurant != null) {
      try {
        await widget.api.createRestaurantProductOption(
          restaurantId: _restaurant!['id'].toString(),
          productId: product['id'].toString(),
          optionNameAr: name.text.trim(),
          extraPrice: price.text.trim(),
        );
        await _load();
      } on WaselApiException catch (error) {
        if (mounted) setState(() => _error = error.message);
      }
    }
    name.dispose();
    price.dispose();
  }

  Future<void> _addProduct() async {
    if (_categories.isEmpty) {
      setState(() => _error = 'أضف قسماً قبل إضافة الأصناف.');
      return;
    }
    final name = TextEditingController();
    final description = TextEditingController();
    final price = TextEditingController();
    var categoryId = _categories.first['id'].toString();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, updateDialog) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('إضافة صنف'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                      controller: name,
                      decoration:
                          const InputDecoration(labelText: 'اسم الصنف')),
                  TextField(
                      controller: description,
                      decoration: const InputDecoration(labelText: 'الوصف')),
                  TextField(
                      controller: price,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'السعر')),
                  DropdownButton<String>(
                    isExpanded: true,
                    value: categoryId,
                    items: _categories
                        .map((category) => DropdownMenuItem(
                              value: category['id'].toString(),
                              child: Text(category['name_ar'].toString()),
                            ))
                        .toList(),
                    onChanged: (value) =>
                        updateDialog(() => categoryId = value ?? categoryId),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('إلغاء')),
              FilledButton(
                  onPressed: () {
                    final amount = double.tryParse(price.text);
                    if (name.text.trim().isNotEmpty &&
                        amount != null &&
                        amount > 0) {
                      Navigator.pop(dialogContext, true);
                    }
                  },
                  child: const Text('إضافة')),
            ],
          ),
        ),
      ),
    );
    if (ok == true && _restaurant != null) {
      try {
        await widget.api.createRestaurantProduct(
          restaurantId: _restaurant!['id'].toString(),
          categoryId: categoryId,
          nameAr: name.text.trim(),
          descriptionAr: description.text.trim(),
          price: double.parse(price.text),
        );
        await _load();
      } on WaselApiException catch (error) {
        if (mounted) setState(() => _error = error.message);
      }
    }
    name.dispose();
    description.dispose();
    price.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final restaurant = _restaurant;
    return Scaffold(
      appBar: AppBar(title: const Text('بوابة المطعم')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null)
                  Card(
                    color: Theme.of(context).colorScheme.errorContainer,
                    child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(_error!)),
                  ),
                if (restaurant == null) ...[
                  Text('طلب الانضمام إلى واصل',
                      style: Theme.of(context).textTheme.titleLarge),
                  const Text(
                      'أدخل بيانات المطعم. سيبقى الطلب قيد المراجعة ولن يظهر للزبائن قبل موافقة الإدارة.'),
                  const SizedBox(height: 12),
                  TextField(
                      controller: _name,
                      decoration:
                          const InputDecoration(labelText: 'اسم المطعم')),
                  TextField(
                      controller: _description,
                      decoration:
                          const InputDecoration(labelText: 'وصف المطعم')),
                  TextField(
                      controller: _address,
                      decoration:
                          const InputDecoration(labelText: 'عنوان المطعم')),
                  if (_zones.isNotEmpty)
                    DropdownButtonFormField<String>(
                      initialValue: _zoneId,
                      decoration:
                          const InputDecoration(labelText: 'منطقة الخدمة'),
                      items: _zones
                          .map((zone) => DropdownMenuItem(
                                value: zone['id'].toString(),
                                child: Text(zone['city_name'].toString() +
                                    ' — ' +
                                    zone['name_ar'].toString()),
                              ))
                          .toList(),
                      onChanged: (value) => setState(() => _zoneId = value),
                    )
                  else
                    const Text('لا توجد منطقة خدمة نشطة مضبوطة حالياً.'),
                  TextField(
                      controller: _lat,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true, signed: true),
                      decoration: const InputDecoration(
                          labelText: 'خط العرض Latitude')),
                  TextField(
                      controller: _lng,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true, signed: true),
                      decoration: const InputDecoration(
                          labelText: 'خط الطول Longitude')),
                  TextField(
                      controller: _minimum,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText: 'الحد الأدنى للطلب')),
                  TextField(
                      controller: _fee,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration:
                          const InputDecoration(labelText: 'أجرة التوصيل')),
                  DropdownButtonFormField<String>(
                    initialValue: _feePayer,
                    decoration: const InputDecoration(
                        labelText: 'من يتحمل أجرة التوصيل؟'),
                    items: const [
                      DropdownMenuItem(
                          value: 'CUSTOMER', child: Text('الزبون')),
                      DropdownMenuItem(
                          value: 'RESTAURANT',
                          child: Text('المطعم — توصيل مجاني للزبون')),
                    ],
                    onChanged: (value) =>
                        setState(() => _feePayer = value ?? 'CUSTOMER'),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed:
                        _saving || _zones.isEmpty ? null : _submitApplication,
                    child: Text(
                        _saving ? 'جارٍ إرسال الطلب...' : 'إرسال طلب الانضمام'),
                  ),
                ] else if (restaurant['status'] == 'PENDING_REVIEW') ...[
                  const Icon(Icons.hourglass_top, size: 56),
                  Text('طلب المطعم قيد المراجعة',
                      style: Theme.of(context).textTheme.titleLarge),
                  Text('المطعم: ' + (restaurant['name_ar']?.toString() ?? '')),
                  const Text('لن يظهر المطعم للزبائن قبل اعتماد الإدارة.'),
                ] else if (restaurant['status'] == 'SUSPENDED') ...[
                  Text('حساب المطعم موقوف حالياً.',
                      style: Theme.of(context).textTheme.titleLarge),
                  const Text(
                      'راجع الإدارة لمعرفة سبب الإيقاف وإجراءات المعالجة.'),
                ] else ...[
                  Text(restaurant['name_ar']?.toString() ?? 'المطعم',
                      style: Theme.of(context).textTheme.titleLarge),
                  Text('المنطقة: ' +
                      (restaurant['zone_name_ar']?.toString() ?? '')),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.icon(
                          onPressed: _addCategory,
                          icon: const Icon(Icons.create_new_folder_outlined),
                          label: const Text('إضافة قسم')),
                      OutlinedButton.icon(
                          onPressed: _addProduct,
                          icon: const Icon(Icons.add_box_outlined),
                          label: const Text('إضافة صنف')),
                    ],
                  ),
                  Text('الأقسام (' + _categories.length.toString() + ')',
                      style: Theme.of(context).textTheme.titleMedium),
                  ..._categories.map((category) => ListTile(
                        dense: true,
                        leading: const Icon(Icons.folder_outlined),
                        title: Text(category['name_ar']?.toString() ?? ''),
                      )),
                  Text('الأصناف (' + _products.length.toString() + ')',
                      style: Theme.of(context).textTheme.titleMedium),
                  ..._products.map((product) => ListTile(
                        dense: true,
                        leading: const Icon(Icons.restaurant_menu),
                        title: Text(product['name_ar']?.toString() ?? ''),
                        subtitle: Text(
                          (product['price']?.toString() ?? '') +
                              ' — ' +
                              ((product['options'] as List? ?? const []).length)
                                  .toString() +
                              ' إضافات',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'إضافة خيار',
                              onPressed: () => _addProductOption(product),
                              icon: const Icon(Icons.add_circle_outline),
                            ),
                            Switch(
                              value: product['is_available'] == true,
                              onChanged: (value) async {
                                try {
                                  await widget.api
                                      .setRestaurantProductAvailability(
                                    restaurantId: restaurant['id'].toString(),
                                    productId: product['id'].toString(),
                                    isAvailable: value,
                                  );
                                  await _load();
                                } on WaselApiException catch (error) {
                                  if (mounted)
                                    setState(() => _error = error.message);
                                }
                              },
                            ),
                          ],
                        ),
                      )),
                ],
              ],
            ),
    );
  }
}
