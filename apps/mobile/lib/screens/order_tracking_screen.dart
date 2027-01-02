import 'dart:async';

import 'package:flutter/material.dart';
import 'package:maplibre/maplibre.dart' hide ImageSource;
import 'package:supabase_flutter/supabase_flutter.dart'
    show RealtimeChannel, RealtimeSubscribeStatus;

import '../api/wasel_api.dart';
import '../utils/currency.dart';
import '../services/wasel_supabase.dart';

class _TrackingMapLegend extends StatelessWidget {
  const _TrackingMapLegend({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
        ],
      );
}

class OrderTrackingScreen extends StatefulWidget {
  const OrderTrackingScreen({
    super.key,
    required this.api,
    required this.order,
  });

  final WaselApi api;
  final Map<String, dynamic> order;

  @override
  State<OrderTrackingScreen> createState() => _OrderTrackingScreenState();
}

class _OrderTrackingScreenState extends State<OrderTrackingScreen> {
  static const _cream = Color(0xFFFAF8F5);
  static const _green = Color(0xFF0E4D3B);
  static const _orange = Color(0xFFF25C2A);
  static const _ink = Color(0xFF1F1C18);
  static const _muted = Color(0xFF827A72);

  late Map<String, dynamic> _order;
  Timer? _refreshTimer;
  bool _refreshing = false;
  String? _error;
  DateTime? _lastUpdated;
  Map<String, dynamic>? _driverLocation;
  MapController? _trackingMapController;
  RealtimeChannel? _orderChannel;
  bool _realtimeConnected = false;

  static const _lightMapStyle = 'assets/maps/wasel-damascus-style.json';
  static const _darkMapStyle = 'assets/maps/wasel-damascus-dark-style.json';

  static const _steps = [
    ('تم استلام الطلب', Icons.receipt_long_rounded),
    ('قيد التحضير', Icons.soup_kitchen_rounded),
    ('مع الكابتن', Icons.delivery_dining_rounded),
    ('تم التوصيل', Icons.check_circle_rounded),
  ];

