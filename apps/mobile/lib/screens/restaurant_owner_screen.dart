import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';

import '../api/wasel_api.dart';
import '../widgets/wasel_location_picker.dart';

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
  final _minimum = TextEditingController();
  final _fee = TextEditingController();
  final _opensAt = TextEditingController(text: '09:00');
  final _closesAt = TextEditingController(text: '23:00');
  bool _temporarilyClosed = false;
  List<Map<String, dynamic>> _zones = [];
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _products = [];
  Map<String, dynamic>? _restaurant;
  String? _zoneId;
  double? _restaurantLat;
  double? _restaurantLng;
  String _feePayer = 'CUSTOMER';
  bool _loading = true;
  bool _saving = false;
  String? _error;

  Map<String, dynamic>? get _selectedZone {
    for (final zone in _zones) {
      if (zone['id'].toString() == _zoneId) return zone;
    }
    return null;
  }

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
    _minimum.dispose();
    _fee.dispose();
    _opensAt.dispose();
    _closesAt.dispose();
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
        _temporarilyClosed = restaurant?['is_temporarily_closed'] == true;
        final hours = restaurant?['working_hours_json'];
        if (hours is Map) {
          _opensAt.text = hours['open']?.toString() ?? '09:00';
          _closesAt.text = hours['close']?.toString() ?? '23:00';
        }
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

  Future<void> _saveAvailability() async {
    final timePattern = RegExp(r'^([01]\d|2[0-3]):[0-5]\d
    if (_restaurantLat == null ||
        _restaurantLng == null ||
        _zoneId == null ||
        _name.text.trim().isEmpty ||
        _address.text.trim().isEmpty ||
        double.tryParse(_minimum.text) == null ||
        double.tryParse(_fee.text) == null) {
      setState(() =>
          _error = 'أكمل الحقول وحدد موقع المطعم على الخريطة ومنطقة الخدمة.');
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
        lat: _restaurantLat!,
        lng: _restaurantLng!,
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
    XFile? selectedImage;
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
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF8F3),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFEEDFD4)),
                    ),
                    child: Column(
                      children: [
                        if (selectedImage != null)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.file(
                              File(selectedImage!.path),
                              height: 130,
                              width: double.infinity,
                              fit: BoxFit.cover,
                            ),
                          )
                        else
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 18),
                            child: Icon(Icons.fastfood_outlined,
                                size: 42, color: Color(0xFFC9431F)),
                          ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final image = await ImagePicker().pickImage(
                              source: ImageSource.gallery,
                              imageQuality: 82,
                              maxWidth: 1600,
                            );
                            if (image != null) {
                              updateDialog(() => selectedImage = image);
                            }
                          },
                          icon: const Icon(Icons.add_photo_alternate_outlined),
                          label: Text(selectedImage == null
                              ? 'اختيار صورة للأكلة'
                              : 'تغيير الصورة'),
                        ),
                        if (selectedImage != null)
                          TextButton(
                            onPressed: () =>
                                updateDialog(() => selectedImage = null),
                            child: const Text('إزالة الصورة'),
                          ),
                        const Text(
                          'معاينة مؤقتة — سيتم تفعيل حفظ الصورة ورفعها عند ربط Cloudinary',
                          textAlign: TextAlign.center,
                          style:
                              TextStyle(color: Color(0xFF827A72), fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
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

  Widget _sectionTitle(String title, String subtitle) => Padding(
        padding: const EdgeInsets.only(bottom: 12, top: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: const TextStyle(
                  color: Color(0xFF1F1C18),
                  fontSize: 18,
                  fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text(subtitle,
              style: const TextStyle(color: Color(0xFF827A72), fontSize: 11)),
        ]),
      );

  Widget _statCard(String title, String value, IconData icon) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(17),
              border: Border.all(color: const Color(0xFFEEE5DC))),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: const Color(0xFFF1592A), size: 20),
            const SizedBox(height: 9),
            Text(value,
                style: const TextStyle(
                    color: Color(0xFF1F1C18),
                    fontSize: 20,
                    fontWeight: FontWeight.w900)),
            const SizedBox(height: 3),
            Text(title,
                style: const TextStyle(color: Color(0xFF827A72), fontSize: 10)),
          ]),
        ),
      );

  Widget _productTile(
      Map<String, dynamic> product, Map<String, dynamic> restaurant) {
    final available = product['is_available'] == true;
    final options = (product['options'] as List? ?? const []).length;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: const Color(0xFFEEE5DC))),
      child: Row(children: [
        Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
                color: const Color(0xFFFFEEE7),
                borderRadius: BorderRadius.circular(14)),
            child: const Icon(Icons.lunch_dining_rounded,
                color: Color(0xFFF1592A))),
        const SizedBox(width: 11),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(product['name_ar']?.toString() ?? 'صنف',
              style: const TextStyle(
                  color: Color(0xFF1F1C18),
                  fontSize: 12,
                  fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text(
              (product['price']?.toString() ?? '—') +
                  ' ل.س  •  ' +
                  options.toString() +
                  ' إضافات',
              style: const TextStyle(color: Color(0xFF827A72), fontSize: 10)),
          const SizedBox(height: 5),
          Text(available ? 'متاح للطلب' : 'غير متاح حالياً',
              style: TextStyle(
                  color: available
                      ? const Color(0xFF145C4C)
                      : const Color(0xFFF1592A),
                  fontSize: 9,
                  fontWeight: FontWeight.w800)),
        ])),
        IconButton(
          tooltip: 'إضافة خيار',
          onPressed: () => _addProductOption(product),
          icon: const Icon(Icons.tune_rounded, color: Color(0xFF145C4C)),
        ),
        Switch.adaptive(
          value: available,
          activeColor: const Color(0xFF145C4C),
          onChanged: (value) async {
            try {
              await widget.api.setRestaurantProductAvailability(
                restaurantId: restaurant['id'].toString(),
                productId: product['id'].toString(),
                isAvailable: value,
              );
              await _load();
            } on WaselApiException catch (error) {
              if (mounted) setState(() => _error = error.message);
            }
          },
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final restaurant = _restaurant;
    return Scaffold(
      backgroundColor: const Color(0xFFFFF9F3),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFFF9F3),
        title: const Text('بوابة المطعم',
            style: TextStyle(
                color: Color(0xFF1F1C18), fontWeight: FontWeight.w900)),
        actions: [
          IconButton(
              onPressed: _load,
              tooltip: 'تحديث',
              icon: const Icon(Icons.refresh_rounded))
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFFF1592A)))
          : RefreshIndicator(
              color: const Color(0xFFF1592A),
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
                children: [
                  if (_error != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                          color: const Color(0xFFFFEEE7),
                          borderRadius: BorderRadius.circular(14)),
                      child: Text(_error!,
                          style: const TextStyle(
                              color: Color(0xFFF1592A), fontSize: 11)),
                    ),
                  if (restaurant == null) ...[
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                            colors: [Color(0xFFF1592A), Color(0xFFE84824)]),
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.storefront_rounded,
                                color: Colors.white, size: 30),
                            SizedBox(height: 12),
                            Text('انضم إلى عائلة واصل',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 21,
                                    fontWeight: FontWeight.w900)),
                            SizedBox(height: 6),
                            Text('خلّي أهل منطقتك يطلبوا من مطعمك بسهولة',
                                style: TextStyle(
                                    color: Colors.white, fontSize: 11)),
                          ]),
                    ),
                    const SizedBox(height: 18),
                    _sectionTitle('بيانات المطعم',
                        'املأ المعلومات الأساسية لإرسال طلب الانضمام'),
                    Container(
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFFEEE5DC))),
                      child: Column(children: [
                        TextField(
                            controller: _name,
                            decoration: const InputDecoration(
                                labelText: 'اسم المطعم',
                                prefixIcon: Icon(Icons.storefront_outlined))),
                        const SizedBox(height: 10),
                        TextField(
                            controller: _description,
                            decoration: const InputDecoration(
                                labelText: 'وصف المطعم',
                                prefixIcon: Icon(Icons.description_outlined))),
                        const SizedBox(height: 10),
                        TextField(
                            controller: _address,
                            maxLines: 2,
                            decoration: const InputDecoration(
                                labelText: 'مكان المطعم / العنوان',
                                helperText:
                                    'اكتب الحي والشارع أو أقرب معلم معروف',
                                prefixIcon: Icon(Icons.location_on_outlined))),
                        const SizedBox(height: 10),
                        if (_zones.isNotEmpty)
                          DropdownButtonFormField<String>(
                            initialValue: _zoneId,
                            decoration: const InputDecoration(
                                labelText: 'منطقة الخدمة',
                                prefixIcon: Icon(Icons.map_outlined)),
                            items: _zones
                                .map((zone) => DropdownMenuItem(
                                      value: zone['id'].toString(),
                                      child: Text(zone['city_name'].toString() +
                                          ' — ' +
                                          zone['name_ar'].toString()),
                                    ))
                                .toList(),
                            onChanged: (value) =>
                                setState(() => _zoneId = value),
                          )
                        else
                          const Text('لا توجد منطقة خدمة نشطة مضبوطة حالياً.'),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final point =
                                await Navigator.of(context).push<LatLng>(
                              MaterialPageRoute(
                                builder: (_) => WaselLocationPicker(
                                  coveragePolygonGeoJson:
                                      _selectedZone?['coverage_geojson']
                                          ?.toString(),
                                  initialLatitude: _restaurantLat ??
                                      double.tryParse(
                                          _selectedZone?['center_lat']
                                                  ?.toString() ??
                                              ''),
                                  initialLongitude: _restaurantLng ??
                                      double.tryParse(
                                          _selectedZone?['center_lng']
                                                  ?.toString() ??
                                              ''),
                                  title: 'تحديد موقع المطعم',
                                ),
                              ),
                            );
                            if (point != null) {
                              setState(() {
                                _restaurantLat = point.latitude;
                                _restaurantLng = point.longitude;
                              });
                            }
                          },
                          icon: const Icon(Icons.location_on_outlined),
                          label: Text(_restaurantLat == null
                              ? 'حدد موقع المطعم على الخريطة'
                              : 'تم تحديد موقع المطعم ✓'),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                            controller: _minimum,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                                labelText: 'الحد الأدنى للطلب',
                                prefixIcon: Icon(Icons.shopping_bag_outlined))),
                        const SizedBox(height: 10),
                        TextField(
                            controller: _fee,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                                labelText: 'أجرة التوصيل',
                                prefixIcon:
                                    Icon(Icons.delivery_dining_outlined))),
                        const SizedBox(height: 10),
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
                        SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: _saving || _zones.isEmpty
                                  ? null
                                  : _submitApplication,
                              icon: _saving
                                  ? const SizedBox(
                                      width: 17,
                                      height: 17,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2))
                                  : const Icon(Icons.send_rounded),
                              label: Text(_saving
                                  ? 'جارٍ إرسال الطلب...'
                                  : 'إرسال طلب الانضمام'),
                            )),
                      ]),
                    ),
                  ] else if (restaurant['status'] == 'PENDING_REVIEW') ...[
                    Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: const Color(0xFFEEE5DC))),
                      child: Column(children: [
                        Container(
                            width: 72,
                            height: 72,
                            decoration: BoxDecoration(
                                color: const Color(0xFFFFF1D9),
                                borderRadius: BorderRadius.circular(22)),
                            child: const Icon(Icons.hourglass_top_rounded,
                                color: Color(0xFFB47A20), size: 36)),
                        const SizedBox(height: 14),
                        const Text('طلبك قيد المراجعة',
                            style: TextStyle(
                                color: Color(0xFF1F1C18),
                                fontSize: 19,
                                fontWeight: FontWeight.w900)),
                        const SizedBox(height: 7),
                        Text(
                            'مطعم ' + (restaurant['name_ar']?.toString() ?? ''),
                            style: const TextStyle(
                                color: Color(0xFF827A72), fontSize: 12)),
                        const SizedBox(height: 7),
                        const Text('سيظهر مطعمك للزبائن بعد موافقة الإدارة.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: Color(0xFF827A72), fontSize: 11)),
                      ]),
                    ),
                  ] else if (restaurant['status'] == 'SUSPENDED') ...[
                    Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: const Color(0xFFEEE5DC))),
                      child: const Column(children: [
                        Icon(Icons.pause_circle_outline_rounded,
                            color: Color(0xFFF1592A), size: 48),
                        SizedBox(height: 10),
                        Text('حساب المطعم موقوف حالياً',
                            style: TextStyle(
                                color: Color(0xFF1F1C18),
                                fontWeight: FontWeight.w900)),
                        SizedBox(height: 6),
                        Text(
                            'راجع الإدارة لمعرفة سبب الإيقاف وإجراءات المعالجة.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: Color(0xFF827A72), fontSize: 11)),
                      ]),
                    ),
                  ] else ...[
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                            begin: Alignment.topRight,
                            end: Alignment.bottomLeft,
                            colors: [Color(0xFF145C4C), Color(0xFF0F493B)]),
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('لوحة مطعمك',
                                style: TextStyle(
                                    color: Colors.white70, fontSize: 11)),
                            const SizedBox(height: 7),
                            Text(restaurant['name_ar']?.toString() ?? 'المطعم',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900)),
                            const SizedBox(height: 5),
                            Text(
                                'المنطقة: ' +
                                    (restaurant['zone_name_ar']?.toString() ??
                                        'غير محددة'),
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 11)),
                          ]),
                    ),
                    const SizedBox(height: 14),
                    Row(children: [
                      _statCard('الأقسام', _categories.length.toString(),
                          Icons.folder_open_rounded),
                      const SizedBox(width: 9),
                      _statCard('الأصناف', _products.length.toString(),
                          Icons.restaurant_menu_rounded),
                      const SizedBox(width: 9),
                      _statCard(
                          'المتاح',
                          _products
                              .where((p) => p['is_available'] == true)
                              .length
                              .toString(),
                          Icons.check_circle_outline_rounded),
                    ]),
                    const SizedBox(height: 22),
                    _sectionTitle('حالة المطعم وساعات العمل',
                        'حدّد وقت الفتح والإغلاق أو أوقف استقبال الطلبات مؤقتاً'),
                    Container(
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFEEE5DC))),
                      child: Column(children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('إغلاق المطعم مؤقتاً', style: TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: const Text('لن يظهر المطعم كمتاح لاستقبال طلبات جديدة'),
                          activeColor: const Color(0xFFF1592A),
                          value: _temporarilyClosed,
                          onChanged: (value) => setState(() => _temporarilyClosed = value),
                        ),
                        const Divider(),
                        Row(children: [
                          Expanded(child: TextField(controller: _opensAt, keyboardType: TextInputType.datetime, decoration: const InputDecoration(labelText: 'وقت الفتح', hintText: '09:00', prefixIcon: Icon(Icons.wb_sunny_outlined)))),
                          const SizedBox(width: 10),
                          Expanded(child: TextField(controller: _closesAt, keyboardType: TextInputType.datetime, decoration: const InputDecoration(labelText: 'وقت الإغلاق', hintText: '23:00', prefixIcon: Icon(Icons.nights_stay_outlined)))),
                        ]),
                        const SizedBox(height: 12),
                        SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _saving ? null : _saveAvailability, icon: const Icon(Icons.save_outlined), label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ الحالة وساعات العمل'))),
                      ]),
                    ),
                    const SizedBox(height: 22),
                    _sectionTitle('إدارة القائمة', 'نظّم أقسامك وأصنافك وحدّث توفرها'),
                    Row(children: [
                      Expanded(
                          child: FilledButton.icon(
                        onPressed: _addCategory,
                        icon: const Icon(Icons.create_new_folder_outlined),
                        label: const Text('إضافة قسم'),
                      )),
                      const SizedBox(width: 9),
                      Expanded(
                          child: OutlinedButton.icon(
                        onPressed: _addProduct,
                        icon: const Icon(Icons.add_box_outlined),
                        label: const Text('إضافة صنف'),
                      )),
                    ]),
                    const SizedBox(height: 18),
                    _sectionTitle('الأقسام', 'أقسام قائمة الطعام في مطعمك'),
                    if (_categories.isEmpty)
                      const Text('ما أضفت أقساماً بعد.',
                          style:
                              TextStyle(color: Color(0xFF827A72), fontSize: 11))
                    else
                      Wrap(
                          spacing: 7,
                          runSpacing: 7,
                          children: _categories
                              .map((category) => Chip(
                                    avatar: const Icon(Icons.folder_outlined,
                                        size: 16, color: Color(0xFF145C4C)),
                                    label: Text(
                                        category['name_ar']?.toString() ?? ''),
                                    backgroundColor: Colors.white,
                                    side: const BorderSide(
                                        color: Color(0xFFEEE5DC)),
                                  ))
                              .toList()),
                    const SizedBox(height: 16),
                    _sectionTitle(
                        'الأصناف', 'فعّل أو أوقف ظهور أي صنف للزبائن'),
                    if (_products.isEmpty)
                      Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(17),
                              border:
                                  Border.all(color: const Color(0xFFEEE5DC))),
                          child: const Text(
                              'قائمة الطعام فارغة. أضف أول صنف لتبدأ.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: Color(0xFF827A72), fontSize: 11)))
                    else
                      ..._products
                          .map((product) => _productTile(product, restaurant)),
                  ],
                ],
              ),
            ),
    );
  }
}
);
    if (!timePattern.hasMatch(_opensAt.text.trim()) || !timePattern.hasMatch(_closesAt.text.trim())) {
      setState(() => _error = 'اكتب الوقت بصيغة 09:00 مثلاً.');
      return;
    }
    if (_restaurant == null) return;
    setState(() { _saving = true; _error = null; });
    try {
      await widget.api.updateRestaurantAvailability(
        restaurantId: _restaurant!['id'].toString(),
        isTemporarilyClosed: _temporarilyClosed,
        opensAt: _opensAt.text.trim(),
        closesAt: _closesAt.text.trim(),
      );
      await _load();
    } on WaselApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر حفظ ساعات العمل.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _submitApplication() async {
    if (_restaurantLat == null ||
        _restaurantLng == null ||
        _zoneId == null ||
        _name.text.trim().isEmpty ||
        _address.text.trim().isEmpty ||
        double.tryParse(_minimum.text) == null ||
        double.tryParse(_fee.text) == null) {
      setState(() =>
          _error = 'أكمل الحقول وحدد موقع المطعم على الخريطة ومنطقة الخدمة.');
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
        lat: _restaurantLat!,
        lng: _restaurantLng!,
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
    XFile? selectedImage;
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
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF8F3),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFEEDFD4)),
                    ),
                    child: Column(
                      children: [
                        if (selectedImage != null)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.file(
                              File(selectedImage!.path),
                              height: 130,
                              width: double.infinity,
                              fit: BoxFit.cover,
                            ),
                          )
                        else
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 18),
                            child: Icon(Icons.fastfood_outlined,
                                size: 42, color: Color(0xFFC9431F)),
                          ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final image = await ImagePicker().pickImage(
                              source: ImageSource.gallery,
                              imageQuality: 82,
                              maxWidth: 1600,
                            );
                            if (image != null) {
                              updateDialog(() => selectedImage = image);
                            }
                          },
                          icon: const Icon(Icons.add_photo_alternate_outlined),
                          label: Text(selectedImage == null
                              ? 'اختيار صورة للأكلة'
                              : 'تغيير الصورة'),
                        ),
                        if (selectedImage != null)
                          TextButton(
                            onPressed: () =>
                                updateDialog(() => selectedImage = null),
                            child: const Text('إزالة الصورة'),
                          ),
                        const Text(
                          'معاينة مؤقتة — سيتم تفعيل حفظ الصورة ورفعها عند ربط Cloudinary',
                          textAlign: TextAlign.center,
                          style:
                              TextStyle(color: Color(0xFF827A72), fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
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

  Widget _sectionTitle(String title, String subtitle) => Padding(
        padding: const EdgeInsets.only(bottom: 12, top: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: const TextStyle(
                  color: Color(0xFF1F1C18),
                  fontSize: 18,
                  fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text(subtitle,
              style: const TextStyle(color: Color(0xFF827A72), fontSize: 11)),
        ]),
      );

  Widget _statCard(String title, String value, IconData icon) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(17),
              border: Border.all(color: const Color(0xFFEEE5DC))),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: const Color(0xFFF1592A), size: 20),
            const SizedBox(height: 9),
            Text(value,
                style: const TextStyle(
                    color: Color(0xFF1F1C18),
                    fontSize: 20,
                    fontWeight: FontWeight.w900)),
            const SizedBox(height: 3),
            Text(title,
                style: const TextStyle(color: Color(0xFF827A72), fontSize: 10)),
          ]),
        ),
      );

  Widget _productTile(
      Map<String, dynamic> product, Map<String, dynamic> restaurant) {
    final available = product['is_available'] == true;
    final options = (product['options'] as List? ?? const []).length;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: const Color(0xFFEEE5DC))),
      child: Row(children: [
        Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
                color: const Color(0xFFFFEEE7),
                borderRadius: BorderRadius.circular(14)),
            child: const Icon(Icons.lunch_dining_rounded,
                color: Color(0xFFF1592A))),
        const SizedBox(width: 11),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(product['name_ar']?.toString() ?? 'صنف',
              style: const TextStyle(
                  color: Color(0xFF1F1C18),
                  fontSize: 12,
                  fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text(
              (product['price']?.toString() ?? '—') +
                  ' ل.س  •  ' +
                  options.toString() +
                  ' إضافات',
              style: const TextStyle(color: Color(0xFF827A72), fontSize: 10)),
          const SizedBox(height: 5),
          Text(available ? 'متاح للطلب' : 'غير متاح حالياً',
              style: TextStyle(
                  color: available
                      ? const Color(0xFF145C4C)
                      : const Color(0xFFF1592A),
                  fontSize: 9,
                  fontWeight: FontWeight.w800)),
        ])),
        IconButton(
          tooltip: 'إضافة خيار',
          onPressed: () => _addProductOption(product),
          icon: const Icon(Icons.tune_rounded, color: Color(0xFF145C4C)),
        ),
        Switch.adaptive(
          value: available,
          activeColor: const Color(0xFF145C4C),
          onChanged: (value) async {
            try {
              await widget.api.setRestaurantProductAvailability(
                restaurantId: restaurant['id'].toString(),
                productId: product['id'].toString(),
                isAvailable: value,
              );
              await _load();
            } on WaselApiException catch (error) {
              if (mounted) setState(() => _error = error.message);
            }
          },
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final restaurant = _restaurant;
    return Scaffold(
      backgroundColor: const Color(0xFFFFF9F3),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFFF9F3),
        title: const Text('بوابة المطعم',
            style: TextStyle(
                color: Color(0xFF1F1C18), fontWeight: FontWeight.w900)),
        actions: [
          IconButton(
              onPressed: _load,
              tooltip: 'تحديث',
              icon: const Icon(Icons.refresh_rounded))
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFFF1592A)))
          : RefreshIndicator(
              color: const Color(0xFFF1592A),
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
                children: [
                  if (_error != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                          color: const Color(0xFFFFEEE7),
                          borderRadius: BorderRadius.circular(14)),
                      child: Text(_error!,
                          style: const TextStyle(
                              color: Color(0xFFF1592A), fontSize: 11)),
                    ),
                  if (restaurant == null) ...[
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                            colors: [Color(0xFFF1592A), Color(0xFFE84824)]),
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.storefront_rounded,
                                color: Colors.white, size: 30),
                            SizedBox(height: 12),
                            Text('انضم إلى عائلة واصل',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 21,
                                    fontWeight: FontWeight.w900)),
                            SizedBox(height: 6),
                            Text('خلّي أهل منطقتك يطلبوا من مطعمك بسهولة',
                                style: TextStyle(
                                    color: Colors.white, fontSize: 11)),
                          ]),
                    ),
                    const SizedBox(height: 18),
                    _sectionTitle('بيانات المطعم',
                        'املأ المعلومات الأساسية لإرسال طلب الانضمام'),
                    Container(
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFFEEE5DC))),
                      child: Column(children: [
                        TextField(
                            controller: _name,
                            decoration: const InputDecoration(
                                labelText: 'اسم المطعم',
                                prefixIcon: Icon(Icons.storefront_outlined))),
                        const SizedBox(height: 10),
                        TextField(
                            controller: _description,
                            decoration: const InputDecoration(
                                labelText: 'وصف المطعم',
                                prefixIcon: Icon(Icons.description_outlined))),
                        const SizedBox(height: 10),
                        TextField(
                            controller: _address,
                            maxLines: 2,
                            decoration: const InputDecoration(
                                labelText: 'مكان المطعم / العنوان',
                                helperText:
                                    'اكتب الحي والشارع أو أقرب معلم معروف',
                                prefixIcon: Icon(Icons.location_on_outlined))),
                        const SizedBox(height: 10),
                        if (_zones.isNotEmpty)
                          DropdownButtonFormField<String>(
                            initialValue: _zoneId,
                            decoration: const InputDecoration(
                                labelText: 'منطقة الخدمة',
                                prefixIcon: Icon(Icons.map_outlined)),
                            items: _zones
                                .map((zone) => DropdownMenuItem(
                                      value: zone['id'].toString(),
                                      child: Text(zone['city_name'].toString() +
                                          ' — ' +
                                          zone['name_ar'].toString()),
                                    ))
                                .toList(),
                            onChanged: (value) =>
                                setState(() => _zoneId = value),
                          )
                        else
                          const Text('لا توجد منطقة خدمة نشطة مضبوطة حالياً.'),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final point =
                                await Navigator.of(context).push<LatLng>(
                              MaterialPageRoute(
                                builder: (_) => WaselLocationPicker(
                                  coveragePolygonGeoJson:
                                      _selectedZone?['coverage_geojson']
                                          ?.toString(),
                                  initialLatitude: _restaurantLat ??
                                      double.tryParse(
                                          _selectedZone?['center_lat']
                                                  ?.toString() ??
                                              ''),
                                  initialLongitude: _restaurantLng ??
                                      double.tryParse(
                                          _selectedZone?['center_lng']
                                                  ?.toString() ??
                                              ''),
                                  title: 'تحديد موقع المطعم',
                                ),
                              ),
                            );
                            if (point != null) {
                              setState(() {
                                _restaurantLat = point.latitude;
                                _restaurantLng = point.longitude;
                              });
                            }
                          },
                          icon: const Icon(Icons.location_on_outlined),
                          label: Text(_restaurantLat == null
                              ? 'حدد موقع المطعم على الخريطة'
                              : 'تم تحديد موقع المطعم ✓'),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                            controller: _minimum,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                                labelText: 'الحد الأدنى للطلب',
                                prefixIcon: Icon(Icons.shopping_bag_outlined))),
                        const SizedBox(height: 10),
                        TextField(
                            controller: _fee,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                                labelText: 'أجرة التوصيل',
                                prefixIcon:
                                    Icon(Icons.delivery_dining_outlined))),
                        const SizedBox(height: 10),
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
                        SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: _saving || _zones.isEmpty
                                  ? null
                                  : _submitApplication,
                              icon: _saving
                                  ? const SizedBox(
                                      width: 17,
                                      height: 17,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2))
                                  : const Icon(Icons.send_rounded),
                              label: Text(_saving
                                  ? 'جارٍ إرسال الطلب...'
                                  : 'إرسال طلب الانضمام'),
                            )),
                      ]),
                    ),
                  ] else if (restaurant['status'] == 'PENDING_REVIEW') ...[
                    Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: const Color(0xFFEEE5DC))),
                      child: Column(children: [
                        Container(
                            width: 72,
                            height: 72,
                            decoration: BoxDecoration(
                                color: const Color(0xFFFFF1D9),
                                borderRadius: BorderRadius.circular(22)),
                            child: const Icon(Icons.hourglass_top_rounded,
                                color: Color(0xFFB47A20), size: 36)),
                        const SizedBox(height: 14),
                        const Text('طلبك قيد المراجعة',
                            style: TextStyle(
                                color: Color(0xFF1F1C18),
                                fontSize: 19,
                                fontWeight: FontWeight.w900)),
                        const SizedBox(height: 7),
                        Text(
                            'مطعم ' + (restaurant['name_ar']?.toString() ?? ''),
                            style: const TextStyle(
                                color: Color(0xFF827A72), fontSize: 12)),
                        const SizedBox(height: 7),
                        const Text('سيظهر مطعمك للزبائن بعد موافقة الإدارة.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: Color(0xFF827A72), fontSize: 11)),
                      ]),
                    ),
                  ] else if (restaurant['status'] == 'SUSPENDED') ...[
                    Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: const Color(0xFFEEE5DC))),
                      child: const Column(children: [
                        Icon(Icons.pause_circle_outline_rounded,
                            color: Color(0xFFF1592A), size: 48),
                        SizedBox(height: 10),
                        Text('حساب المطعم موقوف حالياً',
                            style: TextStyle(
                                color: Color(0xFF1F1C18),
                                fontWeight: FontWeight.w900)),
                        SizedBox(height: 6),
                        Text(
                            'راجع الإدارة لمعرفة سبب الإيقاف وإجراءات المعالجة.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: Color(0xFF827A72), fontSize: 11)),
                      ]),
                    ),
                  ] else ...[
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                            begin: Alignment.topRight,
                            end: Alignment.bottomLeft,
                            colors: [Color(0xFF145C4C), Color(0xFF0F493B)]),
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('لوحة مطعمك',
                                style: TextStyle(
                                    color: Colors.white70, fontSize: 11)),
                            const SizedBox(height: 7),
                            Text(restaurant['name_ar']?.toString() ?? 'المطعم',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900)),
                            const SizedBox(height: 5),
                            Text(
                                'المنطقة: ' +
                                    (restaurant['zone_name_ar']?.toString() ??
                                        'غير محددة'),
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 11)),
                          ]),
                    ),
                    const SizedBox(height: 14),
                    Row(children: [
                      _statCard('الأقسام', _categories.length.toString(),
                          Icons.folder_open_rounded),
                      const SizedBox(width: 9),
                      _statCard('الأصناف', _products.length.toString(),
                          Icons.restaurant_menu_rounded),
                      const SizedBox(width: 9),
                      _statCard(
                          'المتاح',
                          _products
                              .where((p) => p['is_available'] == true)
                              .length
                              .toString(),
                          Icons.check_circle_outline_rounded),
                    ]),
                    const SizedBox(height: 22),
                    _sectionTitle(
                        'إدارة القائمة', 'نظّم أقسامك وأصنافك وحدّث توفرها'),
                    Row(children: [
                      Expanded(
                          child: FilledButton.icon(
                        onPressed: _addCategory,
                        icon: const Icon(Icons.create_new_folder_outlined),
                        label: const Text('إضافة قسم'),
                      )),
                      const SizedBox(width: 9),
                      Expanded(
                          child: OutlinedButton.icon(
                        onPressed: _addProduct,
                        icon: const Icon(Icons.add_box_outlined),
                        label: const Text('إضافة صنف'),
                      )),
                    ]),
                    const SizedBox(height: 18),
                    _sectionTitle('الأقسام', 'أقسام قائمة الطعام في مطعمك'),
                    if (_categories.isEmpty)
                      const Text('ما أضفت أقساماً بعد.',
                          style:
                              TextStyle(color: Color(0xFF827A72), fontSize: 11))
                    else
                      Wrap(
                          spacing: 7,
                          runSpacing: 7,
                          children: _categories
                              .map((category) => Chip(
                                    avatar: const Icon(Icons.folder_outlined,
                                        size: 16, color: Color(0xFF145C4C)),
                                    label: Text(
                                        category['name_ar']?.toString() ?? ''),
                                    backgroundColor: Colors.white,
                                    side: const BorderSide(
                                        color: Color(0xFFEEE5DC)),
                                  ))
                              .toList()),
                    const SizedBox(height: 16),
                    _sectionTitle(
                        'الأصناف', 'فعّل أو أوقف ظهور أي صنف للزبائن'),
                    if (_products.isEmpty)
                      Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(17),
                              border:
                                  Border.all(color: const Color(0xFFEEE5DC))),
                          child: const Text(
                              'قائمة الطعام فارغة. أضف أول صنف لتبدأ.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: Color(0xFF827A72), fontSize: 11)))
                    else
                      ..._products
                          .map((product) => _productTile(product, restaurant)),
                  ],
                ],
              ),
            ),
    );
  }
}
