import 'dart:async';

import 'package:flutter/material.dart';
import 'package:maplibre/maplibre.dart' hide ImageSource;

class WaselDemoScreen extends StatefulWidget {
  const WaselDemoScreen({super.key});
  @override
  State<WaselDemoScreen> createState() => _WaselDemoScreenState();
}

class _WaselDemoScreenState extends State<WaselDemoScreen> {
  static const _green = Color(0xFF0E4D3B);
  static const _orange = Color(0xFFF25C2A);
  static const _cream = Color(0xFFFAF8F5);
  static const _ink = Color(0xFF1F1C18);
  static const _muted = Color(0xFF827A72);
  static const _mapStyle = 'assets/maps/wasel-damascus-style.json';

  // Demonstration-only coordinates inside the currently available Damascus basemap. No real user GPS is read.
  static const _restaurant = Geographic(lon: 36.2762, lat: 33.5125);
  static const _customer = Geographic(lon: 36.2890, lat: 33.5070);
  static const _route = <Geographic>[
    Geographic(lon: 36.2762, lat: 33.5125),
    Geographic(lon: 36.2784, lat: 33.5117),
    Geographic(lon: 36.2808, lat: 33.5108),
    Geographic(lon: 36.2831, lat: 33.5097),
    Geographic(lon: 36.2860, lat: 33.5081),
    Geographic(lon: 36.2890, lat: 33.5070),
  ];

  final _name = TextEditingController(text: 'ضيف واصل');
  Timer? _timer;
  String _role = 'CUSTOMER';
  String _stage = 'BROWSE';
  String _restaurantName = 'مطعم النبك';
  final String _dish = 'وجبة شاورما عربي';
  int _quantity = 1;
  int _stageIndex = 0;
  int _routeIndex = 0;

  static const _stages = [
    ('تم إرسال الطلب', 'وصل طلبك للمطعم التجريبي'),
    ('المطعم قبل الطلب', 'المطبخ بدأ بتحضير الوجبة'),
    ('الطلب جاهز', 'الكابتن متجه لاستلام الطلب'),
    ('استلم الكابتن الطلب', 'الكابتن بدأ رحلته إليك'),
    ('الكابتن بالطريق إليك', 'تابع حركة الموتور على الخريطة'),
    ('تم التسليم', 'صحتين وعافية! اكتملت التجربة'),
  ];

  @override
  void dispose() {
    _timer?.cancel();
    _name.dispose();
    super.dispose();
  }

  void _startOrder() {
    setState(() {
      _stage = 'ORDER';
      _stageIndex = 0;
      _routeIndex = 0;
    });
  }

  void _advance() {
    if (_stageIndex < _stages.length - 1) {
      setState(() {
        _stageIndex++;
        if (_stageIndex >= 3) _role = 'DRIVER';
      });
      if (_stageIndex == 3) _startMovement();
    } else {
      setState(() {
        _stage = 'DONE';
        _timer?.cancel();
      });
    }
  }

