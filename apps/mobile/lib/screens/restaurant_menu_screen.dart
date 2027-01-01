import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:maplibre/maplibre.dart';
import 'package:share_plus/share_plus.dart';

import '../api/wasel_api.dart';
import '../utils/currency.dart';
import '../widgets/wasel_maplibre_location_picker.dart';

class RestaurantMenuScreen extends StatefulWidget {
  const RestaurantMenuScreen({
    super.key,
    required this.api,
    required this.restaurant,
    this.onAuthenticationRequired,
  });
  final WaselApi api;
  final Map<String, dynamic> restaurant;
  final VoidCallback? onAuthenticationRequired;

  @override
  State<RestaurantMenuScreen> createState() => _RestaurantMenuScreenState();
}

class _RestaurantMenuScreenState extends State<RestaurantMenuScreen> {
  final Map<String, int> _quantities = {};
  final Map<String, Set<String>> _selectedOptions = {};
  final Map<String, String> _itemNotes = {};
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

  Future<void> _shareRestaurant() async {
    final name = widget.restaurant['name_ar']?.toString().trim();
    final address = widget.restaurant['address_text']?.toString().trim();
    final description = widget.restaurant['description_ar']?.toString().trim();
    final restaurantName = (name == null || name.isEmpty)
        ? 'مطعم على واصل'
        : name;
    final lines = <String>[
      'جرّب $restaurantName على تطبيق واصل | WASEL',
      if (address != null && address.isNotEmpty) 'العنوان: $address',
      if (description != null && description.isNotEmpty) description,
      'اطلب وجبتك بسهولة عبر واصل.',
    ];

    try {
      await SharePlus.instance.share(
        ShareParams(title: 'مشاركة $restaurantName', text: lines.join('\n')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذرت مشاركة بيانات المطعم حالياً.')),
      );
    }
  }

  Future<void> _loadMenu() async {
    try {
      final result = await widget.api.getRestaurantMenu(
        widget.restaurant['id'].toString(),
      );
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
    if (fractionText.length > 2 || (parts.length == 2 && fractionText.isEmpty))
      return 0;
    final fraction = int.tryParse(fractionText.padRight(2, '0')) ?? 0;
    return whole * 100 + fraction;
  }

  String _moneyLabel(int cents) {
    final whole = cents ~/ 100;
    final remainder = cents % 100;
    return formatSyp(
      remainder == 0
          ? whole
          : double.parse('$whole.${remainder.toString().padLeft(2, '0')}'),
      withSymbol: false,
    );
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

  int get _deliveryFeeCents => _moneyCents(widget.restaurant['delivery_fee']);

  bool get _restaurantPaysDelivery =>
      widget.restaurant['delivery_fee_paid_by'] == 'RESTAURANT';

  int get _customerDeliveryCents =>
      _restaurantPaysDelivery ? 0 : _deliveryFeeCents;

  int get _totalDueCents => _foodTotalCents + _customerDeliveryCents;

  bool get _minimumOrderReached => _foodTotalCents >= _minimumOrderCents;

  int get _remainingToMinimum =>
      (_minimumOrderCents - _foodTotalCents).clamp(0, 1 << 62).toInt();

  String get _totalDue => _moneyLabel(_totalDueCents);

  int get _itemCount =>
      _quantities.values.fold(0, (total, value) => total + value);

  List<Map<String, dynamic>> get _visibleProducts {
    final query = _query.trim().toLowerCase();
    return _products.where((product) {
      if (_selectedCategory != 'الكل' &&
          product['category_id']?.toString() != _selectedCategory)
        return false;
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
    final logo = widget.restaurant['logo_url']?.toString();
    final rating = double.tryParse(
      (widget.restaurant['rating_avg'] ?? widget.restaurant['rating'])
              ?.toString() ??
          '',
    );
    final etaMin = widget.restaurant['estimated_delivery_min']?.toString();
    final etaMax = widget.restaurant['estimated_delivery_max']?.toString();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(30),
            ),
            child: SizedBox(
              width: double.infinity,
              height: 270,
              child: image != null && image.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: image,
                      fit: BoxFit.cover,
                      placeholder: (_, __) => _coverFallback(),
                      errorWidget: (_, __, ___) => _coverFallback(),
                    )
                  : _coverFallback(),
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(30),
                ),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withOpacity(.25),
                    Colors.transparent,
                    const Color(0xFF0E4D3B).withOpacity(.92),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: 14,
            right: 16,
            child: Material(
              color: Colors.white.withOpacity(.92),
              shape: const CircleBorder(),
              child: IconButton(
                tooltip: 'رجوع',
                onPressed: () => Navigator.maybePop(context),
                icon: const Icon(
                  Icons.arrow_forward_rounded,
                  color: Color(0xFF1F1C18),
                ),
              ),
            ),
          ),
          Positioned(
            top: 14,
            left: 16,
            child: Material(
              color: Colors.white.withOpacity(.92),
              shape: const CircleBorder(),
              child: IconButton(
                tooltip: 'مشاركة المطعم',
                onPressed: _shareRestaurant,
                icon: const Icon(
                  Icons.share_outlined,
                  color: Color(0xFF1F1C18),
                ),
              ),
            ),
          ),
          Positioned(
            right: 20,
            left: 20,
            bottom: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(.17),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: Colors.white30),
                  ),
                  child: Text(
                    widget.restaurant['is_open_now'] == true
                        ? 'يستقبل الطلبات'
                        : 'تحقق من ساعات العمل',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  widget.restaurant['name_ar']?.toString() ?? 'المطعم',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 25,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                if ((widget.restaurant['description_ar']?.toString() ?? '')
                    .isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    widget.restaurant['description_ar'].toString(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 7,
                  children: [
                    if (rating != null)
                      _coverPill(
                        Icons.star_rounded,
                        '${rating.toStringAsFixed(1)} تقييم',
                      ),
                    if (etaMin != null && etaMax != null)
                      _coverPill(
                        Icons.schedule_rounded,
                        '$etaMin-$etaMax دقيقة',
                      ),
                    _coverPill(
                      Icons.delivery_dining_rounded,
                      _restaurantPaysDelivery
                          ? 'التوصيل مجاني'
                          : 'التوصيل ${_moneyLabel(_deliveryFeeCents)} ل.س',
                    ),
                    _coverPill(
                      Icons.shopping_bag_outlined,
                      'الحد الأدنى ${_moneyLabel(_minimumOrderCents)} ل.س',
                    ),
                  ],
                ),
              ],
            ),
          ),
          Positioned(
            bottom: -27,
            right: 22,
            child: Container(
              width: 66,
              height: 66,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: const Color(0xFFFAF8F5),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(.13),
                    blurRadius: 15,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: ClipOval(
                child: logo != null && logo.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: logo,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => _coverFallback(),
                      )
                    : _coverFallback(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _coverPill(IconData icon, String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(
      color: Colors.white.withOpacity(.16),
      borderRadius: BorderRadius.circular(30),
      border: Border.all(color: Colors.white24),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: Colors.white, size: 13),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    ),
  );

  Widget _coverFallback() => Container(
    color: const Color(0xFFFFE9DF),
    alignment: Alignment.center,
    child: const Icon(
      Icons.restaurant_rounded,
      color: Color(0xFFF25C2A),
      size: 60,
    ),
  );

  Widget _menuSearch() => Padding(
    padding: const EdgeInsets.fromLTRB(18, 17, 18, 12),
    child: TextField(
      controller: _search,
      onChanged: (value) => setState(() => _query = value),
      decoration: InputDecoration(
        hintText: 'ابحث عن أكلة أو صنف...',
        prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFF0E4D3B)),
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
          borderSide: const BorderSide(color: Color(0xFFEEE5DC)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: Color(0xFFEEE5DC)),
        ),
      ),
    ),
  );

