import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../api/wasel_api.dart';
import '../widgets/wasel_location_picker.dart';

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
  final _search = TextEditingController();
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _categories = [];
  String _query = '';
  String _selectedCategory = 'الكل';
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
    _search.dispose();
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
        _categories = (result['categories'] as List? ?? const [])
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

  int _moneyCents(dynamic value) {
    final raw = value?.toString().trim() ?? '';
    final parts = raw.split('.');
    if (parts.isEmpty || parts.length > 2) return 0;
    final whole = int.tryParse(parts[0]);
    if (whole == null || whole < 0) return 0;
    final fractionText = parts.length == 2 ? parts[1] : '';
    if (fractionText.length > 2 ||
        (parts.length == 2 && fractionText.isEmpty)) return 0;
    final fraction = int.tryParse(fractionText.padRight(2, '0')) ?? 0;
    return whole * 100 + fraction;
  }

  String _moneyLabel(int cents) {
    final whole = cents ~/ 100;
    final remainder = cents % 100;
    return remainder == 0
        ? whole.toString()
        : whole.toString() + '.' + remainder.toString().padLeft(2, '0');
  }

  int get _foodTotalCents {
    var total = 0;
    for (final product in _products) {
      final productId = product['id']?.toString() ?? '';
      final quantity = _quantities[productId] ?? 0;
      final basePrice = _moneyCents(product['price']);
      final selected = _selectedOptions[productId] ?? <String>{};
      final options = product['options'] as List? ?? const [];
      var extras = 0;
      for (final option in options.whereType<Map<String, dynamic>>()) {
        if (selected.contains(option['id']?.toString())) {
          extras += _moneyCents(option['extra_price']);
        }
      }
      total += quantity * (basePrice + extras);
    }
    return total;
  }

  int get _minimumOrderCents =>
      _moneyCents(widget.restaurant['min_order_amount']);

  int get _deliveryFeeCents =>
      _moneyCents(widget.restaurant['delivery_fee']);

  bool get _restaurantPaysDelivery =>
      widget.restaurant['delivery_fee_paid_by'] == 'RESTAURANT';

  int get _customerDeliveryCents =>
      _restaurantPaysDelivery ? 0 : _deliveryFeeCents;

  int get _totalDueCents => _foodTotalCents + _customerDeliveryCents;

  bool get _minimumOrderReached => _foodTotalCents >= _minimumOrderCents;

  int get _remainingToMinimum =>
      (_minimumOrderCents - _foodTotalCents).clamp(0, 1 << 62).toInt();

  String get _foodTotal => _moneyLabel(_foodTotalCents);

  String get _totalDue => _moneyLabel(_totalDueCents);

  int get _itemCount =>
      _quantities.values.fold(0, (total, value) => total + value);

  List<Map<String, dynamic>> get _visibleProducts {
    final query = _query.trim().toLowerCase();
    return _products.where((product) {
      if (_selectedCategory != 'الكل' &&
          product['category_id']?.toString() != _selectedCategory) return false;
      if (query.isEmpty) return true;
      final name = product['name_ar']?.toString().toLowerCase() ?? '';
      final description =
          product['description_ar']?.toString().toLowerCase() ?? '';
      return name.contains(query) || description.contains(query);
    }).toList();
  }

  Widget _restaurantCover() {
    final image =
        (widget.restaurant['cover_image_url'] ?? widget.restaurant['logo_url'])
            ?.toString();
    return Stack(children: [
      ClipRRect(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(25)),
        child: SizedBox(
          width: double.infinity,
          height: 180,
          child: image != null && image.isNotEmpty
              ? Image.network(image,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => _coverFallback())
              : _coverFallback(),
        ),
      ),
      Positioned.fill(
          child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius:
              const BorderRadius.vertical(bottom: Radius.circular(25)),
          gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Colors.black.withOpacity(.72)]),
        ),
      )),
      Positioned(
          right: 18,
          left: 18,
          bottom: 17,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.restaurant['name_ar']?.toString() ?? 'المطعم',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 23,
                      fontWeight: FontWeight.w900)),
              if ((widget.restaurant['description_ar']?.toString() ?? '')
                  .isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(widget.restaurant['description_ar'].toString(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 11)),
              ],
              const SizedBox(height: 9),
              Row(children: [
                const Icon(Icons.delivery_dining_rounded,
                    color: Colors.white, size: 15),
                const SizedBox(width: 5),
                Text(
                    _restaurantPaysDelivery
                        ? 'التوصيل مجاني على المطعم'
                        : 'أجرة التوصيل: ' +
                            _moneyLabel(_deliveryFeeCents) + ' ل.س',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 5),
              Row(children: [
                const Icon(Icons.shopping_bag_outlined,
                    color: Colors.white, size: 14),
                const SizedBox(width: 5),
                Text(
                    'الحد الأدنى للطلب: ' +
                        _moneyLabel(_minimumOrderCents) + ' ل.س',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w700)),
              ]),
            ],
          )),
    ]);
  }

  Widget _coverFallback() => Container(
        color: const Color(0xFFFFE9DF),
        alignment: Alignment.center,
        child: const Icon(Icons.restaurant_rounded,
            color: Color(0xFFF1592A), size: 60),
      );

  Widget _menuSearch() => Padding(
        padding: const EdgeInsets.fromLTRB(18, 17, 18, 12),
        child: TextField(
          controller: _search,
          onChanged: (value) => setState(() => _query = value),
          decoration: InputDecoration(
            hintText: 'ابحث عن أكلة أو صنف...',
            prefixIcon:
                const Icon(Icons.search_rounded, color: Color(0xFF145C4C)),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    onPressed: () {
                      _search.clear();
                      setState(() => _query = '');
                    },
                    icon: const Icon(Icons.close),
                  ),
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(15),
                borderSide: const BorderSide(color: Color(0xFFEEE5DC))),
            enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(15),
                borderSide: const BorderSide(color: Color(0xFFEEE5DC))),
          ),
        ),
      );

  Widget _categoryBar() {
    final items = <Map<String, dynamic>>[
      {'id': 'الكل', 'name_ar': 'الكل'},
      ..._categories,
    ];
    return SizedBox(
        height: 43,
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          scrollDirection: Axis.horizontal,
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, index) {
            final item = items[index];
            final id = item['id']?.toString() ?? 'الكل';
            final selected = _selectedCategory == id;
            return ChoiceChip(
              label: Text(item['name_ar']?.toString() ?? 'قسم'),
              selected: selected,
              onSelected: (_) => setState(() => _selectedCategory = id),
              selectedColor: const Color(0xFFFFE6DC),
              backgroundColor: Colors.white,
              side: BorderSide(
                  color: selected
                      ? const Color(0xFFF1592A)
                      : const Color(0xFFEEE5DC)),
              labelStyle: TextStyle(
                  color: selected
                      ? const Color(0xFFF1592A)
                      : const Color(0xFF827A72),
                  fontSize: 11,
                  fontWeight: FontWeight.w800),
            );
          },
        ));
  }

  void _setQuantity(String id, int quantity) {
    setState(() {
      if (quantity <= 0) {
        _quantities.remove(id);
        _selectedOptions.remove(id);
      } else {
        _quantities[id] = quantity;
      }
    });
  }

  Widget _stepper(String id, int quantity, bool available,
          {VoidCallback? onChanged}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        decoration: BoxDecoration(
            color: const Color(0xFFFFF9F3),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: const Color(0xFFEEE5DC))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 30, height: 30),
            onPressed: quantity == 0
                ? null
                : () {
                    _setQuantity(id, quantity - 1);
                    onChanged?.call();
                  },
            icon: const Icon(Icons.remove_rounded,
                size: 17, color: Color(0xFF145C4C)),
          ),
          SizedBox(
              width: 22,
              child: Text(quantity.toString(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: Color(0xFF1F1C18), fontWeight: FontWeight.w900))),
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 30, height: 30),
            onPressed: !available
                ? null
                : () {
                    _setQuantity(id, quantity + 1);
                    onChanged?.call();
                  },
            icon: const Icon(Icons.add_rounded,
                size: 17, color: Color(0xFFF1592A)),
          ),
        ]),
      );

  Widget _productImage(Map<String, dynamic> product) {
    final images = product['images'] as List? ?? const [];
    String? imageUrl;
    for (final image in images.whereType<Map<String, dynamic>>()) {
      final candidate = image['image_url']?.toString();
      if (candidate != null && candidate.trim().isNotEmpty) {
        imageUrl = candidate.trim();
        break;
      }
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: 82,
        height: 82,
        child: imageUrl == null
            ? Container(
                color: const Color(0xFFFFF0E9),
                alignment: Alignment.center,
                child: const Icon(Icons.lunch_dining_rounded,
                    color: Color(0xFFF1592A), size: 34),
              )
            : Image.network(
                imageUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  color: const Color(0xFFFFF0E9),
                  alignment: Alignment.center,
                  child: const Icon(Icons.lunch_dining_rounded,
                      color: Color(0xFFF1592A), size: 34),
                ),
              ),
      ),
    );
  }

  Widget _newProductCard(Map<String, dynamic> product) {
    final id = product['id'].toString();
    final available = product['is_available'] == true;
    final quantity = _quantities[id] ?? 0;
    final options = (product['options'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final selected = _selectedOptions[id] ?? <String>{};
    final priceCents = _moneyCents(product['price']);
    final selectedExtrasCents = options
        .where((option) => selected.contains(option['id']?.toString()))
        .fold<int>(0, (sum, option) => sum + _moneyCents(option['extra_price']));
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(19),
          border: Border.all(color: const Color(0xFFEEE5DC))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _productImage(product),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(product['name_ar']?.toString() ?? 'صنف',
                    style: const TextStyle(
                        color: Color(0xFF1F1C18),
                        fontSize: 14,
                        fontWeight: FontWeight.w900)),
                if ((product['description_ar']?.toString() ?? '')
                    .isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(product['description_ar'].toString(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Color(0xFF827A72), fontSize: 10, height: 1.5)),
                ],
                const SizedBox(height: 7),
                Text(
                    _moneyLabel(priceCents + selectedExtrasCents) + ' ل.س',
                    style: const TextStyle(
                        color: Color(0xFF145C4C),
                        fontSize: 13,
                        fontWeight: FontWeight.w900)),
                if (selectedExtrasCents > 0)
                  const Text('السعر يشمل الإضافات المختارة',
                      style: TextStyle(
                          color: Color(0xFF827A72), fontSize: 9)),
              ])),
          if (!available)
            Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                    color: const Color(0xFFFFF0E9),
                    borderRadius: BorderRadius.circular(20)),
                child: const Text('غير متوفر',
                    style: TextStyle(
                        color: Color(0xFFF1592A),
                        fontSize: 9,
                        fontWeight: FontWeight.w800))),
        ]),
        if (options.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('إضافات اختيارية',
              style: TextStyle(
                  color: Color(0xFF1F1C18),
                  fontSize: 11,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 5),
          Wrap(
              spacing: 6,
              runSpacing: 5,
              children: options.map((option) {
                final optionId = option['id'].toString();
                final isSelected = selected.contains(optionId);
                final extraCents = _moneyCents(option['extra_price']);
                return FilterChip(
                  selected: isSelected,
                  onSelected: !available
                      ? null
                      : (value) => setState(() {
                            final current = Set<String>.from(
                                _selectedOptions[id] ?? <String>{});
                            if (value) {
                              current.add(optionId);
                            } else {
                              current.remove(optionId);
                            }
                            _selectedOptions[id] = current;
                          }),
                  label: Text(
                      (option['option_name_ar']?.toString() ?? 'إضافة') +
                          ' +' +
                          _moneyLabel(extraCents)),
                  selectedColor: const Color(0xFFE7F1EB),
                  backgroundColor: const Color(0xFFFFF9F3),
                  side: BorderSide(
                      color: isSelected
                          ? const Color(0xFF145C4C)
                          : const Color(0xFFEEE5DC)),
                  labelStyle: TextStyle(
                      color: isSelected
                          ? const Color(0xFF145C4C)
                          : const Color(0xFF827A72),
                      fontSize: 10),
                );
              }).toList()),
        ],
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: Text(
                  quantity > 0
                      ? 'تمت الإضافة إلى السلة'
                      : 'اختار الكمية المناسبة',
                  style:
                      const TextStyle(color: Color(0xFF827A72), fontSize: 10))),
          if (quantity == 0)
            FilledButton.icon(
              onPressed:
                  !available ? null : () => setState(() => _quantities[id] = 1),
              icon: const Icon(Icons.add, size: 17),
              label: const Text('أضف'),
              style: FilledButton.styleFrom(
                  minimumSize: const Size(88, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12)),
            )
          else
            _stepper(id, quantity, available),
        ]),
      ]),
    );
  }

  Future<void> _showCart() async {
    if (_itemCount == 0) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFFFF9F3),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, refreshSheet) {
          final selected = _products
              .where((product) =>
                  (_quantities[product['id']?.toString()] ?? 0) > 0)
              .toList();
          return SafeArea(
              child: Padding(
            padding: EdgeInsets.fromLTRB(
                18, 12, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                      child: Container(
                          width: 42,
                          height: 4,
                          decoration: BoxDecoration(
                              color: const Color(0xFFEEE5DC),
                              borderRadius: BorderRadius.circular(8)))),
                  const SizedBox(height: 17),
                  Row(children: [
                    const Expanded(
                        child: Text('سلة طلبك',
                            style: TextStyle(
                                color: Color(0xFF1F1C18),
                                fontSize: 20,
                                fontWeight: FontWeight.w900))),
                    Text(_itemCount.toString() + ' أصناف',
                        style: const TextStyle(
                            color: Color(0xFF827A72), fontSize: 11)),
                  ]),
                  const SizedBox(height: 12),
                  Flexible(
                      child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: selected.length,
                    separatorBuilder: (_, __) =>
                        const Divider(color: Color(0xFFEEE5DC), height: 18),
                    itemBuilder: (_, index) {
                      final product = selected[index];
                      final id = product['id'].toString();
                      final quantity = _quantities[id] ?? 0;
                      final baseCents = _moneyCents(product['price']);
                      final chosen = _selectedOptions[id] ?? <String>{};
                      final extrasCents =
                          (product['options'] as List? ?? const [])
                              .whereType<Map<String, dynamic>>()
                              .where((option) =>
                                  chosen.contains(option['id']?.toString()))
                              .fold<int>(
                                  0,
                                  (sum, option) =>
                                      sum + _moneyCents(option['extra_price']));
                      return Row(children: [
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Text(product['name_ar']?.toString() ?? 'صنف',
                                  style: const TextStyle(
                                      color: Color(0xFF1F1C18),
                                      fontWeight: FontWeight.w800)),
                              const SizedBox(height: 4),
                              Text(
                                  _moneyLabel(
                                          (baseCents + extrasCents) * quantity) +
                                      ' ل.س',
                                  style: const TextStyle(
                                      color: Color(0xFF145C4C),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800)),
                            ])),
                        _stepper(id, quantity, true,
                            onChanged: () => refreshSheet(() {})),
                      ]);
                    },
                  )),
                  const SizedBox(height: 14),
                  _cartSummary(),
                  if (!_minimumOrderReached) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFEEE7),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'أضف ' + _moneyLabel(_remainingToMinimum) +
                            ' ل.س لإكمال الحد الأدنى للطلب (' +
                            _moneyLabel(_minimumOrderCents) + ' ل.س).',
                        style: const TextStyle(
                          color: Color(0xFFC9431F),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 13),
                  FilledButton(
                      onPressed: _itemCount == 0 ||
                              !_minimumOrderReached ||
                              _submitting
                          ? null
                          : () {
                              Navigator.pop(sheetContext);
                              _checkout();
                            },
                      child: Text(_minimumOrderReached
                          ? 'متابعة لإتمام الطلب'
                          : 'لم يصل الطلب للحد الأدنى')),
                ]),
          ));
        },
      ),
    );
  }

  Widget _cartSummary() {
    return Column(
      children: [
        _summaryRow('قيمة الطعام', _moneyLabel(_foodTotalCents)),
        const SizedBox(height: 7),
        _summaryRow(
          _restaurantPaysDelivery ? 'أجرة التوصيل (على المطعم)' : 'أجرة التوصيل',
          _restaurantPaysDelivery ? 'مجاني لك' : _moneyLabel(_deliveryFeeCents),
        ),
        const Divider(height: 18, color: Color(0xFFEEE5DC)),
        _summaryRow('الإجمالي المتوقع', _totalDue, strong: true),
      ],
    );
  }

  Widget _summaryRow(String label, String value, {bool strong = false}) {
    final style = TextStyle(
      color: strong ? const Color(0xFF1F1C18) : const Color(0xFF827A72),
      fontSize: strong ? 15 : 11,
      fontWeight: strong ? FontWeight.w900 : FontWeight.w600,
    );
    return Row(
      children: [
        Expanded(child: Text(label, style: style)),
        Text(value + (value == 'مجاني لك' ? '' : ' ل.س'), style: style),
      ],
    );
  }

  Future<void> _checkout() async {
    if (_itemCount == 0) return;
    if (!_minimumOrderReached) {
      setState(() => _error = 'الحد الأدنى للطلب هو ' +
          _moneyLabel(_minimumOrderCents) + ' ل.س. أضف ' +
          _moneyLabel(_remainingToMinimum) + ' ل.س للمتابعة.');
      return;
    }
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
                    OutlinedButton.icon(
                      onPressed: () async {
                        final point =
                            await Navigator.of(dialogContext).push<LatLng>(
                          MaterialPageRoute(
                            builder: (_) => WaselLocationPicker(
                              coveragePolygonGeoJson: widget
                                  .restaurant['zone_coverage_geojson']
                                  ?.toString(),
                              initialLatitude: double.tryParse(_lat.text) ??
                                  double.tryParse(widget
                                          .restaurant['zone_center_lat']
                                          ?.toString() ??
                                      ''),
                              initialLongitude: double.tryParse(_lng.text) ??
                                  double.tryParse(widget
                                          .restaurant['zone_center_lng']
                                          ?.toString() ??
                                      ''),
                              title: 'موقع استلام الطلب',
                            ),
                          ),
                        );
                        if (point != null) {
                          _lat.text = point.latitude.toStringAsFixed(7);
                          _lng.text = point.longitude.toStringAsFixed(7);
                          setState(() {});
                        }
                      },
                      icon: const Icon(Icons.map_outlined),
                      label: const Text('اختر موقع التسليم على الخريطة'),
                    ),
                    if (_lat.text.isNotEmpty && _lng.text.isNotEmpty)
                      Text('تم تحديد الموقع: ${_lat.text}, ${_lng.text}'),
                    if (_lat.text.isEmpty || _lng.text.isEmpty)
                      const Text(
                          'يجب تحديد موقع التسليم على الخريطة قبل إرسال الطلب.',
                          style: TextStyle(color: Colors.red)),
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
                    _cartSummary(),
                    if (!_minimumOrderReached)
                      Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          'المتبقي للحد الأدنى: ' +
                              _moneyLabel(_remainingToMinimum) + ' ل.س',
                          style: const TextStyle(
                            color: Color(0xFFC9431F),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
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
                if ((form.currentState?.validate() ?? false) &&
                    double.tryParse(_lat.text) != null &&
                    double.tryParse(_lng.text) != null) {
                  Navigator.pop(dialogContext, true);
                } else if (_lat.text.isEmpty || _lng.text.isEmpty) {
                  setState(
                      () => _error = 'حدد موقع التسليم على الخريطة أولاً.');
                }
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
    final rows = _visibleProducts;
    return Scaffold(
      backgroundColor: const Color(0xFFFFF9F3),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFFF9F3),
        title: const Text('قائمة الطعام',
            style: TextStyle(
                color: Color(0xFF1F1C18),
                fontSize: 16,
                fontWeight: FontWeight.w900)),
        actions: [
          IconButton(
              onPressed: _loadMenu,
              tooltip: 'تحديث',
              icon:
                  const Icon(Icons.refresh_rounded, color: Color(0xFF1F1C18))),
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFFF1592A)))
          : RefreshIndicator(
              color: const Color(0xFFF1592A),
              onRefresh: _loadMenu,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(child: _restaurantCover()),
                  SliverToBoxAdapter(child: _menuSearch()),
                  if (_categories.isNotEmpty)
                    SliverToBoxAdapter(child: _categoryBar()),
                  SliverToBoxAdapter(
                      child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 11),
                    child: Row(children: [
                      const Expanded(
                          child: Text('اختار اللي على مزاجك',
                              style: TextStyle(
                                  color: Color(0xFF1F1C18),
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900))),
                      Text(rows.length.toString() + ' أصناف',
                          style: const TextStyle(
                              color: Color(0xFF827A72), fontSize: 10)),
                    ]),
                  )),
                  if (_error != null)
                    SliverToBoxAdapter(
                        child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 5),
                      child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                              color: const Color(0xFFFFEEE7),
                              borderRadius: BorderRadius.circular(12)),
                          child: Text(_error!,
                              style: const TextStyle(
                                  color: Color(0xFFF1592A), fontSize: 11))),
                    )),
                  if (rows.isEmpty)
                    SliverToBoxAdapter(
                        child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(children: [
                        const Icon(Icons.menu_book_rounded,
                            color: Color(0xFFF1592A), size: 42),
                        const SizedBox(height: 12),
                        Text(
                            _products.isEmpty
                                ? 'القائمة لسه فارغة'
                                : 'ما لقينا نتيجة للبحث',
                            style: const TextStyle(
                                color: Color(0xFF1F1C18),
                                fontWeight: FontWeight.w900)),
                        const SizedBox(height: 6),
                        Text(
                            _products.isEmpty
                                ? 'المطعم ما أضاف أصنافاً متاحة حتى الآن.'
                                : 'جرّب البحث باسم صنف آخر.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                color: Color(0xFF827A72), fontSize: 11)),
                      ]),
                    ))
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
                      sliver: SliverList(
                          delegate: SliverChildBuilderDelegate(
                        (context, index) => _newProductCard(rows[index]),
                        childCount: rows.length,
                      )),
                    ),
                ],
              ),
            ),
      bottomNavigationBar: _itemCount == 0
          ? null
          : SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(top: BorderSide(color: Color(0xFFEEE5DC)))),
                child: Row(children: [
                  Expanded(
                      child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(_itemCount.toString() + ' أصناف في السلة',
                            style: const TextStyle(
                                color: Color(0xFF827A72), fontSize: 10)),
                        const SizedBox(height: 3),
                        Text(_totalDue + ' ل.س',
                            style: const TextStyle(
                                color: Color(0xFF1F1C18),
                                fontSize: 17,
                                fontWeight: FontWeight.w900)),
                        if (!_minimumOrderReached)
                          Text(
                            'باقي ' + _moneyLabel(_remainingToMinimum) +
                                ' ل.س للحد الأدنى',
                            style: const TextStyle(
                              color: Color(0xFFC9431F),
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ])),
                  FilledButton.icon(
                    onPressed: _submitting ? null : _showCart,
                    icon: const Icon(Icons.shopping_bag_outlined, size: 18),
                    label: const Text('إتمام الطلب'),
                    style: FilledButton.styleFrom(
                        minimumSize: const Size(140, 48)),
                  ),
                ]),
              ),
            ),
    );
  }
}
).firstMatch(raw);
    if (match == null) return 0;
    final whole = int.tryParse(match.group(1) ?? '') ?? 0;
    final fraction =
        int.tryParse((match.group(2) ?? '').padRight(2, '0')) ?? 0;
    return whole * 100 + fraction;
  }

  String _moneyLabel(int cents) {
    final whole = cents ~/ 100;
    final remainder = cents % 100;
    return remainder == 0
        ? whole.toString()
        : whole.toString() + '.' + remainder.toString().padLeft(2, '0');
  }

  int get _foodTotalCents {
    var total = 0;
    for (final product in _products) {
      final productId = product['id']?.toString() ?? '';
      final quantity = _quantities[productId] ?? 0;
      final basePrice = _moneyCents(product['price']);
      final selected = _selectedOptions[productId] ?? <String>{};
      final options = product['options'] as List? ?? const [];
      var extras = 0;
      for (final option in options.whereType<Map<String, dynamic>>()) {
        if (selected.contains(option['id']?.toString())) {
          extras += _moneyCents(option['extra_price']);
        }
      }
      total += quantity * (basePrice + extras);
    }
    return total;
  }

  int get _minimumOrderCents =>
      _moneyCents(widget.restaurant['min_order_amount']);

  int get _deliveryFeeCents =>
      _moneyCents(widget.restaurant['delivery_fee']);

  bool get _restaurantPaysDelivery =>
      widget.restaurant['delivery_fee_paid_by'] == 'RESTAURANT';

  int get _customerDeliveryCents =>
      _restaurantPaysDelivery ? 0 : _deliveryFeeCents;

  int get _totalDueCents => _foodTotalCents + _customerDeliveryCents;

  bool get _minimumOrderReached => _foodTotalCents >= _minimumOrderCents;

  int get _remainingToMinimum =>
      (_minimumOrderCents - _foodTotalCents).clamp(0, 1 << 62).toInt();

  String get _foodTotal => _moneyLabel(_foodTotalCents);

  String get _totalDue => _moneyLabel(_totalDueCents);

  int get _itemCount =>
      _quantities.values.fold(0, (total, value) => total + value);

  List<Map<String, dynamic>> get _visibleProducts {
    final query = _query.trim().toLowerCase();
    return _products.where((product) {
      if (_selectedCategory != 'الكل' &&
          product['category_id']?.toString() != _selectedCategory) return false;
      if (query.isEmpty) return true;
      final name = product['name_ar']?.toString().toLowerCase() ?? '';
      final description =
          product['description_ar']?.toString().toLowerCase() ?? '';
      return name.contains(query) || description.contains(query);
    }).toList();
  }

  Widget _restaurantCover() {
    final image =
        (widget.restaurant['cover_image_url'] ?? widget.restaurant['logo_url'])
            ?.toString();
    return Stack(children: [
      ClipRRect(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(25)),
        child: SizedBox(
          width: double.infinity,
          height: 180,
          child: image != null && image.isNotEmpty
              ? Image.network(image,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => _coverFallback())
              : _coverFallback(),
        ),
      ),
      Positioned.fill(
          child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius:
              const BorderRadius.vertical(bottom: Radius.circular(25)),
          gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Colors.black.withOpacity(.72)]),
        ),
      )),
      Positioned(
          right: 18,
          left: 18,
          bottom: 17,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.restaurant['name_ar']?.toString() ?? 'المطعم',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 23,
                      fontWeight: FontWeight.w900)),
              if ((widget.restaurant['description_ar']?.toString() ?? '')
                  .isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(widget.restaurant['description_ar'].toString(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 11)),
              ],
              const SizedBox(height: 9),
              Row(children: [
                const Icon(Icons.delivery_dining_rounded,
                    color: Colors.white, size: 15),
                const SizedBox(width: 5),
                Text(
                    widget.restaurant['delivery_fee_paid_by'] == 'RESTAURANT'
                        ? 'أجرة التوصيل على المطعم'
                        : 'أجرة التوصيل حسب المنطقة',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w700)),
              ]),
            ],
          )),
    ]);
  }

  Widget _coverFallback() => Container(
        color: const Color(0xFFFFE9DF),
        alignment: Alignment.center,
        child: const Icon(Icons.restaurant_rounded,
            color: Color(0xFFF1592A), size: 60),
      );

  Widget _menuSearch() => Padding(
        padding: const EdgeInsets.fromLTRB(18, 17, 18, 12),
        child: TextField(
          controller: _search,
          onChanged: (value) => setState(() => _query = value),
          decoration: InputDecoration(
            hintText: 'ابحث عن أكلة أو صنف...',
            prefixIcon:
                const Icon(Icons.search_rounded, color: Color(0xFF145C4C)),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    onPressed: () {
                      _search.clear();
                      setState(() => _query = '');
                    },
                    icon: const Icon(Icons.close),
                  ),
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(15),
                borderSide: const BorderSide(color: Color(0xFFEEE5DC))),
            enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(15),
                borderSide: const BorderSide(color: Color(0xFFEEE5DC))),
          ),
        ),
      );

  Widget _categoryBar() {
    final items = <Map<String, dynamic>>[
      {'id': 'الكل', 'name_ar': 'الكل'},
      ..._categories,
    ];
    return SizedBox(
        height: 43,
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          scrollDirection: Axis.horizontal,
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, index) {
            final item = items[index];
            final id = item['id']?.toString() ?? 'الكل';
            final selected = _selectedCategory == id;
            return ChoiceChip(
              label: Text(item['name_ar']?.toString() ?? 'قسم'),
              selected: selected,
              onSelected: (_) => setState(() => _selectedCategory = id),
              selectedColor: const Color(0xFFFFE6DC),
              backgroundColor: Colors.white,
              side: BorderSide(
                  color: selected
                      ? const Color(0xFFF1592A)
                      : const Color(0xFFEEE5DC)),
              labelStyle: TextStyle(
                  color: selected
                      ? const Color(0xFFF1592A)
                      : const Color(0xFF827A72),
                  fontSize: 11,
                  fontWeight: FontWeight.w800),
            );
          },
        ));
  }

  void _setQuantity(String id, int quantity) {
    setState(() {
      if (quantity <= 0) {
        _quantities.remove(id);
        _selectedOptions.remove(id);
      } else {
        _quantities[id] = quantity;
      }
    });
  }

  Widget _stepper(String id, int quantity, bool available,
          {VoidCallback? onChanged}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        decoration: BoxDecoration(
            color: const Color(0xFFFFF9F3),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: const Color(0xFFEEE5DC))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 30, height: 30),
            onPressed: quantity == 0
                ? null
                : () {
                    _setQuantity(id, quantity - 1);
                    onChanged?.call();
                  },
            icon: const Icon(Icons.remove_rounded,
                size: 17, color: Color(0xFF145C4C)),
          ),
          SizedBox(
              width: 22,
              child: Text(quantity.toString(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: Color(0xFF1F1C18), fontWeight: FontWeight.w900))),
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 30, height: 30),
            onPressed: !available
                ? null
                : () {
                    _setQuantity(id, quantity + 1);
                    onChanged?.call();
                  },
            icon: const Icon(Icons.add_rounded,
                size: 17, color: Color(0xFFF1592A)),
          ),
        ]),
      );

  Widget _productImage(Map<String, dynamic> product) {
    final images = product['images'] as List? ?? const [];
    String? imageUrl;
    for (final image in images.whereType<Map<String, dynamic>>()) {
      final candidate = image['image_url']?.toString();
      if (candidate != null && candidate.trim().isNotEmpty) {
        imageUrl = candidate.trim();
        break;
      }
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: 82,
        height: 82,
        child: imageUrl == null
            ? Container(
                color: const Color(0xFFFFF0E9),
                alignment: Alignment.center,
                child: const Icon(Icons.lunch_dining_rounded,
                    color: Color(0xFFF1592A), size: 34),
              )
            : Image.network(
                imageUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  color: const Color(0xFFFFF0E9),
                  alignment: Alignment.center,
                  child: const Icon(Icons.lunch_dining_rounded,
                      color: Color(0xFFF1592A), size: 34),
                ),
              ),
      ),
    );
  }

  Widget _newProductCard(Map<String, dynamic> product) {
    final id = product['id'].toString();
    final available = product['is_available'] == true;
    final quantity = _quantities[id] ?? 0;
    final options = (product['options'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final selected = _selectedOptions[id] ?? <String>{};
    final priceCents = _moneyCents(product['price']);
    final selectedExtrasCents = options
        .where((option) => selected.contains(option['id']?.toString()))
        .fold<int>(0, (sum, option) => sum + _moneyCents(option['extra_price']));
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(19),
          border: Border.all(color: const Color(0xFFEEE5DC))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _productImage(product),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(product['name_ar']?.toString() ?? 'صنف',
                    style: const TextStyle(
                        color: Color(0xFF1F1C18),
                        fontSize: 14,
                        fontWeight: FontWeight.w900)),
                if ((product['description_ar']?.toString() ?? '')
                    .isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(product['description_ar'].toString(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Color(0xFF827A72), fontSize: 10, height: 1.5)),
                ],
                const SizedBox(height: 7),
                Text(
                    _moneyLabel(priceCents + selectedExtrasCents) + ' ل.س',
                    style: const TextStyle(
                        color: Color(0xFF145C4C),
                        fontSize: 13,
                        fontWeight: FontWeight.w900)),
                if (selectedExtrasCents > 0)
                  const Text('السعر يشمل الإضافات المختارة',
                      style: TextStyle(
                          color: Color(0xFF827A72), fontSize: 9)),
              ])),
          if (!available)
            Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                    color: const Color(0xFFFFF0E9),
                    borderRadius: BorderRadius.circular(20)),
                child: const Text('غير متوفر',
                    style: TextStyle(
                        color: Color(0xFFF1592A),
                        fontSize: 9,
                        fontWeight: FontWeight.w800))),
        ]),
        if (options.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text('إضافات اختيارية',
              style: TextStyle(
                  color: Color(0xFF1F1C18),
                  fontSize: 11,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 5),
          Wrap(
              spacing: 6,
              runSpacing: 5,
              children: options.map((option) {
                final optionId = option['id'].toString();
                final isSelected = selected.contains(optionId);
                final extraCents = _moneyCents(option['extra_price']);
                return FilterChip(
                  selected: isSelected,
                  onSelected: !available
                      ? null
                      : (value) => setState(() {
                            final current = Set<String>.from(
                                _selectedOptions[id] ?? <String>{});
                            if (value) {
                              current.add(optionId);
                            } else {
                              current.remove(optionId);
                            }
                            _selectedOptions[id] = current;
                          }),
                  label: Text(
                      (option['option_name_ar']?.toString() ?? 'إضافة') +
                          ' +' +
                          _moneyLabel(extraCents)),
                  selectedColor: const Color(0xFFE7F1EB),
                  backgroundColor: const Color(0xFFFFF9F3),
                  side: BorderSide(
                      color: isSelected
                          ? const Color(0xFF145C4C)
                          : const Color(0xFFEEE5DC)),
                  labelStyle: TextStyle(
                      color: isSelected
                          ? const Color(0xFF145C4C)
                          : const Color(0xFF827A72),
                      fontSize: 10),
                );
              }).toList()),
        ],
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: Text(
                  quantity > 0
                      ? 'تمت الإضافة إلى السلة'
                      : 'اختار الكمية المناسبة',
                  style:
                      const TextStyle(color: Color(0xFF827A72), fontSize: 10))),
          if (quantity == 0)
            FilledButton.icon(
              onPressed:
                  !available ? null : () => setState(() => _quantities[id] = 1),
              icon: const Icon(Icons.add, size: 17),
              label: const Text('أضف'),
              style: FilledButton.styleFrom(
                  minimumSize: const Size(88, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12)),
            )
          else
            _stepper(id, quantity, available),
        ]),
      ]),
    );
  }

  Future<void> _showCart() async {
    if (_itemCount == 0) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFFFF9F3),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, refreshSheet) {
          final selected = _products
              .where((product) =>
                  (_quantities[product['id']?.toString()] ?? 0) > 0)
              .toList();
          return SafeArea(
              child: Padding(
            padding: EdgeInsets.fromLTRB(
                18, 12, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                      child: Container(
                          width: 42,
                          height: 4,
                          decoration: BoxDecoration(
                              color: const Color(0xFFEEE5DC),
                              borderRadius: BorderRadius.circular(8)))),
                  const SizedBox(height: 17),
                  Row(children: [
                    const Expanded(
                        child: Text('سلة طلبك',
                            style: TextStyle(
                                color: Color(0xFF1F1C18),
                                fontSize: 20,
                                fontWeight: FontWeight.w900))),
                    Text(_itemCount.toString() + ' أصناف',
                        style: const TextStyle(
                            color: Color(0xFF827A72), fontSize: 11)),
                  ]),
                  const SizedBox(height: 12),
                  Flexible(
                      child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: selected.length,
                    separatorBuilder: (_, __) =>
                        const Divider(color: Color(0xFFEEE5DC), height: 18),
                    itemBuilder: (_, index) {
                      final product = selected[index];
                      final id = product['id'].toString();
                      final quantity = _quantities[id] ?? 0;
                      final baseCents = _moneyCents(product['price']);
                      final chosen = _selectedOptions[id] ?? <String>{};
                      final extrasCents =
                          (product['options'] as List? ?? const [])
                              .whereType<Map<String, dynamic>>()
                              .where((option) =>
                                  chosen.contains(option['id']?.toString()))
                              .fold<int>(
                                  0,
                                  (sum, option) =>
                                      sum + _moneyCents(option['extra_price']));
                      return Row(children: [
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Text(product['name_ar']?.toString() ?? 'صنف',
                                  style: const TextStyle(
                                      color: Color(0xFF1F1C18),
                                      fontWeight: FontWeight.w800)),
                              const SizedBox(height: 4),
                              Text(
                                  _moneyLabel(
                                          (baseCents + extrasCents) * quantity) +
                                      ' ل.س',
                                  style: const TextStyle(
                                      color: Color(0xFF145C4C),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800)),
                            ])),
                        _stepper(id, quantity, true,
                            onChanged: () => refreshSheet(() {})),
                      ]);
                    },
                  )),
                  const SizedBox(height: 14),
                  _cartSummary(),
                  if (!_minimumOrderReached) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFEEE7),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'أضف ' + _moneyLabel(_remainingToMinimum) +
                            ' ل.س لإكمال الحد الأدنى للطلب (' +
                            _moneyLabel(_minimumOrderCents) + ' ل.س).',
                        style: const TextStyle(
                          color: Color(0xFFC9431F),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 13),
                  FilledButton(
                      onPressed: _itemCount == 0 ||
                              !_minimumOrderReached ||
                              _submitting
                          ? null
                          : () {
                              Navigator.pop(sheetContext);
                              _checkout();
                            },
                      child: Text(_minimumOrderReached
                          ? 'متابعة لإتمام الطلب'
                          : 'لم يصل الطلب للحد الأدنى')),
                ]),
          ));
        },
      ),
    );
  }

  Widget _cartSummary() {
    return Column(
      children: [
        _summaryRow('قيمة الطعام', _moneyLabel(_foodTotalCents)),
        const SizedBox(height: 7),
        _summaryRow(
          _restaurantPaysDelivery ? 'أجرة التوصيل (على المطعم)' : 'أجرة التوصيل',
          _restaurantPaysDelivery ? 'مجاني لك' : _moneyLabel(_deliveryFeeCents),
        ),
        const Divider(height: 18, color: Color(0xFFEEE5DC)),
        _summaryRow('الإجمالي المتوقع', _totalDue, strong: true),
      ],
    );
  }

  Widget _summaryRow(String label, String value, {bool strong = false}) {
    final style = TextStyle(
      color: strong ? const Color(0xFF1F1C18) : const Color(0xFF827A72),
      fontSize: strong ? 15 : 11,
      fontWeight: strong ? FontWeight.w900 : FontWeight.w600,
    );
    return Row(
      children: [
        Expanded(child: Text(label, style: style)),
        Text(value + (value == 'مجاني لك' ? '' : ' ل.س'), style: style),
      ],
    );
  }

  Future<void> _checkout() async {
    if (_itemCount == 0) return;
    if (!_minimumOrderReached) {
      setState(() => _error = 'الحد الأدنى للطلب هو ' +
          _moneyLabel(_minimumOrderCents) + ' ل.س. أضف ' +
          _moneyLabel(_remainingToMinimum) + ' ل.س للمتابعة.');
      return;
    }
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
                    OutlinedButton.icon(
                      onPressed: () async {
                        final point =
                            await Navigator.of(dialogContext).push<LatLng>(
                          MaterialPageRoute(
                            builder: (_) => WaselLocationPicker(
                              coveragePolygonGeoJson: widget
                                  .restaurant['zone_coverage_geojson']
                                  ?.toString(),
                              initialLatitude: double.tryParse(_lat.text) ??
                                  double.tryParse(widget
                                          .restaurant['zone_center_lat']
                                          ?.toString() ??
                                      ''),
                              initialLongitude: double.tryParse(_lng.text) ??
                                  double.tryParse(widget
                                          .restaurant['zone_center_lng']
                                          ?.toString() ??
                                      ''),
                              title: 'موقع استلام الطلب',
                            ),
                          ),
                        );
                        if (point != null) {
                          _lat.text = point.latitude.toStringAsFixed(7);
                          _lng.text = point.longitude.toStringAsFixed(7);
                          setState(() {});
                        }
                      },
                      icon: const Icon(Icons.map_outlined),
                      label: const Text('اختر موقع التسليم على الخريطة'),
                    ),
                    if (_lat.text.isNotEmpty && _lng.text.isNotEmpty)
                      Text('تم تحديد الموقع: ${_lat.text}, ${_lng.text}'),
                    if (_lat.text.isEmpty || _lng.text.isEmpty)
                      const Text(
                          'يجب تحديد موقع التسليم على الخريطة قبل إرسال الطلب.',
                          style: TextStyle(color: Colors.red)),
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
                    _cartSummary(),
                    if (!_minimumOrderReached)
                      Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          'المتبقي للحد الأدنى: ' +
                              _moneyLabel(_remainingToMinimum) + ' ل.س',
                          style: const TextStyle(
                            color: Color(0xFFC9431F),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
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
                if ((form.currentState?.validate() ?? false) &&
                    double.tryParse(_lat.text) != null &&
                    double.tryParse(_lng.text) != null) {
                  Navigator.pop(dialogContext, true);
                } else if (_lat.text.isEmpty || _lng.text.isEmpty) {
                  setState(
                      () => _error = 'حدد موقع التسليم على الخريطة أولاً.');
                }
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
    final rows = _visibleProducts;
    return Scaffold(
      backgroundColor: const Color(0xFFFFF9F3),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFFF9F3),
        title: const Text('قائمة الطعام',
            style: TextStyle(
                color: Color(0xFF1F1C18),
                fontSize: 16,
                fontWeight: FontWeight.w900)),
        actions: [
          IconButton(
              onPressed: _loadMenu,
              tooltip: 'تحديث',
              icon:
                  const Icon(Icons.refresh_rounded, color: Color(0xFF1F1C18))),
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFFF1592A)))
          : RefreshIndicator(
              color: const Color(0xFFF1592A),
              onRefresh: _loadMenu,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(child: _restaurantCover()),
                  SliverToBoxAdapter(child: _menuSearch()),
                  if (_categories.isNotEmpty)
                    SliverToBoxAdapter(child: _categoryBar()),
                  SliverToBoxAdapter(
                      child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 11),
                    child: Row(children: [
                      const Expanded(
                          child: Text('اختار اللي على مزاجك',
                              style: TextStyle(
                                  color: Color(0xFF1F1C18),
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900))),
                      Text(rows.length.toString() + ' أصناف',
                          style: const TextStyle(
                              color: Color(0xFF827A72), fontSize: 10)),
                    ]),
                  )),
                  if (_error != null)
                    SliverToBoxAdapter(
                        child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 5),
                      child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                              color: const Color(0xFFFFEEE7),
                              borderRadius: BorderRadius.circular(12)),
                          child: Text(_error!,
                              style: const TextStyle(
                                  color: Color(0xFFF1592A), fontSize: 11))),
                    )),
                  if (rows.isEmpty)
                    SliverToBoxAdapter(
                        child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(children: [
                        const Icon(Icons.menu_book_rounded,
                            color: Color(0xFFF1592A), size: 42),
                        const SizedBox(height: 12),
                        Text(
                            _products.isEmpty
                                ? 'القائمة لسه فارغة'
                                : 'ما لقينا نتيجة للبحث',
                            style: const TextStyle(
                                color: Color(0xFF1F1C18),
                                fontWeight: FontWeight.w900)),
                        const SizedBox(height: 6),
                        Text(
                            _products.isEmpty
                                ? 'المطعم ما أضاف أصنافاً متاحة حتى الآن.'
                                : 'جرّب البحث باسم صنف آخر.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                color: Color(0xFF827A72), fontSize: 11)),
                      ]),
                    ))
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
                      sliver: SliverList(
                          delegate: SliverChildBuilderDelegate(
                        (context, index) => _newProductCard(rows[index]),
                        childCount: rows.length,
                      )),
                    ),
                ],
              ),
            ),
      bottomNavigationBar: _itemCount == 0
          ? null
          : SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(top: BorderSide(color: Color(0xFFEEE5DC)))),
                child: Row(children: [
                  Expanded(
                      child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(_itemCount.toString() + ' أصناف في السلة',
                            style: const TextStyle(
                                color: Color(0xFF827A72), fontSize: 10)),
                        const SizedBox(height: 3),
                        Text(_totalDue + ' ل.س',
                            style: const TextStyle(
                                color: Color(0xFF1F1C18),
                                fontSize: 17,
                                fontWeight: FontWeight.w900)),
                        if (!_minimumOrderReached)
                          Text(
                            'باقي ' + _moneyLabel(_remainingToMinimum) +
                                ' ل.س للحد الأدنى',
                            style: const TextStyle(
                              color: Color(0xFFC9431F),
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ])),
                  FilledButton.icon(
                    onPressed: _submitting ? null : _showCart,
                    icon: const Icon(Icons.shopping_bag_outlined, size: 18),
                    label: const Text('إتمام الطلب'),
                    style: FilledButton.styleFrom(
                        minimumSize: const Size(140, 48)),
                  ),
                ]),
              ),
            ),
    );
  }
}