  @override
  void initState() {
    super.initState();
    _order = Map<String, dynamic>.from(widget.order);
    if (!_isTerminal) {
      unawaited(_subscribeToOrderChanges());
      _refreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        // Realtime drives order status; polling is retained as a fallback.
        if (!_realtimeConnected) unawaited(_refreshOrder(silent: true));
        unawaited(_refreshDriverLocation());
      });
    }
    unawaited(_refreshOrder(silent: true));
    unawaited(_refreshDriverLocation());
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    final channel = _orderChannel;
    if (channel != null) unawaited(WaselSupabase.unsubscribe(channel));
    super.dispose();
  }

  Future<void> _subscribeToOrderChanges() async {
    if (!WaselSupabase.isInitialized || _isTerminal) return;
    try {
      final orderId = _order['id']?.toString();
      if (orderId == null || orderId.isEmpty) return;
      final channel = await WaselSupabase.subscribeToOrder(
        orderId: orderId,
        onChange: (_) {
          if (mounted) unawaited(_refreshOrder(silent: true));
        },
        onStatus: (status) {
          if (!mounted) return;
          final connected = status == RealtimeSubscribeStatus.subscribed;
          if (_realtimeConnected != connected) {
            setState(() => _realtimeConnected = connected);
          }
          if (connected) unawaited(_refreshOrder(silent: true));
        },
      );
      if (!mounted) {
        await WaselSupabase.unsubscribe(channel);
        return;
      }
      _orderChannel = channel;
    } catch (_) {
      // The 15-second polling fallback remains active if Realtime is unavailable.
    }
  }

  String get _status => _order['status']?.toString() ?? 'PENDING';

  bool get _isTerminal =>
      _status == 'DELIVERED' || _status == 'CANCELLED' || _status == 'REJECTED';

  String _statusLabel(String status) {
    const labels = {
      'PENDING': 'بانتظار تأكيد المطعم',
      'ACCEPTED': 'تم قبول الطلب',
      'PREPARING': 'قيد التحضير',
      'READY': 'الطلب جاهز للاستلام',
      'DRIVER_ASSIGNED': 'تم تعيين كابتن التوصيل',
      'DRIVER_ACCEPTED': 'الكابتن قبل الطلب',
      'PICKED_UP': 'استلم الكابتن طلبك',
      'ON_THE_WAY': 'الكابتن في الطريق إليك',
      'DELIVERED': 'تم توصيل الطلب',
      'CANCELLED': 'تم إلغاء الطلب',
      'REJECTED': 'اعتذر المطعم عن الطلب',
    };
    return labels[status] ?? 'الطلب قيد المتابعة';
  }

  int get _activeStep {
    switch (_status) {
      case 'PENDING':
        return 0;
      case 'ACCEPTED':
      case 'PREPARING':
      case 'READY':
        return 1;
      case 'DRIVER_ASSIGNED':
      case 'DRIVER_ACCEPTED':
      case 'PICKED_UP':
      case 'ON_THE_WAY':
        return 2;
      case 'DELIVERED':
        return 3;
      default:
        return -1;
    }
  }

  Future<void> _refreshOrder({bool silent = false}) async {
    if (_refreshing) return;
    if (!silent && mounted) {
      setState(() {
        _refreshing = true;
        _error = null;
      });
    } else {
      _refreshing = true;
    }

    try {
      final rows = await widget.api.listOrders();
      final id = _order['id']?.toString();
      final match = rows.where((row) => row['id']?.toString() == id);
      if (mounted && match.isNotEmpty) {
        setState(() {
          _order = Map<String, dynamic>.from(match.first);
          _lastUpdated = DateTime.now();
          _error = null;
        });
      }
      if (_isTerminal) _refreshTimer?.cancel();
    } on WaselApiException catch (error) {
      if (mounted && !silent) setState(() => _error = error.message);
    } catch (_) {
      if (mounted && !silent) {
        setState(() => _error = 'تعذر تحديث حالة الطلب. تحقق من اتصالك.');
      }
    } finally {
      _refreshing = false;
      if (mounted && !silent) setState(() {});
    }
  }

  Future<void> _refreshDriverLocation() async {
    if (_isTerminal) return;
    try {
      final result = await widget.api.getOrderDriverLocation(
        _order['id'].toString(),
      );
      if (!mounted) return;
      final snapshot = Map<String, dynamic>.from(result);
      setState(() => _driverLocation = snapshot);
      final points = <Geographic>[];
      for (final key in ['restaurant', 'driver', 'destination']) {
        final value = snapshot[key];
        if (value is Map && value['lat'] is num && value['lng'] is num) {
          final lat = (value['lat'] as num).toDouble();
          final lng = (value['lng'] as num).toDouble();
          if (lat.isFinite && lng.isFinite && lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180) {
            points.add(Geographic(lon: lng, lat: lat));
          }
        }
      }
      final route = snapshot['route'];
      final coordinates = route is Map ? route['coordinates'] : null;
      if (coordinates is List) {
        for (final pair in coordinates.whereType<List>()) {
          if (pair.length >= 2 && pair[0] is num && pair[1] is num) {
            final lng = (pair[0] as num).toDouble();
            final lat = (pair[1] as num).toDouble();
            if (lat.isFinite && lng.isFinite && lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180) {
              points.add(Geographic(lon: lng, lat: lat));
            }
          }
        }
      }
      final controller = _trackingMapController;
      if (controller != null && points.length >= 2) {
        await controller.animateCamera(
          CameraUpdate.points(points, margin: const EdgeInsets.fromLTRB(44, 44, 44, 56), maxZoom: 15),
        );
      }
    } catch (_) {
      // Order status remains usable if GPS or routing is temporarily unavailable.
    }
  }

  bool get _hasTrackingMap =>
      _driverLocation != null && _driverLocation!['destination'] is Map;

  Widget _driverMapCard() {
    final data = _driverLocation;
    if (data == null || data['destination'] is! Map) {
      return const SizedBox.shrink();
    }

    Map? driver = data['driver'] is Map ? data['driver'] as Map : null;
    final destination = data['destination'] as Map;
    final restaurant = data['restaurant'] is Map
        ? data['restaurant'] as Map
        : <String, dynamic>{
            'lat': data['restaurant_lat'],
            'lng': data['restaurant_lng'],
          };

    Geographic? pointFrom(Map? value) {
      final lat = (value?['lat'] as num?)?.toDouble();
      final lng = (value?['lng'] as num?)?.toDouble();
      if (lat == null || lng == null || !lat.isFinite || !lng.isFinite ||
          lat < -90 || lat > 90 || lng < -180 || lng > 180) {
        return null;
      }
      return Geographic(lon: lng, lat: lat);
    }

    final driverPoint = pointFrom(driver);
    final destinationPoint = pointFrom(destination);
    final restaurantPoint = pointFrom(restaurant);
    if (destinationPoint == null) return const SizedBox.shrink();

    final route = data['route'] is Map ? data['route'] as Map : null;
    final rawCoordinates = route?['coordinates'];
    final routePoints = rawCoordinates is List
        ? rawCoordinates
              .whereType<List>()
              .where((point) => point.length >= 2 && point[0] is num && point[1] is num)
              .map((point) => Geographic(
                    lon: (point[0] as num).toDouble(),
                    lat: (point[1] as num).toDouble(),
                  ))
              .where((point) => point.lon.isFinite && point.lat.isFinite &&
                  point.lon >= -180 && point.lon <= 180 &&
                  point.lat >= -90 && point.lat <= 90)
              .toList(growable: false)
        : <Geographic>[];
    final hasDrivingRoute = routePoints.length >= 2 && driverPoint != null;
    final isStale = data['stale'] == true;
    final distance = hasDrivingRoute && route?['distanceMeters'] is num
        ? ((route!['distanceMeters'] as num) / 1000).toStringAsFixed(1)
        : null;
    final minutes = hasDrivingRoute && route?['durationSeconds'] is num
        ? ((route!['durationSeconds'] as num) / 60).ceil()
        : null;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final mapPoints = <Geographic>[
      if (restaurantPoint != null) restaurantPoint,
      if (driverPoint != null) driverPoint,
      destinationPoint,
      ...routePoints,
    ];
    final approximateSegments = <Feature<LineString>>[];
    if (!hasDrivingRoute && driverPoint != null) {
      for (var index = 0; index < 7; index++) {
        final start = index * 0.14;
        final end = start + 0.075;
        Geographic interpolate(double t) => Geographic(
              lon: driverPoint.lon + (destinationPoint.lon - driverPoint.lon) * t,
              lat: driverPoint.lat + (destinationPoint.lat - driverPoint.lat) * t,
            );
        approximateSegments.add(
          Feature<LineString>(geometry: LineString.from([interpolate(start), interpolate(end)])),
        );
      }
    }

    return ClipRRect(
      borderRadius: BorderRadius.zero,
      child: Stack(
        children: [
          Positioned.fill(
            child: MapLibreMap(
              onMapCreated: (controller) {
                _trackingMapController = controller;
              },
              options: MapOptions(
                style: MapStyle.asset(isDark ? _darkMapStyle : _lightMapStyle),
                initCamera: CameraUpdate.points(
                  mapPoints,
                  margin: const EdgeInsets.fromLTRB(44, 44, 44, 56),
                  maxZoom: 15,
                ),
                minZoom: 8,
                maxZoom: 18,
                maxPitch: const PitchLimit.fixed(0),
                movements: MapMovements(pitch: false, rotate: false),
                loadColor: isDark
                    ? const Color(0xFF18211F)
                    : const Color(0xFFF4F6F8),
              ),
              layers: [
                if (hasDrivingRoute)
                  PolylineLayer(
                    polylines: [Feature(geometry: LineString.from(routePoints))],
                    color: const .literal(_green),
                    width: const .literal(5),
                  )
                else if (approximateSegments.isNotEmpty)
                  PolylineLayer(
                    polylines: approximateSegments,
                    color: const .literal(_orange),
                    width: const .literal(3),
                  ),
                if (restaurantPoint != null)
                  MarkerLayer(
                    points: [Feature(geometry: Point(restaurantPoint))],
                    icon: const .iconData(Icons.storefront_rounded, color: Colors.deepPurple, size: 38),
                    iconAnchor: const .literal(IconAnchor.bottom),
                  ),
                if (driverPoint != null)
                  MarkerLayer(
                    points: [Feature(geometry: Point(driverPoint))],
                    icon: const .iconData(Icons.delivery_dining_rounded, color: _orange, size: 44),
                    iconAnchor: const .literal(IconAnchor.center),
                  ),
                MarkerLayer(
                  points: [Feature(geometry: Point(destinationPoint))],
                  icon: const .iconData(Icons.location_on_rounded, color: _green, size: 42),
                  iconAnchor: const .literal(IconAnchor.bottom),
                ),
              ],
              children: const [SourceAttribution(keepExpanded: true)],
            ),
          ),
          Positioned(
            top: 18,
            right: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                hasDrivingRoute
                    ? 'مسار القيادة الفعلي'
                    : 'مسار تقريبي · لا يوجد ETA',
                style: const TextStyle(color: _ink, fontSize: 11, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          Positioned(
            bottom: 16,
            left: 14,
            right: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: (isDark ? const Color(0xFF18211F) : Colors.white).withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  const _TrackingMapLegend(color: Colors.deepPurple, label: 'المطعم'),
                  if (driverPoint != null)
                    const _TrackingMapLegend(color: _orange, label: 'السائق'),
                  const _TrackingMapLegend(color: _green, label: 'الزبون'),
                  if (isStale)
                    const Text('الموقع قديم', style: TextStyle(color: _orange, fontSize: 10)),
                ],
              ),
            ),
          ),
          if (distance != null && minutes != null)
            Positioned(
              top: 18,
              left: 16,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                decoration: BoxDecoration(color: _green, borderRadius: BorderRadius.circular(14)),
                child: Text(
                  '$distance كم · $minutes دقيقة',
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _statusHero() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFF0E4D3B), Color(0xFF083B30)],
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(.12),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(
                  _status == 'DELIVERED'
                      ? Icons.check_rounded
                      : Icons.delivery_dining_rounded,
                  color: const Color(0xFFF2A93B),
                  size: 28,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _order['order_number']?.toString() ?? 'طلب واصل',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _statusLabel(_status),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'تحديث الحالة',
                onPressed: _refreshing ? null : () => _refreshOrder(),
                icon: Icon(
                  Icons.refresh_rounded,
                  color: Colors.white.withOpacity(.9),
                ),
              ),
            ],
          ),
          const SizedBox(height: 17),
          Text(
            _isTerminal
                ? (_status == 'DELIVERED'
                      ? 'صحتين وعافية! نتمنى أن تكون التجربة قد نالت إعجابك.'
                      : 'يمكنك مراجعة تفاصيل الحالة وسجل التحديثات أدناه.')
                : 'نتابع حالة طلبك ونحدّثها تلقائياً.',
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 11,
              height: 1.6,
            ),
          ),
          if (_lastUpdated != null) ...[
            const SizedBox(height: 8),
            Text(
              'آخر تحديث ' +
                  _lastUpdated!.hour.toString().padLeft(2, '0') +
                  ':' +
                  _lastUpdated!.minute.toString().padLeft(2, '0'),
              style: const TextStyle(color: Colors.white54, fontSize: 9),
            ),
          ],
          if (_isTerminal && _status != 'DELIVERED') ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(.10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _order['rejection_or_cancel_reason']
                            ?.toString()
                            .trim()
                            .isNotEmpty ==
                        true
                    ? _order['rejection_or_cancel_reason'].toString()
                    : 'لا يوجد سبب إضافي مسجل.',
                style: const TextStyle(color: Colors.white, fontSize: 11),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _progressCard() {
    final active = _activeStep;
    if (active < 0) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFEDE8E1)),
        boxShadow: [
          BoxShadow(
            color: _ink.withOpacity(.035),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'مراحل طلبك',
            style: TextStyle(
              color: _ink,
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 18),
          ...List.generate(_steps.length, (index) {
            final complete = index < active || _status == 'DELIVERED';
            final current = index == active && _status != 'DELIVERED';
            final color = complete || current
                ? _green
                : const Color(0xFFD8D8D2);
            return Padding(
              padding: EdgeInsets.only(
                bottom: index == _steps.length - 1 ? 0 : 17,
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: color.withOpacity(.10),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: color,
                        width: current ? 1.5 : 1,
                      ),
                    ),
                    child: Icon(
                      complete ? Icons.check_rounded : _steps[index].$2,
                      size: 18,
                      color: color,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _steps[index].$1,
                      style: TextStyle(
                        color: complete || current ? _ink : _muted,
                        fontSize: 12,
                        fontWeight: current ? FontWeight.w900 : FontWeight.w700,
                      ),
                    ),
                  ),
                  if (current)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFEEE8),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Text(
                        'الحالية',
                        style: TextStyle(
                          color: _orange,
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    )
                  else if (complete)
                    const Icon(
                      Icons.check_circle_rounded,
                      color: _green,
                      size: 17,
                    ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _addressCard() {
    final address = _order['delivery_address_text']?.toString().trim() ?? '';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: const Color(0xFFEDE8E1)),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFFEAF2ED),
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Icon(Icons.location_on_rounded, color: _green),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'عنوان التسليم',
                  style: TextStyle(color: _muted, fontSize: 10),
                ),
                const SizedBox(height: 4),
                Text(
                  address.isEmpty ? 'العنوان المسجل للطلب' : address,
                  style: const TextStyle(
                    color: _ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _historyCard() {
    final rawHistory = _order['status_history'];
    final history = rawHistory is List
        ? rawHistory
              .whereType<Map>()
              .map((event) => Map<String, dynamic>.from(event))
              .toList()
        : <Map<String, dynamic>>[];

    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: const Color(0xFFEDE8E1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'سجل التحديثات',
            style: TextStyle(
              color: _ink,
              fontSize: 14,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 13),
          if (history.isEmpty)
            const Text(
              'سيظهر سجل المراحل هنا عند ورود التحديثات.',
              style: TextStyle(color: _muted, fontSize: 11),
            )
          else
            ...history.reversed.map((event) {
              final status = event['to_status']?.toString() ?? '';
              final note = event['note']?.toString().trim() ?? '';
              final created = DateTime.tryParse(
                event['created_at']?.toString() ?? '',
              );
              final time = created == null
                  ? ''
                  : created.toLocal().day.toString().padLeft(2, '0') +
                        '/' +
                        created.toLocal().month.toString().padLeft(2, '0') +
                        ' ' +
                        created.toLocal().hour.toString().padLeft(2, '0') +
                        ':' +
                        created.toLocal().minute.toString().padLeft(2, '0');
              return Padding(
                padding: const EdgeInsets.only(bottom: 13),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      margin: const EdgeInsets.only(top: 5, left: 10),
                      decoration: const BoxDecoration(
                        color: _orange,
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
                                  _statusLabel(status),
                                  style: const TextStyle(
                                    color: _ink,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              if (time.isNotEmpty)
                                Text(
                                  time,
                                  style: const TextStyle(
                                    color: _muted,
                                    fontSize: 9,
                                  ),
                                ),
                            ],
                          ),
                          if (note.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              note,
                              style: const TextStyle(
                                color: _muted,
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
            }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final amount = _order['total_customer_due'];
    return Scaffold(
      backgroundColor: _cream,
      appBar: AppBar(
        backgroundColor: _cream,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'تتبّع الطلب',
          style: TextStyle(
            color: _ink,
            fontSize: 16,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
      body: _hasTrackingMap
          ? Stack(
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: MediaQuery.sizeOf(context).height * 0.58,
                  child: _driverMapCard(),
                ),
                DraggableScrollableSheet(
                  initialChildSize: 0.42,
                  minChildSize: 0.28,
                  maxChildSize: 0.90,
                  snap: true,
                  snapSizes: const [0.42, 0.68, 0.90],
                  builder: (context, scrollController) => Container(
                    decoration: BoxDecoration(
                      color: _cream,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.13),
                          blurRadius: 22,
                          offset: const Offset(0, -5),
                        ),
                      ],
                    ),
                    child: RefreshIndicator(
                      color: _orange,
                      onRefresh: _refreshOrder,
                      child: ListView(
                        controller: scrollController,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.only(bottom: 28),
                        children: [
                          Center(
                            child: Container(
                              width: 42,
                              height: 5,
                              margin: const EdgeInsets.only(top: 11, bottom: 13),
                              decoration: BoxDecoration(
                                color: const Color(0xFFD8D0C6),
                                borderRadius: BorderRadius.circular(9),
                              ),
                            ),
                          ),
                          _statusHero(),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
                            child: _progressCard(),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                            child: _addressCard(),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                            child: Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(19),
                                border: Border.all(color: const Color(0xFFEDE8E1)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.payments_outlined, color: _green, size: 20),
                                  const SizedBox(width: 9),
                                  const Expanded(
                                    child: Text('إجمالي المبلغ المطلوب', style: TextStyle(color: _muted, fontSize: 11)),
                                  ),
                                  Text(
                                    formatSyp(amount),
                                    style: const TextStyle(color: _ink, fontSize: 15, fontWeight: FontWeight.w900),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                            child: _historyCard(),
                          ),
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
                              child: Text(_error!, style: const TextStyle(color: _orange, fontSize: 11)),
                            ),
                          if (!_isTerminal)
                            const Padding(
                              padding: EdgeInsets.fromLTRB(22, 4, 22, 0),
                              child: Text(
                                'يتم تحديث حالة الطلب وموقع السائق تلقائياً. قد يتأخر ظهور الموقع عند ضعف الاتصال أو توقف مشاركة GPS.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: _muted, fontSize: 9, height: 1.5),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            )
          : RefreshIndicator(
              color: _orange,
              onRefresh: _refreshOrder,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 26),
                children: [
                  _statusHero(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
                    child: _progressCard(),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                    child: _addressCard(),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                    child: _historyCard(),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
                      child: Text(_error!, style: const TextStyle(color: _orange, fontSize: 11)),
                    ),
                ],
              ),
            ),
    );
  }
}