  void _startMovement() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 900), (_) {
      if (!mounted || _routeIndex >= _route.length - 1) {
        _timer?.cancel();
        return;
      }
      setState(() => _routeIndex++);
    });
  }

  void _switchRole(String role) {
    setState(() => _role = role);
    if (role == 'DRIVER' && _stage == 'ORDER' && _stageIndex < 3) {
      setState(() => _stageIndex = 3);
      _startMovement();
    }
  }

  Geographic get _driverPoint {
    return _route[_routeIndex.clamp(0, _route.length - 1).toInt()];
  }

  Widget _pill(String text, {Color color = _green}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
    decoration: BoxDecoration(
      color: color.withOpacity(.10),
      borderRadius: BorderRadius.circular(30),
    ),
    child: Text(
      text,
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800),
    ),
  );

  Widget _mapCard() {
    final driver = _driverPoint;
    final moving = _stageIndex >= 3;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFEDE8E1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.map_outlined, color: _green),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'خريطة التوصيل التجريبية',
                  style: TextStyle(fontWeight: FontWeight.w900, color: _ink),
                ),
              ),
              _pill('محاكاة مباشرة', color: _orange),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              height: 310,
              child: MapLibreMap(
                options: MapOptions(
                  style: MapStyle.asset(_mapStyle),
                  initCamera: CameraUpdate.position(
                    center: const Geographic(lon: 36.2820, lat: 33.5100),
                    zoom: 14.2,
                  ),
                  minZoom: 10,
                  maxZoom: 18,
                  maxPitch: const PitchLimit.fixed(0),
                  movements: MapMovements(pitch: false, rotate: false),
                  loadColor: const Color(0xFFF4F6F8),
                ),
                layers: [
                  PolylineLayer(
                    polylines: [Feature(geometry: LineString.from(_route))],
                    color: const .literal(_green),
                    width: const .literal(5),
                  ),
                  MarkerLayer(
                    points: [Feature(geometry: Point(_restaurant))],
                    icon: const .iconData(
                      Icons.restaurant_rounded,
                      color: _green,
                      size: 38,
                    ),
                    iconAnchor: const .literal(IconAnchor.bottom),
                  ),
                  MarkerLayer(
                    points: [Feature(geometry: Point(_customer))],
                    icon: const .iconData(
                      Icons.location_on_rounded,
                      color: _orange,
                      size: 42,
                    ),
                    iconAnchor: const .literal(IconAnchor.bottom),
                  ),
                  if (moving)
                    MarkerLayer(
                      points: [Feature(geometry: Point(driver))],
                      icon: const .iconData(
                        Icons.delivery_dining_rounded,
                        color: _orange,
                        size: 48,
                      ),
                      iconAnchor: const .literal(IconAnchor.center),
                    ),
                ],
                children: const [SourceAttribution(keepExpanded: true)],
              ),
            ),
          ),
          const SizedBox(height: 9),
          const Wrap(
            spacing: 14,
            runSpacing: 7,
            children: [
              _Legend(color: _green, icon: Icons.restaurant, label: 'المطعم'),
              _Legend(color: _orange, icon: Icons.location_on, label: 'الزبون'),
              _Legend(
                color: _orange,
                icon: Icons.delivery_dining,
                label: 'موتور السائق',
              ),
            ],
          ),
          const SizedBox(height: 5),
          const Text(
            'المواقع ومسار الحركة افتراضية داخل دمشق وليست GPS حقيقياً.',
            style: TextStyle(color: _muted, fontSize: 10),
          ),
        ],
      ),
    );
  }

  Widget _header() => Container(
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        colors: [_green, Color(0xFF083B30)],
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
      ),
      borderRadius: BorderRadius.vertical(bottom: Radius.circular(26)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(
              Icons.delivery_dining_rounded,
              color: Color(0xFFF2A93B),
              size: 32,
            ),
            const SizedBox(width: 9),
            const Expanded(
              child: Text(
                'واصل | تجربة حية',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            IconButton(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close, color: Colors.white),
            ),
          ],
        ),
        const SizedBox(height: 5),
        const Text(
          'بيانات وهمية • لا دفع • لا طلبات حقيقية • لا تأثير على النظام الأساسي',
          style: TextStyle(color: Colors.white70, fontSize: 10),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _roleButton(
                'CUSTOMER',
                'واجهة الزبون',
                Icons.person_outline,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _roleButton(
                'DRIVER',
                'واجهة السائق',
                Icons.delivery_dining,
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _roleButton(String role, String label, IconData icon) =>
      OutlinedButton.icon(
        onPressed: () => _switchRole(role),
        icon: Icon(icon, size: 17),
        label: Text(
          label,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: _role == role ? _green : Colors.white,
          backgroundColor: _role == role
              ? Colors.white
              : Colors.white.withOpacity(.10),
          side: BorderSide(color: Colors.white.withOpacity(.35)),
          minimumSize: const Size(0, 42),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
        ),
      );

  Widget _customerBody() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'أهلاً بك في واصل 👋',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w900,
                color: _ink,
              ),
            ),
            const SizedBox(height: 5),
            const Text(
              'اختر مطعماً تجريبياً واطلب وجبتك خلال ثوانٍ.',
              style: TextStyle(color: _muted, fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'اسم تجريبي',
                prefixIcon: Icon(Icons.person_outline),
              ),
            ),
          ],
        ),
      ),
      _restaurantCard(
        'مطعم النبك',
        'شاورما • مشاوي • وجبات سريعة',
        '⭐ 4.8  •  15–25 دقيقة',
      ),
      _restaurantCard(
        'بيتزا البلد',
        'بيتزا • فطائر • مقبلات',
        '⭐ 4.7  •  20–30 دقيقة',
      ),
      _restaurantCard(
        'برغر المحطة',
        'برغر • بطاطا • مشروبات',
        '⭐ 4.6  •  15–20 دقيقة',
      ),
      if (_stage == 'BROWSE') _mapCard() else _orderPanel(),
    ],
  );

  Widget _restaurantCard(String name, String subtitle, String meta) => Card(
    margin: const EdgeInsets.fromLTRB(16, 7, 16, 7),
    child: ListTile(
      leading: Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: const Color(0xFFFFEEE8),
          borderRadius: BorderRadius.circular(15),
        ),
        child: const Icon(Icons.restaurant_menu, color: _orange, size: 28),
      ),
      title: Text(
        name,
        style: const TextStyle(fontWeight: FontWeight.w900, color: _ink),
      ),
      subtitle: Text(
        '$subtitle\n$meta',
        style: const TextStyle(fontSize: 10, height: 1.6, color: _muted),
      ),
      isThreeLine: true,
      trailing: const Icon(Icons.chevron_left, color: _green),
      onTap: () => setState(() {
        _restaurantName = name;
        _stage = 'MENU';
      }),
    ),
  );

  Widget _menuBody() => Padding(
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _restaurantName,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: _ink,
          ),
        ),
        const Text('قائمة طعام تجريبية', style: TextStyle(color: _muted)),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(Icons.lunch_dining, color: _orange, size: 34),
            title: Text(
              _dish,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: const Text('لحم أو دجاج • ثوم • مخلل • بطاطا'),
            trailing: const Text(
              '35,000 ل.س',
              style: TextStyle(
                fontWeight: FontWeight.w900,
                color: _green,
                fontSize: 11,
              ),
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              onPressed: _quantity > 1
                  ? () => setState(() => _quantity--)
                  : null,
              icon: const Icon(Icons.remove_circle_outline),
            ),
            Text(
              '$_quantity',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
            ),
            IconButton(
              onPressed: () => setState(() => _quantity++),
              icon: const Icon(Icons.add_circle_outline),
            ),
          ],
        ),
        const Text(
          'عنوان تجريبي: دمشق – وسط المدينة',
          textAlign: TextAlign.center,
          style: TextStyle(color: _muted),
        ),
        const SizedBox(height: 15),
        FilledButton.icon(
          onPressed: _startOrder,
          icon: const Icon(Icons.shopping_bag_outlined),
          label: const Text('تأكيد الطلب التجريبي'),
        ),
        TextButton(
          onPressed: () => setState(() => _stage = 'BROWSE'),
          child: const Text('رجوع للمطاعم'),
        ),
      ],
    ),
  );

  Widget _orderPanel() => Container(
    margin: const EdgeInsets.all(16),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFFEDE8E1)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'طلب تجريبي #WS-0001',
                style: TextStyle(fontWeight: FontWeight.w900, color: _ink),
              ),
            ),
            _pill('DEMO', color: _orange),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          _stages[_stageIndex].$1,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w900,
            color: _green,
          ),
        ),
        Text(
          _stages[_stageIndex].$2,
          style: const TextStyle(color: _muted, fontSize: 11),
        ),
        const SizedBox(height: 12),
        LinearProgressIndicator(
          value: (_stageIndex + 1) / _stages.length,
          color: _orange,
          backgroundColor: const Color(0xFFF2EDE7),
          minHeight: 7,
          borderRadius: BorderRadius.circular(8),
        ),
        const SizedBox(height: 12),
        Text(
          'المطعم: $_restaurantName\nالوجبة: $_dish × $_quantity\nالمجموع التجريبي: ${35000 * _quantity + 7000} ل.س',
          style: const TextStyle(height: 1.8, fontSize: 12),
        ),
        _mapCard(),
        if (_stageIndex < _stages.length - 1)
          FilledButton.icon(
            onPressed: _advance,
            icon: const Icon(Icons.arrow_forward_rounded),
            label: Text(
              _stageIndex < 2 ? 'محاكاة تحديث المطعم' : 'متابعة رحلة التوصيل',
            ),
          )
        else
          FilledButton.icon(
            onPressed: () {
              setState(() {
                _stage = 'DONE';
              });
              _timer?.cancel();
            },
            icon: const Icon(Icons.check_circle),
            label: const Text('إنهاء التجربة'),
          ),
        if (_stage == 'DONE')
          TextButton(
            onPressed: () => setState(() {
              _stage = 'BROWSE';
              _stageIndex = 0;
              _role = 'CUSTOMER';
            }),
            child: const Text('ابدأ تجربة جديدة'),
          ),
      ],
    ),
  );

  Widget _driverBody() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 17, 18, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'لوحة الكابتن التجريبية',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w900,
                color: _ink,
              ),
            ),
            const Text(
              'كابتن واصل • حساب افتراضي • لا يتطلب توثيقاً',
              style: TextStyle(color: _muted, fontSize: 11),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'اسم السائق التجريبي',
                prefixIcon: Icon(Icons.badge_outlined),
              ),
            ),
          ],
        ),
      ),
      _orderPanel(),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: OutlinedButton.icon(
          onPressed: () => _switchRole('CUSTOMER'),
          icon: const Icon(Icons.person_outline),
          label: const Text('العودة لواجهة الزبون'),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      backgroundColor: _cream,
      body: SafeArea(
        child: Column(
          children: [
            _header(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 28),
                child: _role == 'DRIVER'
                    ? _driverBody()
                    : _stage == 'MENU'
                    ? _menuBody()
                    : _customerBody(),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.icon, required this.label});
  final Color color;
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 14, color: color),
      const SizedBox(width: 4),
      Text(
        label,
        style: const TextStyle(fontSize: 10, color: Color(0xFF827A72)),
      ),
    ],
  );
}
