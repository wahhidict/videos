import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../api/wasel_api.dart';
import '../utils/currency.dart';
import '../widgets/wasel_logo.dart';
import 'restaurant_menu_screen.dart';
import 'order_tracking_screen.dart';

class CustomerHomeScreen extends StatefulWidget {
  const CustomerHomeScreen({
    super.key,
    required this.api,
    required this.session,
    this.onLogout,
    this.onRequireAuth,
  });

  final WaselApi api;
  final AuthSession? session;
  final VoidCallback? onLogout;
  final VoidCallback? onRequireAuth;

  @override
  State<CustomerHomeScreen> createState() => _CustomerHomeScreenState();
}

class _CustomerHomeScreenState extends State<CustomerHomeScreen> {
  static const orange = Color(0xFFF25C2A);
  static const pine = Color(0xFF0E4D3B);
  static const ink = Color(0xFF1F1C18);
  static const muted = Color(0xFF827A72);
  static const cream = Color(0xFFFAF8F5);
  static const line = Color(0xFFEEE5DC);

  final _search = TextEditingController();
  final _homeScrollController = ScrollController();
  final _restaurantSectionKey = GlobalKey();
  List<Map<String, dynamic>> _restaurants = [];
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _promotions = [];
  Set<String> _favoriteRestaurantIds = <String>{};
  Timer? _orderRefreshTimer;
  List<Map<String, dynamic>> _serviceZones = [];
  List<Map<String, dynamic>> _orders = [];
  int _tab = 0;
  bool _loading = true;
  bool _ordersLoading = false;
  bool _openOnly = false;
  String _sortMode = 'recommended';
  String _query = '';
  String? _selectedCategoryName;
  String _selectedCity = 'دمشق';
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadRestaurants();
    _restoreFavorites();
    if (widget.session != null) {
      _orderRefreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        if (mounted && _tab == 3 && widget.session != null) {
          _loadOrders(silent: true);
        }
      });
    }
  }

  @override
  void dispose() {
    _orderRefreshTimer?.cancel();
    _search.dispose();
    _homeScrollController.dispose();
    super.dispose();
  }

  List<String> get _availableCities {
    final cities = <String>{'دمشق'};
    for (final zone in _serviceZones) {
      final city = zone['city_name']?.toString().trim();
      if (city != null && city.isNotEmpty) cities.add(city);
    }
    for (final restaurant in _restaurants) {
      final city = restaurant['city_name']?.toString().trim();
      if (city != null && city.isNotEmpty) cities.add(city);
    }
    return cities.toList()..sort((a, b) {
      if (a == 'دمشق') return -1;
      if (b == 'دمشق') return 1;
      return a.compareTo(b);
    });
  }

  double _amount(dynamic value) =>
      double.tryParse(value?.toString() ?? '') ?? 0;

  List<Map<String, dynamic>> get _visibleRestaurants {
    final q = _query.trim().toLowerCase();
    final rows = _restaurants.where((r) {
      final city = r['city_name']?.toString().trim();
      if ((city == null || city.isEmpty ? 'دمشق' : city) != _selectedCity) {
        return false;
      }
      if (_openOnly && r['is_open_now'] != true) return false;
      if (_selectedCategoryName != null) {
        final restaurantId = r['id']?.toString();
        final hasCategory = _categories.any((category) =>
            category['restaurant_id']?.toString() == restaurantId &&
            category['name_ar']?.toString() == _selectedCategoryName);
        if (!hasCategory) return false;
      }
      if (q.isEmpty) return true;
      final fields = [r['name_ar'], r['description_ar'], r['address_text']];
      return fields.any((v) => (v?.toString().toLowerCase() ?? '').contains(q));
    }).toList();

    rows.sort((a, b) {
      switch (_sortMode) {
        case 'delivery_fee':
          final aFee = a['delivery_fee_paid_by'] == 'RESTAURANT'
              ? 0.0
              : _amount(a['delivery_fee']);
          final bFee = b['delivery_fee_paid_by'] == 'RESTAURANT'
              ? 0.0
              : _amount(b['delivery_fee']);
          return aFee.compareTo(bFee);
        case 'minimum_order':
          return _amount(a['min_order_amount'])
              .compareTo(_amount(b['min_order_amount']));
        default:
          return 0;
      }
    });
    return rows;
  }

  Future<void> _loadRestaurants() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.api.listRestaurants();
      final restaurantIds = rows
          .map((row) => row['id']?.toString())
          .whereType<String>()
          .toList();
      List<Map<String, dynamic>> categories = [];
      List<Map<String, dynamic>> promotions = [];
      try {
        categories = await widget.api.listCustomerCategories(restaurantIds);
      } catch (_) {
        categories = [];
      }
      try {
        promotions = await widget.api.listActivePromotions();
      } catch (_) {
        promotions = [];
      }
      List<Map<String, dynamic>> zones = [];
      try {
        zones = await widget.api.listServiceZones();
      } catch (_) {
        // Restaurant browsing remains available if zone metadata is temporarily unavailable.
      }
      if (mounted) {
        setState(() {
          _restaurants = rows;
          _categories = categories;
          _promotions = promotions;
          _serviceZones = zones;
        });
      }
    } on WaselApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted)
        setState(
          () => _error = 'تعذر تحميل المطاعم. تحقق من اتصالك بالإنترنت.',
        );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _restoreFavorites() async {
    final ids = await widget.api.loadFavoriteRestaurantIds();
    if (mounted) setState(() => _favoriteRestaurantIds = ids);
  }

  Future<void> _toggleFavorite(Map<String, dynamic> restaurant) async {
    final id = restaurant['id']?.toString();
    if (id == null || id.isEmpty) return;
    final next = Set<String>.from(_favoriteRestaurantIds);
    final removed = !next.add(id);
    if (removed) next.remove(id);
    setState(() => _favoriteRestaurantIds = next);
    try {
      await widget.api.saveFavoriteRestaurantIds(next);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (removed) {
          _favoriteRestaurantIds.add(id);
        } else {
          _favoriteRestaurantIds.remove(id);
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر حفظ المفضلة على هذا الجهاز.')),
      );
    }
  }

  List<Map<String, dynamic>> get _favoriteRestaurants => _restaurants
      .where(
        (restaurant) =>
            _favoriteRestaurantIds.contains(restaurant['id']?.toString()),
      )
      .toList();

  bool _hasRestaurantOffer(Map<String, dynamic> restaurant) {
    final discount = _amount(
      restaurant['discount_percent'] ??
          restaurant['discount_percentage'] ??
          restaurant['offer_percent'],
    );
    final offerTitle = restaurant['offer_title']?.toString().trim() ?? '';
    return restaurant['delivery_fee_paid_by'] == 'RESTAURANT' ||
        discount > 0 ||
        offerTitle.isNotEmpty;
  }

  List<Map<String, dynamic>> get _offerRestaurants =>
      _restaurants.where(_hasRestaurantOffer).toList();

  Future<void> _loadOrders({bool silent = false}) async {
    if (widget.session == null) return;
    if (!silent && mounted) setState(() => _ordersLoading = true);
    try {
      final rows = await widget.api.listOrders();
      if (mounted) setState(() => _orders = rows);
    } on WaselApiException catch (e) {
      if (mounted && !silent) setState(() => _error = e.message);
    } catch (_) {
      if (mounted && !silent) {
        setState(() => _error = 'تعذر تحميل طلباتك حالياً.');
      }
    } finally {
      if (mounted && !silent) setState(() => _ordersLoading = false);
    }
  }

  void _selectTab(int tab) {
    setState(() => _tab = tab);
    if (tab == 3 &&
        widget.session != null &&
        _orders.isEmpty &&
        !_ordersLoading) {
      _loadOrders();
    }
  }

  Future<void> _openOrderTracking(Map<String, dynamic> order) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => OrderTrackingScreen(api: widget.api, order: order),
      ),
    );
    if (mounted) _loadOrders(silent: true);
  }

  Future<void> _openRestaurant(Map<String, dynamic> restaurant) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => RestaurantMenuScreen(
          api: widget.api,
          restaurant: restaurant,
          onAuthenticationRequired: widget.onRequireAuth,
        ),
      ),
    );
    if (changed == true) _loadOrders();
  }

  String _status(String value) {
    const labels = {
      'PENDING': 'بانتظار المطعم',
      'ACCEPTED': 'تم قبول الطلب',
      'PREPARING': 'قيد التحضير',
      'READY': 'جاهز للاستلام',
      'DRIVER_ASSIGNED': 'بانتظار السائق',
      'DRIVER_ACCEPTED': 'السائق قبل الطلب',
      'PICKED_UP': 'تم الاستلام',
      'ON_THE_WAY': 'في الطريق إليك',
      'DELIVERED': 'تم التسليم',
      'CANCELLED': 'ملغي',
      'REJECTED': 'مرفوض',
    };
    return labels[value] ?? 'قيد المتابعة';
  }

  Widget _header() => Container(
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 34),
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [Color(0xFF0E4D3B), Color(0xFF083B30)],
      ),
      borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const WaselLogoMark(size: 42),
            const SizedBox(width: 9),
            const Expanded(
              child: Text(
                'واصل | WASEL',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            Material(
              color: Colors.white.withOpacity(.12),
              shape: const CircleBorder(),
              child: IconButton(
                tooltip: 'حسابي',
                onPressed: () => _selectTab(4),
                icon: const Icon(
                  Icons.person_outline_rounded,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 17),
        InkWell(
          onTap: _showCityPicker,
          borderRadius: BorderRadius.circular(14),
          child: Row(
            children: [
              const Icon(
                Icons.location_on_rounded,
                color: Color(0xFFF2A93B),
                size: 18,
              ),
              const SizedBox(width: 7),
              const Text(
                'التوصيل إلى',
                style: TextStyle(color: Colors.white70, fontSize: 11),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  _selectedCity,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const Icon(
                Icons.keyboard_arrow_down_rounded,
                color: Colors.white70,
                size: 18,
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Future<void> _showCityPicker() async {
    final cities = _availableCities;
    if (cities.isEmpty) return;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: cream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'اختر مدينة التوصيل',
                style: TextStyle(
                  color: ink,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 12),
              ...cities.map(
                (city) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    city == _selectedCity
                        ? Icons.radio_button_checked
                        : Icons.location_on_outlined,
                    color: city == _selectedCity ? orange : pine,
                  ),
                  title: Text(city),
                  trailing: city == _selectedCity
                      ? const Icon(Icons.check_rounded, color: orange)
                      : null,
                  onTap: () {
                    setState(() {
                      _selectedCity = city;
                      _openOnly = false;
                    });
                    Navigator.pop(sheetContext);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _scrollToRestaurants() async {
    final target = _restaurantSectionKey.currentContext;
    if (target == null) return;
    await Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      alignment: .06,
    );
  }

  Widget _hero() {
    return Container(
      height: 190,
      margin: const EdgeInsets.fromLTRB(18, 2, 18, 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(25),
        boxShadow: [
          BoxShadow(
            color: ink.withOpacity(.12),
            blurRadius: 22,
            offset: const Offset(0, 9),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(25),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CachedNetworkImage(
              imageUrl: 'https://images.unsplash.com/photo-1544025162-d76694265947?auto=format&fit=crop&w=1400&q=85',
              fit: BoxFit.cover,
              placeholder: (_, __) => Container(color: pine),
              errorWidget: (_, __, ___) => Container(
                color: pine,
                child: const Icon(
                  Icons.restaurant_rounded,
                  color: Colors.white54,
                  size: 52,
                ),
              ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerRight,
                  end: Alignment.centerLeft,
                  colors: [Color(0xE9000000), Color(0x16000000)],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: orange,
                      borderRadius: BorderRadius.circular(30),
                    ),
                    child: const Text(
                      'من مطاعم دمشق',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    'نكهة المشاوي\nعلى مزاجك',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      height: 1.08,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: _scrollToRestaurants,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: orange,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        'استكشف المطاعم',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _categoriesStrip() {
    final names = _categories
        .map((category) => category['name_ar']?.toString().trim() ?? '')
        .where((name) => name.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    const icons = {
      'برجر': '🍔', 'بيتزا': '🍕', 'حلويات': '🧁',
      'شاورما': '🌯', 'مشاوي': '🍢', 'مشروبات': '🥤',
    };
    final items = <String>['الكل', ...names];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 13),
          child: Text('التصنيفات', style: TextStyle(color: ink, fontSize: 19, fontWeight: FontWeight.w900)),
        ),
        SizedBox(
          height: 92,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 17),
            itemBuilder: (_, index) {
              final name = items[index];
              final selected = _selectedCategoryName == (name == 'الكل' ? null : name);
              return InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => setState(() => _selectedCategoryName = name == 'الكل' ? null : name),
                child: SizedBox(
                  width: 65,
                  child: Column(
                    children: [
                      Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          color: selected ? const Color(0xFFEAF2ED) : Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: selected ? pine : line, width: selected ? 1.5 : 1),
                        ),
                        alignment: Alignment.center,
                        child: Text(icons[name] ?? (name == 'الكل' ? '✦' : '🍽️'), style: const TextStyle(fontSize: 25)),
                      ),
                      const SizedBox(height: 6),
                      Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: selected ? pine : muted, fontSize: 10, fontWeight: selected ? FontWeight.w900 : FontWeight.w700)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _searchBox() => Transform.translate(
    offset: const Offset(0, -18),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(17),
          boxShadow: [
            BoxShadow(
              color: ink.withOpacity(.10),
              blurRadius: 22,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: TextField(
          controller: _search,
          onChanged: (value) => setState(() => _query = value),
          decoration: InputDecoration(
            hintText: 'ابحث عن مطعم أو أكلة...',
            prefixIcon: const Icon(
              Icons.search_rounded,
              color: Color(0xFF0E4D3B),
              size: 23,
            ),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    onPressed: () {
                      _search.clear();
                      setState(() => _query = '');
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 17,
            ),
            hintStyle: const TextStyle(color: muted, fontSize: 13),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(17),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(17),
              borderSide: const BorderSide(color: Color(0xFFEDE8E1)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(17),
              borderSide: const BorderSide(color: pine, width: 1.3),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _restaurantCard(Map<String, dynamic> r) {
    final closed =
        r['is_open_now'] != true || r['is_temporarily_closed'] == true;
    final image = (r['cover_image_url'] ?? r['logo_url'])?.toString();
    final freeDelivery = r['delivery_fee_paid_by'] == 'RESTAURANT';
    final rating = double.tryParse(
      (r['rating_avg'] ?? r['rating'])?.toString() ?? '',
    );
    final ratingCount = int.tryParse(r['rating_count']?.toString() ?? '') ?? 0;
    final etaMin = int.tryParse(
      (r['estimated_delivery_min'] ?? r['delivery_eta_min'])?.toString() ?? '',
    );
    final etaMax = int.tryParse(
      (r['estimated_delivery_max'] ?? r['delivery_eta_max'])?.toString() ?? '',
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 17),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(23),
        border: Border.all(color: line),
        boxShadow: [
          BoxShadow(
            color: ink.withOpacity(.035),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(23),
          onTap: () => _openRestaurant(r),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(22),
                ),
                child: SizedBox(
                  height: 178,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      image != null && image.isNotEmpty
                          ? CachedNetworkImage(
                              imageUrl: image,
                              fit: BoxFit.cover,
                              placeholder: (_, __) => _imageFallback(),
                              errorWidget: (_, __, ___) => _imageFallback(),
                            )
                          : _imageFallback(),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black38,
                              Colors.transparent,
                              Colors.black26,
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        top: 12,
                        right: 12,
                        child: _imageBadge(
                          closed
                              ? (r['is_temporarily_closed'] == true
                                    ? 'مغلق مؤقتاً'
                                    : 'خارج ساعات العمل')
                              : 'مفتوح الآن',
                          color: closed
                              ? Colors.white
                              : const Color(0xFFEAF3EF),
                          textColor: closed ? orange : pine,
                          icon: closed
                              ? Icons.schedule_rounded
                              : Icons.check_circle_rounded,
                        ),
                      ),
                      Positioned(
                        top: 52,
                        left: 12,
                        child: Material(
                          color: Colors.white.withOpacity(.96),
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => _toggleFavorite(r),
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Icon(
                                _favoriteRestaurantIds.contains(
                                      r['id']?.toString(),
                                    )
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                color: orange,
                                size: 18,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (rating != null && ratingCount > 0)
                        Positioned(
                          top: 12,
                          left: 12,
                          child: _imageBadge(
                            rating.toStringAsFixed(1),
                            color: Colors.white,
                            textColor: ink,
                            icon: Icons.star_rounded,
                            iconColor: const Color(0xFFF2A93B),
                          ),
                        ),
                      if (etaMin != null &&
                          etaMax != null &&
                          etaMin > 0 &&
                          etaMax >= etaMin)
                        Positioned(
                          bottom: 12,
                          left: 12,
                          child: _imageBadge(
                            '$etaMin–$etaMax دقيقة',
                            color: Colors.white,
                            textColor: ink,
                            icon: Icons.delivery_dining_rounded,
                          ),
                        ),
                      if (freeDelivery)
                        Positioned(
                          bottom: 12,
                          right: 12,
                          child: _imageBadge(
                            'التوصيل على المطعم',
                            color: const Color(0xFFF2A93B),
                            textColor: ink,
                            icon: Icons.local_shipping_outlined,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(15, 14, 15, 15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            r['name_ar']?.toString() ?? 'مطعم',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: ink,
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Icon(
                          Icons.arrow_back_ios_new_rounded,
                          color: orange,
                          size: 14,
                        ),
                      ],
                    ),
                    if ((r['description_ar']?.toString() ?? '')
                        .trim()
                        .isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        r['description_ar'].toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: muted, fontSize: 11),
                      ),
                    ],
                    if ((r['address_text']?.toString() ?? '')
                        .trim()
                        .isNotEmpty) ...[
                      const SizedBox(height: 7),
                      Row(
                        children: [
                          const Icon(
                            Icons.location_on_outlined,
                            color: muted,
                            size: 14,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              r['address_text'].toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: muted,
                                fontSize: 10,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        _infoPill(
                          Icons.delivery_dining_rounded,
                          freeDelivery
                              ? 'توصيل مجاني'
                              : formatSyp(r['delivery_fee']),
                          freeDelivery ? pine : muted,
                        ),
                        _infoPill(
                          Icons.shopping_bag_outlined,
                          'الحد الأدنى ${formatSyp(r['min_order_amount'])}',
                          muted,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _imageBadge(
    String label, {
    required Color color,
    required Color textColor,
    required IconData icon,
    Color? iconColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Colors.white.withOpacity(.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: iconColor ?? textColor, size: 13),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: textColor,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoPill(IconData icon, String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: color.withOpacity(.08),
      borderRadius: BorderRadius.circular(30),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 5),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: color,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );

  Widget _sortMenu() => PopupMenuButton<String>(
    tooltip: 'ترتيب المطاعم',
    initialValue: _sortMode,
    onSelected: (value) => setState(() => _sortMode = value),
    itemBuilder: (_) => const [
      PopupMenuItem(value: 'recommended', child: Text('الترتيب الافتراضي')),
      PopupMenuItem(value: 'delivery_fee', child: Text('الأقل بأجرة التوصيل')),
      PopupMenuItem(value: 'minimum_order', child: Text('الأقل بالحد الأدنى')),
    ],
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.swap_vert_rounded, size: 17, color: pine),
          SizedBox(width: 5),
          Text(
            'ترتيب',
            style: TextStyle(
              color: ink,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _imageFallback() => Container(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [Color(0xFF145C4C), Color(0xFF1D7561)],
      ),
    ),
    child: Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: -34,
          top: -38,
          child: Container(
            width: 142,
            height: 142,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withOpacity(.06),
            ),
          ),
        ),
        Positioned(
          right: -24,
          bottom: -62,
          child: Container(
            width: 164,
            height: 164,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withOpacity(.08),
                width: 18,
              ),
            ),
          ),
        ),
        Center(
          child: Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(.13),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white.withOpacity(.18)),
            ),
            child: const Icon(
              Icons.restaurant_rounded,
              size: 37,
              color: Colors.white,
            ),
          ),
        ),
      ],
    ),
  );

  String _restaurantCountLabel(int count) {
    if (count == 0) return 'لا توجد مطاعم';
    if (count == 1) return 'مطعم واحد';
    if (count == 2) return 'مطعمان';
    if (count >= 3 && count <= 10) return '$count مطاعم';
    return '$count مطعماً';
  }

  Widget _featuredRestaurants(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final featured = [...rows]
      ..sort((a, b) {
        final aRating = _amount(a['rating_avg'] ?? a['rating']);
        final bRating = _amount(b['rating_avg'] ?? b['rating']);
        return bRating.compareTo(aRating);
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 7, 20, 12),
          child: Text(
            'اختيارات تستحق التجربة',
            style: TextStyle(
              color: ink,
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        SizedBox(
          height: 226,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            scrollDirection: Axis.horizontal,
            itemCount: featured.take(8).length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, index) {
              final restaurant = featured[index];
              final image =
                  (restaurant['cover_image_url'] ?? restaurant['logo_url'])
                      ?.toString();
              final rating = double.tryParse(
                (restaurant['rating_avg'] ?? restaurant['rating'])
                        ?.toString() ??
                    '',
              );
              final isFavorite = _favoriteRestaurantIds.contains(
                restaurant['id']?.toString(),
              );
              return SizedBox(
                width: 196,
                child: Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _openRestaurant(restaurant),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: 124,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              image != null && image.isNotEmpty
                                  ? CachedNetworkImage(
                                      imageUrl: image,
                                      fit: BoxFit.cover,
                                      placeholder: (_, __) => _imageFallback(),
                                      errorWidget: (_, __, ___) =>
                                          _imageFallback(),
                                    )
                                  : _imageFallback(),
                              Positioned(
                                top: 8,
                                left: 8,
                                child: Material(
                                  color: Colors.white.withOpacity(.94),
                                  shape: const CircleBorder(),
                                  child: InkWell(
                                    customBorder: const CircleBorder(),
                                    onTap: () => _toggleFavorite(restaurant),
                                    child: Padding(
                                      padding: const EdgeInsets.all(7),
                                      child: Icon(
                                        isFavorite
                                            ? Icons.favorite_rounded
                                            : Icons.favorite_border_rounded,
                                        color: orange,
                                        size: 16,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (rating != null)
                                Positioned(
                                  right: 8,
                                  top: 8,
                                  child: _imageBadge(
                                    rating.toStringAsFixed(1),
                                    color: Colors.white,
                                    textColor: ink,
                                    icon: Icons.star_rounded,
                                    iconColor: const Color(0xFFF2A93B),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(11, 10, 11, 9),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                restaurant['name_ar']?.toString() ?? 'مطعم',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: ink,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Icon(
                                    restaurant['delivery_fee_paid_by'] ==
                                            'RESTAURANT'
                                        ? Icons.local_shipping_rounded
                                        : Icons.schedule_rounded,
                                    color: pine,
                                    size: 13,
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      restaurant['delivery_fee_paid_by'] ==
                                              'RESTAURANT'
                                          ? 'التوصيل على المطعم'
                                          : 'اطلب الآن',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: muted,
                                        fontSize: 9,
                                      ),
                                    ),
                                  ),
                                  const Icon(
                                    Icons.arrow_back_rounded,
                                    color: orange,
                                    size: 14,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 14),
      ],
    );
  }

  Widget _home() {
    final rows = _visibleRestaurants;
    return RefreshIndicator(
      color: orange,
      onRefresh: _loadRestaurants,
      child: ListView(
        controller: _homeScrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          _header(),
          _searchBox(),
          _categoriesStrip(),
          _hero(),
          _featuredRestaurants(rows),
          Padding(
            key: _restaurantSectionKey,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'اختر مدينة التوصيل',
                    style: TextStyle(
                      color: ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                Text('سوريا', style: TextStyle(color: muted, fontSize: 10)),
              ],
            ),
          ),
          SizedBox(
            height: 43,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              scrollDirection: Axis.horizontal,
              itemCount: _availableCities.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, index) {
                final city = _availableCities[index];
                final selected = _selectedCity == city;
                return ChoiceChip(
                  label: Text(city),
                  selected: selected,
                  onSelected: (_) => setState(() {
                    _selectedCity = city;
                    _openOnly = false;
                  }),
                  selectedColor: const Color(0xFFFFE8DE),
                  backgroundColor: Colors.white,
                  side: BorderSide(color: selected ? orange : line),
                  labelStyle: TextStyle(
                    color: selected ? orange : muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'الأكثر طلباً في $_selectedCity',
                    style: const TextStyle(
                      color: ink,
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                Text(
                  _restaurantCountLabel(rows.length),
                  style: const TextStyle(
                    color: muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('الكل'),
                  selected: !_openOnly,
                  onSelected: (_) => setState(() => _openOnly = false),
                  selectedColor: const Color(0xFFFFE8DE),
                ),
                ChoiceChip(
                  label: const Text('مفتوح الآن'),
                  selected: _openOnly,
                  onSelected: (_) => setState(() => _openOnly = true),
                  selectedColor: const Color(0xFFE5F1EB),
                ),
                _sortMenu(),
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: _notice(_error!),
            ),
          if (_loading && _restaurants.isEmpty)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator(color: orange)),
            )
          else if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 35),
              child: _empty(
                _restaurants.isEmpty
                    ? Icons.storefront_outlined
                    : Icons.search_off_rounded,
                _restaurants.isEmpty
                    ? 'ما في مطاعم نشطة حالياً'
                    : (_query.trim().isEmpty
                          ? 'ما في مطاعم في $_selectedCity حالياً'
                          : 'ما لقينا نتيجة للبحث'),
                _restaurants.isEmpty
                    ? 'أول ما تنضم المطاعم وتبدأ استقبال الطلبات رح تظهر هون.'
                    : (_query.trim().isEmpty
                          ? 'اختر مدينة أخرى أو ارجع لاحقاً عند انضمام مطاعم جديدة.'
                          : 'جرّب اسم مطعم آخر أو امسح البحث.'),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(children: rows.map(_restaurantCard).toList()),
            ),
        ],
      ),
    );
  }

  Widget _orderTimeline(Map<String, dynamic> order) {
    final rawHistory = order['status_history'];
    final history = rawHistory is List
        ? rawHistory
              .whereType<Map>()
              .map((event) => Map<String, dynamic>.from(event))
              .toList()
        : <Map<String, dynamic>>[];
    final currentStatus = order['status']?.toString() ?? '';
    if (history.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(
          'الحالة الحالية: ${_status(currentStatus)}',
          style: const TextStyle(color: muted, fontSize: 11),
        ),
      );
    }

    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 8),
      leading: const Icon(Icons.route_rounded, color: pine, size: 19),
      title: const Text(
        'تتبّع مراحل الطلب',
        style: TextStyle(color: ink, fontSize: 12, fontWeight: FontWeight.w800),
      ),
      subtitle: Text(
        '${history.length} تحديثات مسجلة',
        style: const TextStyle(color: muted, fontSize: 10),
      ),
      children: history.map((event) {
        final status = event['to_status']?.toString() ?? '';
        final note = event['note']?.toString();
        final date = DateTime.tryParse(event['created_at']?.toString() ?? '');
        final timeLabel = date == null
            ? ''
            : '${date.toLocal().day.toString().padLeft(2, '0')}/'
                  '${date.toLocal().month.toString().padLeft(2, '0')} '
                  '${date.toLocal().hour.toString().padLeft(2, '0')}:'
                  '${date.toLocal().minute.toString().padLeft(2, '0')}';
        final terminal =
            status == 'DELIVERED' ||
            status == 'CANCELLED' ||
            status == 'REJECTED';
        return Padding(
          padding: const EdgeInsets.only(bottom: 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 9,
                height: 9,
                margin: const EdgeInsets.only(top: 5, left: 10),
                decoration: BoxDecoration(
                  color: terminal ? pine : orange,
                  shape: BoxShape.circle,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _status(status),
                            style: const TextStyle(
                              color: ink,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (timeLabel.isNotEmpty)
                          Text(
                            timeLabel,
                            style: const TextStyle(color: muted, fontSize: 9),
                          ),
                      ],
                    ),
                    if (note != null && note.trim().isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        note,
                        style: const TextStyle(
                          color: muted,
                          fontSize: 10,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _guestAccessCard({
    required IconData icon,
    required String title,
    required String detail,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 25, 22, 22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: line),
      ),
      child: Column(
        children: [
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              color: const Color(0xFFEAF3EF),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(icon, color: pine, size: 30),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: ink,
              fontSize: 17,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            detail,
            textAlign: TextAlign.center,
            style: const TextStyle(color: muted, fontSize: 11, height: 1.7),
          ),
          const SizedBox(height: 17),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: widget.onRequireAuth,
              child: const Text('تسجيل الدخول أو إنشاء حساب'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _favoritesPage() {
    final favorites = _favoriteRestaurants;
    return RefreshIndicator(
      color: orange,
      onRefresh: _loadRestaurants,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 30),
        children: [
          const Text(
            'المفضلة',
            style: TextStyle(
              color: ink,
              fontSize: 24,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'مطاعمك التي اخترتها لتصل إليها بسرعة',
            style: TextStyle(color: muted, fontSize: 12),
          ),
          const SizedBox(height: 20),
          if (_loading && _restaurants.isEmpty)
            const Center(child: CircularProgressIndicator(color: orange))
          else if (favorites.isEmpty)
            _empty(
              Icons.favorite_border_rounded,
              'قائمتك فارغة حالياً',
              'اضغط على القلب في بطاقة أي مطعم لإضافته إلى المفضلة. ستبقى اختياراتك محفوظة على هذا الجهاز.',
            )
          else
            ...favorites.map(_restaurantCard),
        ],
      ),
    );
  }

  Widget _offersPage() {
    final offers = _promotions;
    return RefreshIndicator(
      color: orange,
      onRefresh: _loadRestaurants,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 30),
        children: [
          const Text('العروض والمزايا', style: TextStyle(color: ink, fontSize: 24, fontWeight: FontWeight.w900)),
          const SizedBox(height: 5),
          const Text('العروض المعتمدة والسارية من مطاعم واصل', style: TextStyle(color: muted, fontSize: 12)),
          const SizedBox(height: 18),
          if (offers.isEmpty)
            _empty(Icons.local_offer_outlined, 'لا توجد عروض سارية حالياً',
              'ستظهر هنا العروض التي اعتمدتها الإدارة ضمن فترة صلاحيتها.')
          else
            ...offers.map((offer) {
              final title = offer['title_ar']?.toString() ?? 'عرض من واصل';
              final details = offer['details_ar']?.toString() ?? '';
              final discount = offer['discount_label']?.toString() ?? '';
              final restaurant = offer['restaurant_name_ar']?.toString() ?? 'مطعم مشارك';
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        const Icon(Icons.local_offer_rounded, color: orange),
                        const SizedBox(width: 9),
                        Expanded(child: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900))),
                        if (discount.isNotEmpty) Chip(label: Text(discount), visualDensity: VisualDensity.compact),
                      ]),
                      if (details.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(details, style: const TextStyle(color: muted, height: 1.5)),
                      ],
                      const SizedBox(height: 10),
                      Text('من $restaurant', style: const TextStyle(color: pine, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _ordersPage() {
    if (widget.session == null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 30),
        children: [
          const Text(
            'طلباتي',
            style: TextStyle(
              color: ink,
              fontSize: 24,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'تابع طلباتك من مكان واحد',
            style: TextStyle(color: muted, fontSize: 12),
          ),
          const SizedBox(height: 22),
          _guestAccessCard(
            icon: Icons.receipt_long_outlined,
            title: 'طلبك أقرب مما تتوقع',
            detail: 'سجّل الدخول حتى تتمكن من إرسال الطلبات ومتابعة حالتها وحفظ سجل مشترياتك.',
          ),
        ],
      );
    }

    return RefreshIndicator(
      color: orange,
      onRefresh: () => _loadOrders(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 30),
        children: [
          const Text(
            'طلباتي',
            style: TextStyle(
              color: ink,
              fontSize: 24,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'تابع حالة طلباتك السابقة والحالية',
            style: TextStyle(color: muted, fontSize: 12),
          ),
          const SizedBox(height: 20),
          if (_ordersLoading)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator(color: orange)),
            )
          else if (_orders.isEmpty)
            _empty(
              Icons.receipt_long_outlined,
              'لسه ما عندك طلبات',
              'لما تطلب من أحد المطاعم، رح تلاقي تفاصيل طلبك هون.',
            )
          else
            ..._orders.map((order) {
              final status = order['status']?.toString() ?? '';
              final color = status == 'DELIVERED'
                  ? pine
                  : (status == 'CANCELLED' || status == 'REJECTED'
                        ? orange
                        : const Color(0xFFB47A20));
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            order['order_number']?.toString() ?? 'طلب',
                            style: const TextStyle(
                              color: ink,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: color.withOpacity(.10),
                            borderRadius: BorderRadius.circular(30),
                          ),
                          child: Text(
                            _status(status),
                            style: TextStyle(
                              color: color,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 13),
                    Row(
                      children: [
                        const Icon(
                          Icons.payments_outlined,
                          size: 17,
                          color: pine,
                        ),
                        const SizedBox(width: 6),
                        const Text(
                          'المبلغ المطلوب',
                          style: TextStyle(color: muted, fontSize: 11),
                        ),
                        const Spacer(),
                        Text(
                          formatSyp(order['total_customer_due']),
                          style: const TextStyle(
                            color: ink,
                            fontWeight: FontWeight.w900,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _orderTimeline(order),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () => _openOrderTracking(order),
                      icon: const Icon(Icons.route_rounded, size: 17),
                      label: Text(
                        status == 'DELIVERED' ||
                                status == 'CANCELLED' ||
                                status == 'REJECTED'
                            ? 'تفاصيل الطلب'
                            : 'تتبّع الطلب',
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                        foregroundColor: pine,
                        side: const BorderSide(color: Color(0xFFD9E7DF)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _accountPage() {
    final currentSession = widget.session;
    if (currentSession == null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 25, 20, 30),
        children: [
          const Text(
            'حسابي',
            style: TextStyle(
              color: ink,
              fontSize: 24,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 18),
          _guestAccessCard(
            icon: Icons.person_outline_rounded,
            title: 'أهلاً بك في واصل',
            detail: 'تستطيع تصفّح المطاعم والقوائم كزائر. سجّل الدخول عند رغبتك بإتمام الطلب.',
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 25, 20, 30),
      children: [
        const Text(
          'حسابي',
          style: TextStyle(
            color: ink,
            fontSize: 24,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: line),
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF3EF),
                  borderRadius: BorderRadius.circular(17),
                ),
                child: const Icon(
                  Icons.person_outline_rounded,
                  color: pine,
                  size: 28,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'حساب الزبون',
                      style: TextStyle(color: ink, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      currentSession.email,
                      style: const TextStyle(color: muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        ListTile(
          leading: const Icon(Icons.receipt_long_outlined, color: pine),
          title: const Text('طلباتي'),
          trailing: const Icon(Icons.chevron_left),
          onTap: () => _selectTab(3),
        ),
        const Divider(height: 1),
        ListTile(
          leading: const Icon(Icons.storefront_outlined, color: pine),
          title: const Text('تصفح المطاعم'),
          trailing: const Icon(Icons.chevron_left),
          onTap: () => _selectTab(0),
        ),
        const SizedBox(height: 18),
        OutlinedButton.icon(
          onPressed: widget.onLogout,
          icon: const Icon(Icons.logout_rounded),
          label: const Text('تسجيل الخروج'),
          style: OutlinedButton.styleFrom(
            foregroundColor: orange,
            side: const BorderSide(color: Color(0xFFF2C8B8)),
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),
      ],
    );
  }

  Widget _empty(IconData icon, String title, String detail) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 30),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: line),
    ),
    child: Column(
      children: [
        Container(
          width: 62,
          height: 62,
          decoration: BoxDecoration(
            color: const Color(0xFFFFEEE7),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Icon(icon, color: orange, size: 30),
        ),
        const SizedBox(height: 13),
        Text(
          title,
          style: const TextStyle(
            color: ink,
            fontSize: 15,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 7),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: const TextStyle(color: muted, fontSize: 11, height: 1.7),
        ),
      ],
    ),
  );

  Widget _notice(String message) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: orange.withOpacity(.08),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(message, style: const TextStyle(color: orange, fontSize: 11)),
  );

  @override
  Widget build(BuildContext context) {
    final body = switch (_tab) {
      0 => _home(),
      1 => _favoritesPage(),
      2 => _offersPage(),
      3 => _ordersPage(),
      _ => _accountPage(),
    };
    return Scaffold(
      backgroundColor: cream,
      body: SafeArea(child: body),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _selectTab,
        backgroundColor: Colors.white,
        indicatorColor: const Color(0xFFFFE8DE),
        elevation: 8,
        height: 68,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'الرئيسية',
          ),
          NavigationDestination(
            icon: Icon(Icons.favorite_border_rounded),
            selectedIcon: Icon(Icons.favorite_rounded),
            label: 'المفضلة',
          ),
          NavigationDestination(
            icon: Icon(Icons.local_offer_outlined),
            selectedIcon: Icon(Icons.local_offer_rounded),
            label: 'العروض',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long_rounded),
            label: 'طلباتي',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'حسابي',
          ),
        ],
      ),
    );
  }
}