  Widget _categoryBar() {
    final items = <Map<String, dynamic>>[
      {'id': 'الكل', 'name_ar': 'الأكثر مبيعاً'},
      ..._categories,
    ];
    return Container(
      height: 54,
      decoration: const BoxDecoration(
        color: Color(0xFFFAF8F5),
        border: Border(bottom: BorderSide(color: Color(0xFFEDE8E1))),
      ),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 23),
        itemBuilder: (_, index) {
          final item = items[index];
          final id = item['id']?.toString() ?? 'الكل';
          final selected = _selectedCategory == id;
          return InkWell(
            onTap: () => setState(() => _selectedCategory = id),
            child: Container(
              padding: const EdgeInsets.only(top: 15, bottom: 10),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: selected
                        ? const Color(0xFF0E4D3B)
                        : Colors.transparent,
                    width: 3,
                  ),
                ),
              ),
              child: Text(
                item['name_ar']?.toString() ?? 'قسم',
                style: TextStyle(
                  color: selected
                      ? const Color(0xFF0E4D3B)
                      : const Color(0xFF827A72),
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _setQuantity(String id, int quantity) {
    setState(() {
      if (quantity <= 0) {
        _quantities.remove(id);
        _selectedOptions.remove(id);
        _itemNotes.remove(id);
      } else {
        _quantities[id] = quantity;
      }
    });
  }

  Widget _stepper(
    String id,
    int quantity,
    bool available, {
    VoidCallback? onChanged,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
    decoration: BoxDecoration(
      color: const Color(0xFFFAF8F5),
      borderRadius: BorderRadius.circular(13),
      border: Border.all(color: const Color(0xFFEEE5DC)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: 30, height: 30),
          onPressed: quantity == 0
              ? null
              : () {
                  _setQuantity(id, quantity - 1);
                  onChanged?.call();
                },
          icon: const Icon(
            Icons.remove_rounded,
            size: 17,
            color: Color(0xFF0E4D3B),
          ),
        ),
        SizedBox(
          width: 22,
          child: Text(
            quantity.toString(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF1F1C18),
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: 30, height: 30),
          onPressed: !available
              ? null
              : () {
                  _setQuantity(id, quantity + 1);
                  onChanged?.call();
                },
          icon: const Icon(
            Icons.add_rounded,
            size: 17,
            color: Color(0xFFF25C2A),
          ),
        ),
      ],
    ),
  );

  String? _productImageUrl(Map<String, dynamic> product) {
    final images = product['images'] as List? ?? const [];
    for (final image in images.whereType<Map<String, dynamic>>()) {
      final candidate = image['image_url']?.toString().trim();
      if (candidate != null && candidate.isNotEmpty) return candidate;
    }
    return null;
  }

  Widget _productImage(Map<String, dynamic> product) {
    final imageUrl = _productImageUrl(product);
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: 104,
        height: 104,
        child: imageUrl == null
            ? Container(
                color: const Color(0xFFFFF0E9),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.lunch_dining_rounded,
                  color: Color(0xFFF25C2A),
                  size: 34,
                ),
              )
            : CachedNetworkImage(
                imageUrl: imageUrl,
                fit: BoxFit.cover,
                placeholder: (_, __) => Container(
                  color: const Color(0xFFFFF0E9),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.restaurant_rounded,
                    color: Color(0xFFF25C2A),
                    size: 30,
                  ),
                ),
                errorWidget: (_, __, ___) => Container(
                  color: const Color(0xFFFFF0E9),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.lunch_dining_rounded,
                    color: Color(0xFFF25C2A),
                    size: 34,
                  ),
                ),
              ),
      ),
    );
  }

  Widget _cartImage(Map<String, dynamic> product) {
    final imageUrl = _productImageUrl(product);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 58,
        height: 58,
        child: imageUrl == null
            ? Container(
                color: const Color(0xFFFFF0E9),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.lunch_dining_rounded,
                  color: Color(0xFFF25C2A),
                  size: 24,
                ),
              )
            : CachedNetworkImage(
                imageUrl: imageUrl,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => Container(
                  color: const Color(0xFFFFF0E9),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.lunch_dining_rounded,
                    color: Color(0xFFF25C2A),
                    size: 24,
                  ),
                ),
              ),
      ),
    );
  }

  Future<void> _showProductCustomization(Map<String, dynamic> product) async {
    final id = product['id'].toString();
    final options = (product['options'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();

    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ProductCustomizationSheet(
        product: product,
        options: options,
        initialSelectedOptions: _selectedOptions[id] ?? <String>{},
        initialNote: _itemNotes[id] ?? '',
        basePriceCents: _moneyCents(product['price']),
        moneyCents: _moneyCents,
        moneyLabel: _moneyLabel,
      ),
    );

    if (result == null || !mounted) return;
    setState(() {
      _selectedOptions[id] = Set<String>.from(
        (result['selectedOptions'] as List? ?? const []).whereType<String>().toList(),
      );
      _itemNotes[id] = (result['note'] as String? ?? '').trim();
      _quantities[id] = (_quantities[id] ?? 0) + 1;
    });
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
        .fold<int>(
          0,
          (sum, option) => sum + _moneyCents(option['extra_price']),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFEEE5DC)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1F1C18).withOpacity(.025),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _productImage(product),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product['name_ar']?.toString() ?? 'صنف',
                      style: const TextStyle(
                        color: Color(0xFF1F1C18),
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    if ((product['description_ar']?.toString() ?? '')
                        .isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        product['description_ar'].toString(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF827A72),
                          fontSize: 10,
                          height: 1.5,
                        ),
                      ),
                    ],
                    const SizedBox(height: 7),
                    Text(
                      _moneyLabel(priceCents + selectedExtrasCents) + ' ل.س',
                      style: const TextStyle(
                        color: Color(0xFF0E4D3B),
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    if (selectedExtrasCents > 0)
                      const Text(
                        'السعر يشمل الإضافات المختارة',
                        style: TextStyle(color: Color(0xFF827A72), fontSize: 9),
                      ),
                  ],
                ),
              ),
              if (!available)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF0E9),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'غير متوفر',
                    style: TextStyle(
                      color: Color(0xFFF25C2A),
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
          if (options.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(
                  Icons.tune_rounded,
                  color: Color(0xFF0E4D3B),
                  size: 15,
                ),
                const SizedBox(width: 6),
                Text(
                  '${options.length} إضافات متاحة للتخصيص',
                  style: const TextStyle(
                    color: Color(0xFF0E4D3B),
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                if (selected.isNotEmpty)
                  Text(
                    'تم اختيار ${selected.length}',
                    style: const TextStyle(
                      color: Color(0xFF827A72),
                      fontSize: 9,
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  quantity > 0
                      ? 'تمت الإضافة إلى السلة'
                      : 'اختار الكمية المناسبة',
                  style: const TextStyle(
                    color: Color(0xFF827A72),
                    fontSize: 10,
                  ),
                ),
              ),
              if (quantity == 0)
                FilledButton.icon(
                  onPressed: !available
                      ? null
                      : () => _showProductCustomization(product),
                  icon: const Icon(Icons.add, size: 17),
                  label: const Text('تخصيص وإضافة'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(120, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                )
              else
                _stepper(id, quantity, available),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showCart() async {
    if (_itemCount == 0) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFFAF8F5),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .92,
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, refreshSheet) {
          final selected = _products
              .where(
                (product) => (_quantities[product['id']?.toString()] ?? 0) > 0,
              )
              .toList();
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                18,
                12,
                18,
                18 + MediaQuery.of(context).viewInsets.bottom,
              ),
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
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  const SizedBox(height: 17),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'سلة طلبك',
                          style: TextStyle(
                            color: Color(0xFF1F1C18),
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      Text(
                        _itemCount.toString() + ' أصناف',
                        style: const TextStyle(
                          color: Color(0xFF827A72),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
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
                                .where(
                                  (option) =>
                                      chosen.contains(option['id']?.toString()),
                                )
                                .fold<int>(
                                  0,
                                  (sum, option) =>
                                      sum + _moneyCents(option['extra_price']),
                                );
                        return Row(
                          children: [
                            _cartImage(product),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    product['name_ar']?.toString() ?? 'صنف',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFF1F1C18),
                                      fontWeight: FontWeight.w900,
                                      fontSize: 12,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _moneyLabel(
                                          (baseCents + extrasCents) * quantity,
                                        ) +
                                        ' ل.س',
                                    style: const TextStyle(
                                      color: Color(0xFF0E4D3B),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  if ((_itemNotes[id] ?? '').isNotEmpty)
                                    Text(
                                      _itemNotes[id]!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Color(0xFF827A72),
                                        fontSize: 9,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            _stepper(
                              id,
                              quantity,
                              true,
                              onChanged: () => refreshSheet(() {}),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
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
                        'أضف ' +
                            _moneyLabel(_remainingToMinimum) +
                            ' ل.س لإكمال الحد الأدنى للطلب (' +
                            _moneyLabel(_minimumOrderCents) +
                            ' ل.س).',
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
                    onPressed:
                        _itemCount == 0 || !_minimumOrderReached || _submitting
                        ? null
                        : () {
                            Navigator.pop(sheetContext);
                            _checkout();
                          },
                    child: Text(
                      _minimumOrderReached
                          ? 'متابعة لإتمام الطلب'
                          : 'لم يصل الطلب للحد الأدنى',
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _cartSummary() {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: const Color(0xFFEDE8E1)),
      ),
      child: Column(
        children: [
          _summaryRow('قيمة الطعام', _moneyLabel(_foodTotalCents)),
          const SizedBox(height: 9),
          _summaryRow(
            _restaurantPaysDelivery
                ? 'أجرة التوصيل (على المطعم)'
                : 'أجرة التوصيل',
            _restaurantPaysDelivery
                ? 'مجاني لك'
                : _moneyLabel(_deliveryFeeCents),
          ),
          const Divider(height: 21, color: Color(0xFFEDE8E1)),
          _summaryRow('الإجمالي المتوقع', _totalDue, strong: true),
        ],
      ),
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
    if (widget.api.session == null) {
      final onAuthenticationRequired = widget.onAuthenticationRequired;
      if (onAuthenticationRequired != null) {
        onAuthenticationRequired();
      } else {
        setState(() => _error = 'سجّل الدخول قبل إتمام الطلب.');
      }
      return;
    }
    if (!_minimumOrderReached) {
      setState(
        () => _error =
            'الحد الأدنى للطلب هو ' +
            _moneyLabel(_minimumOrderCents) +
            ' ل.س. أضف ' +
            _moneyLabel(_remainingToMinimum) +
            ' ل.س للمتابعة.',
      );
      return;
    }
    if (widget.restaurant['zone_id'] == null) {
      setState(
        () => _error = 'هذا المطعم لم يُربط بمنطقة خدمة بعد. تواصل مع الإدارة.',
      );
      return;
    }
    final form = GlobalKey<FormState>();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFFFAF8F5),
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          title: const Text('إتمام الطلب'),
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
                      decoration: const InputDecoration(
                        labelText: 'عنوان التسليم بالتفصيل',
                        prefixIcon: Icon(Icons.location_on_outlined),
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? 'العنوان مطلوب'
                          : null,
                    ),
                    TextFormField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.start,
                      decoration: const InputDecoration(
                        labelText: 'رقم الهاتف للتواصل',
                        prefixIcon: Icon(Icons.phone_outlined),
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? 'رقم الهاتف مطلوب'
                          : null,
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final point = await Navigator.of(dialogContext)
                            .push<Geographic>(
                              MaterialPageRoute(
                                builder: (_) => WaselMapLibreLocationPicker(
                                  lookup:
                                      WaselSupabaseMapLookup.fromEnvironment(),
                                  coveragePolygonGeoJson: widget
                                      .restaurant['zone_coverage_geojson']
                                      ?.toString(),
                                  initialLatitude:
                                      double.tryParse(_lat.text) ??
                                      double.tryParse(
                                        widget.restaurant['zone_center_lat']
                                                ?.toString() ??
                                            '',
                                      ),
                                  initialLongitude:
                                      double.tryParse(_lng.text) ??
                                      double.tryParse(
                                        widget.restaurant['zone_center_lng']
                                                ?.toString() ??
                                            '',
                                      ),
                                  title: 'موقع استلام الطلب',
                                ),
                              ),
                            );
                        if (point != null) {
                          _lat.text = point.lat.toStringAsFixed(7);
                          _lng.text = point.lon.toStringAsFixed(7);
                          setState(() {});
                        }
                      },
                      icon: const Icon(Icons.map_outlined),
                      label: const Text('اختر موقع التسليم على الخريطة'),
                    ),
                    if (_lat.text.isNotEmpty && _lng.text.isNotEmpty)
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text('تم تحديد الموقع: ${_lat.text}, ${_lng.text}'),
                      ),
                    if (_lat.text.isEmpty || _lng.text.isEmpty)
                      const Text(
                        'يجب تحديد موقع التسليم على الخريطة قبل إرسال الطلب.',
                        style: TextStyle(color: Colors.red),
                      ),
                    TextFormField(
                      controller: _notes,
                      decoration: const InputDecoration(
                        labelText: 'ملاحظات للسائق (اختياري)',
                      ),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'أدخل إحداثيات موقع التسليم. سيتحقق الخادم من وقوع الموقع داخل منطقة الخدمة.',
                    ),
                    const SizedBox(height: 8),
                    _cartSummary(),
                    if (!_minimumOrderReached)
                      Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          'المتبقي للحد الأدنى: ' +
                              _moneyLabel(_remainingToMinimum) +
                              ' ل.س',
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
              child: const Text('رجوع'),
            ),
            FilledButton(
              onPressed: () {
                if ((form.currentState?.validate() ?? false) &&
                    double.tryParse(_lat.text) != null &&
                    double.tryParse(_lng.text) != null) {
                  Navigator.pop(dialogContext, true);
                } else if (_lat.text.isEmpty || _lng.text.isEmpty) {
                  setState(
                    () => _error = 'حدد موقع التسليم على الخريطة أولاً.',
                  );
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
          .map(
            (entry) => {
              'productId': entry.key,
              'quantity': entry.value,
              'selectedOptionIds': (_selectedOptions[entry.key] ?? <String>{})
                  .toList(),
              'itemNotes': _itemNotes[entry.key] ?? '',
            },
          )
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
          content: Text(
            'تم إرسال الطلب ' +
                (order['orderNumber']?.toString() ?? '') +
                ' إلى المطعم.',
          ),
        ),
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
      backgroundColor: const Color(0xFFFAF8F5),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF8F5),
        title: const Text(
          'قائمة الطعام',
          style: TextStyle(
            color: Color(0xFF1F1C18),
            fontSize: 16,
            fontWeight: FontWeight.w900,
          ),
        ),
        actions: [
          IconButton(
            onPressed: _loadMenu,
            tooltip: 'تحديث',
            icon: const Icon(Icons.refresh_rounded, color: Color(0xFF1F1C18)),
          ),
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFFF25C2A)),
            )
          : RefreshIndicator(
              color: const Color(0xFFF25C2A),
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
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'اختار اللي على مزاجك',
                              style: TextStyle(
                                color: Color(0xFF1F1C18),
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          Text(
                            rows.length.toString() + ' أصناف',
                            style: const TextStyle(
                              color: Color(0xFF827A72),
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_error != null)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 5,
                        ),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFEEE7),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            _error!,
                            style: const TextStyle(
                              color: Color(0xFFF25C2A),
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (rows.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          children: [
                            const Icon(
                              Icons.menu_book_rounded,
                              color: Color(0xFFF25C2A),
                              size: 42,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _products.isEmpty
                                  ? 'القائمة لسه فارغة'
                                  : 'ما لقينا نتيجة للبحث',
                              style: const TextStyle(
                                color: Color(0xFF1F1C18),
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _products.isEmpty
                                  ? 'المطعم ما أضاف أصنافاً متاحة حتى الآن.'
                                  : 'جرّب البحث باسم صنف آخر.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Color(0xFF827A72),
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, index) => _newProductCard(rows[index]),
                          childCount: rows.length,
                        ),
                      ),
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
                  border: Border(top: BorderSide(color: Color(0xFFEEE5DC))),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _itemCount.toString() + ' أصناف في السلة',
                            style: const TextStyle(
                              color: Color(0xFF827A72),
                              fontSize: 10,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _totalDue + ' ل.س',
                            style: const TextStyle(
                              color: Color(0xFF1F1C18),
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          if (!_minimumOrderReached)
                            Text(
                              'باقي ' +
                                  _moneyLabel(_remainingToMinimum) +
                                  ' ل.س للحد الأدنى',
                              style: const TextStyle(
                                color: Color(0xFFC9431F),
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _submitting ? null : _showCart,
                      icon: const Icon(Icons.shopping_bag_outlined, size: 18),
                      label: const Text('إتمام الطلب'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(140, 48),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _ProductCustomizationSheet extends StatefulWidget {
  const _ProductCustomizationSheet({
    required this.product,
    required this.options,
    required this.initialSelectedOptions,
    required this.initialNote,
    required this.basePriceCents,
    required this.moneyCents,
    required this.moneyLabel,
  });

  final Map<String, dynamic> product;
  final List<Map<String, dynamic>> options;
  final Set<String> initialSelectedOptions;
  final String initialNote;
  final int basePriceCents;
  final int Function(dynamic) moneyCents;
  final String Function(int) moneyLabel;

  @override
  State<_ProductCustomizationSheet> createState() =>
      _ProductCustomizationSheetState();
}

class _ProductCustomizationSheetState
    extends State<_ProductCustomizationSheet> {
  late final TextEditingController _noteController;
  late final Set<String> _selectedOptions;

  @override
  void initState() {
    super.initState();
    _noteController = TextEditingController(text: widget.initialNote);
    _selectedOptions = Set<String>.from(widget.initialSelectedOptions);
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  int get _totalCents {
    final extras = widget.options
        .where((option) => _selectedOptions.contains(option['id']?.toString()))
        .fold<int>(
          0,
          (sum, option) => sum + widget.moneyCents(option['extra_price']),
        );
    return widget.basePriceCents + extras;
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final imageUrl = (product['images'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((image) => image['image_url']?.toString().trim())
        .whereType<String>()
        .firstWhere((url) => url.isNotEmpty, orElse: () => '');

    return SafeArea(
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .9,
        ),
        decoration: const BoxDecoration(
          color: Color(0xFFFAF8F5),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 11, bottom: 8),
              child: Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD8D3CB),
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            if (imageUrl.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox(
                    height: 156,
                    child: CachedNetworkImage(
                      imageUrl: imageUrl,
                      fit: BoxFit.cover,
                      placeholder: (_, __) => Container(
                        color: const Color(0xFFEFE9E1),
                        child: const Icon(
                          Icons.restaurant_rounded,
                          color: Color(0xFF0E4D3B),
                          size: 34,
                        ),
                      ),
                      errorWidget: (_, __, ___) => Container(
                        color: const Color(0xFFEFE9E1),
                        child: const Icon(
                          Icons.restaurant_rounded,
                          color: Color(0xFF0E4D3B),
                          size: 34,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 15, 20, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product['name_ar']?.toString() ?? 'الصنف',
                    style: const TextStyle(
                      color: Color(0xFF1F1C18),
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  if ((product['description_ar']?.toString() ?? '')
                      .trim()
                      .isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(
                      product['description_ar'].toString(),
                      style: const TextStyle(
                        color: Color(0xFF827A72),
                        fontSize: 11,
                        height: 1.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                children: [
                  if (widget.options.isNotEmpty) ...[
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'إضافات اختيارية',
                            style: TextStyle(
                              color: Color(0xFF1F1C18),
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEAF2ED),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Text(
                            'اختياري',
                            style: TextStyle(
                              color: Color(0xFF0E4D3B),
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    ...widget.options.map((option) {
                      final optionId = option['id']?.toString() ?? '';
                      final checked = _selectedOptions.contains(optionId);
                      final price = widget.moneyCents(option['extra_price']);
                      return Container(
                        margin: const EdgeInsets.only(bottom: 7),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: checked
                                ? const Color(0xFF0E4D3B)
                                : const Color(0xFFEDE8E1),
                          ),
                        ),
                        child: CheckboxListTile(
                          value: checked,
                          onChanged: (value) {
                            setState(() {
                              if (value == true) {
                                _selectedOptions.add(optionId);
                              } else {
                                _selectedOptions.remove(optionId);
                              }
                            });
                          },
                          activeColor: const Color(0xFFF25C2A),
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 11,
                          ),
                          title: Text(
                            option['option_name_ar']?.toString() ?? 'إضافة',
                            style: const TextStyle(
                              color: Color(0xFF1F1C18),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            '+${widget.moneyLabel(price)} ل.س',
                            style: const TextStyle(
                              color: Color(0xFF827A72),
                              fontSize: 10,
                            ),
                          ),
                        ),
                      );
                    }),
                  ] else
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: const Color(0xFFEDE8E1)),
                      ),
                      child: const Text(
                        'لا توجد إضافات لهذا الصنف حالياً.',
                        style: TextStyle(
                          color: Color(0xFF827A72),
                          fontSize: 11,
                        ),
                      ),
                    ),
                  const SizedBox(height: 9),
                  const Text(
                    'ملاحظات خاصة للمطبخ',
                    style: TextStyle(
                      color: Color(0xFF1F1C18),
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 7),
                  TextField(
                    controller: _noteController,
                    maxLines: 2,
                    decoration: InputDecoration(
                      hintText: 'مثال: بدون بصل، زيادة خبز...',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(13),
                        borderSide: const BorderSide(color: Color(0xFFEDE8E1)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(13),
                        borderSide: const BorderSide(color: Color(0xFFEDE8E1)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFEDE8E1))),
              ),
              child: FilledButton(
                onPressed: () {
                  Navigator.of(context).pop(<String, dynamic>{
                    'selectedOptions': _selectedOptions.toList(),
                    'note': _noteController.text.trim(),
                  });
                },
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  backgroundColor: const Color(0xFFF25C2A),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                ),
                child: Text(
                  'أضف إلى السلة • ${widget.moneyLabel(_totalCents)} ل.س',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
