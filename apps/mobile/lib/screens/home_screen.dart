import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../api/wasel_api.dart';
import '../utils/currency.dart';
import '../services/wasel_supabase.dart';
import 'restaurant_menu_screen.dart';
import 'customer_home_screen.dart';
import 'restaurant_owner_screen.dart';

class WaselHomeScreen extends StatefulWidget {
  const WaselHomeScreen({
    super.key,
    required this.api,
    required this.session,
    required this.onLogout,
  });

  final WaselApi api;
  final AuthSession session;
  final VoidCallback onLogout;

  @override
  State<WaselHomeScreen> createState() => _WaselHomeScreenState();
}

class _WaselHomeScreenState extends State<WaselHomeScreen> {
  List<Map<String, dynamic>> _restaurants = [];
  List<Map<String, dynamic>> _orders = [];
  Map<String, dynamic>? _walletData;
  bool _isLoading = true;
  bool _isOnline = false;
  String? _error;
  Timer? _driverLocationTimer;
  Timer? _driverOrdersTimer;
  Timer? _restaurantOrdersTimer;
  bool _driverOrdersRefreshing = false;
  bool _restaurantOrdersRefreshing = false;
  RealtimeChannel? _ordersChannel;

  bool get _isDriver => widget.session.roles.contains('DRIVER');
  bool get _isRestaurant => widget.session.roles.any(
    (role) => role == 'RESTAURANT_OWNER' || role == 'RESTAURANT_STAFF',
  );
  bool get _isCustomer => widget.session.roles.contains('CUSTOMER');
  bool get _isCustomerOnly =>
      _isCustomer && !_isDriver && !_isRestaurant;

  double get _unpaidReceivablesAmount =>
      (_walletData?['receivables'] as List? ?? const []).where((row) =>
          row is Map && (row['status']?.toString() ?? 'UNPAID') == 'UNPAID')
          .fold<double>(0, (total, row) => total +
              (double.tryParse(row['amount_d']?.toString() ?? '0') ?? 0));

  /// A driver may go online only after the account and assigned zone are active.
  /// The server remains the final authority and rechecks every transition.
  bool get _driverCanReceiveOrders {
    final profile = _walletData?['profile'];
    if (profile is! Map) return false;
    return profile['is_active'] == true &&
        profile['is_verified'] == true &&
        profile['zone_id'] != null &&
        profile['zone_is_active'] == true;
  }

  String get _roleLabel {
    if (_isRestaurant) return 'المطعم';
    if (_isDriver) return 'سائق توصيل';
    if (_isCustomer) return 'زبون';
    return widget.session.roles.join('، ');
  }

  @override
  void initState() {
    super.initState();
    if (!_isCustomerOnly) _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      Map<String, dynamic>? walletData;
      var online = false;
      if (_isDriver) {
        // Load eligibility first. Pending/offline drivers must not poll for
        // dispatch offers, which they are not yet permitted to receive.
        walletData = await widget.api.getDriverWallet();
        online = walletData['profile']?['is_online'] == true;
      }
      final results = await Future.wait([
        _isCustomer
            ? widget.api.listRestaurants()
            : Future.value(<Map<String, dynamic>>[]),
        widget.api.listOrders(includeDriverOffers: _isDriver && online),
      ]);
      if (!mounted) return;
      setState(() {
        _restaurants = results[0];
        _orders = results[1];
        _walletData = walletData;
        _isOnline = online;
      });
      _syncDriverLocationTracking();
      _syncRestaurantOrderUpdates();
      _subscribeToOrderChanges();
    } on WaselApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر تحميل بيانات المنصة.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _syncDriverLocationTracking() {
    _driverLocationTimer?.cancel();
    _driverOrdersTimer?.cancel();
    _driverLocationTimer = null;
    _driverOrdersTimer = null;
    if (!_isDriver || !_isOnline) return;

    // Publish GPS every 15 seconds while online, including before any order exists,
    // so the server can rank the next nearest-driver cohort from fresh coordinates.
    unawaited(_sendDriverLocation());
    unawaited(_refreshDriverOrders());
    _driverLocationTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_sendDriverLocation()),
    );
    // A group offer is not an orders-table assignment yet, so poll the
    // secure offers RPC while online and display new offers within a few seconds.
    _driverOrdersTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(_refreshDriverOrders()),
    );
  }

  void _syncRestaurantOrderUpdates() {
    _restaurantOrdersTimer?.cancel();
    _restaurantOrdersTimer = null;
    if (!_isRestaurant) return;

    // Keep the merchant's foreground order inbox current without requiring
    // manual refresh after a customer checks out.
    unawaited(_refreshRestaurantOrders());
    _restaurantOrdersTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) => unawaited(_refreshRestaurantOrders()),
    );
  }

  void _subscribeToOrderChanges() {
    final activeRole = _isDriver || _isRestaurant;
    if (!activeRole || !WaselSupabase.isInitialized) return;
    final previous = _ordersChannel;
    if (previous != null) {
      unawaited(WaselSupabase.client.removeChannel(previous));
    }
    final channel = WaselSupabase.client.channel(
      'wasel-role-orders-${widget.session.userId}',
    );
    channel.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'orders',
      callback: (_) {
        if (_isRestaurant) {
          unawaited(_refreshRestaurantOrders());
        } else if (_isDriver && _isOnline) {
          unawaited(_refreshDriverOrders());
        }
      },
    );
    channel.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'deliveries',
      callback: (_) {
        if (_isDriver && _isOnline) unawaited(_refreshDriverOrders());
      },
    );
    _ordersChannel = channel;
    channel.subscribe();
  }

  Future<void> _refreshRestaurantOrders() async {
    if (!mounted || !_isRestaurant || _restaurantOrdersRefreshing) return;
    _restaurantOrdersRefreshing = true;
    try {
      final orders = await widget.api.listOrders();
      if (mounted) setState(() => _orders = orders);
    } catch (_) {
      // Preserve the last inbox and retry on the next foreground interval.
    } finally {
      _restaurantOrdersRefreshing = false;
    }
  }

  Future<void> _refreshDriverOrders() async {
    if (!mounted || !_isDriver || !_isOnline || _driverOrdersRefreshing) return;
    _driverOrdersRefreshing = true;
    try {
      final orders = await widget.api.listOrders(includeDriverOffers: true);
      if (mounted) setState(() => _orders = orders);
    } catch (_) {
      // The next short polling interval retries transient network errors.
    } finally {
      _driverOrdersRefreshing = false;
    }
  }

  Future<void> _sendDriverLocation() async {
    if (!mounted || !_isOnline) return;
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) return;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever)
        return;
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
      if (!mounted || !_isOnline || position.accuracy > 100) return;
      await widget.api.updateDriverLocation(
        lat: position.latitude,
        lng: position.longitude,
        accuracyMeters: position.accuracy,
      );
    } catch (_) {
      // Location reporting is retried on the next foreground interval.
    }
  }

  @override
  void dispose() {
    _driverLocationTimer?.cancel();
    _driverOrdersTimer?.cancel();
    _restaurantOrdersTimer?.cancel();
    final channel = _ordersChannel;
    _ordersChannel = null;
    if (channel != null && WaselSupabase.isInitialized) {
      unawaited(WaselSupabase.client.removeChannel(channel));
    }
    super.dispose();
  }

  Future<void> _toggleOnline(bool online) async {
    if (online && !_driverCanReceiveOrders) {
      setState(
        () => _error = 'لا يمكنك تفعيل استقبال الطلبات قبل اعتماد حسابك وتفعيل منطقة خدمتك من الإدارة.',
      );
      return;
    }
    setState(() => _error = null);
    try {
      final result = await widget.api.setDriverOnline(online);
      if (mounted) setState(() => _isOnline = result['is_online'] == true);
      await _load();
    } on WaselApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _changeOrderStatus(
    Map<String, dynamic> order,
    String status,
  ) async {
    try {
      await widget.api.transitionOrder(order['id'].toString(), status);
      await _load();
    } on WaselApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _requestReasonedTransition(
    Map<String, dynamic> order,
    String status, {
    required String title,
    required String label,
  }) async {
    final controller = TextEditingController();
    final form = GlobalKey<FormState>();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(title),
          content: Form(
            key: form,
            child: TextFormField(
              controller: controller,
              maxLines: 3,
              decoration: InputDecoration(labelText: label),
              validator: (value) => value == null || value.trim().length < 3
                  ? 'اكتب سبباً واضحاً (3 أحرف على الأقل)'
                  : null,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('رجوع'),
            ),
            FilledButton(
              onPressed: () {
                if (form.currentState?.validate() ?? false)
                  Navigator.pop(dialogContext, true);
              },
              child: const Text('تأكيد'),
            ),
          ],
        ),
      ),
    );
    if (accepted == true) {
      try {
        await widget.api.transitionOrder(
          order['id'].toString(),
          status,
          reason: controller.text.trim(),
        );
        await _load();
      } on WaselApiException catch (error) {
        if (mounted) setState(() => _error = error.message);
      }
    }
    controller.dispose();
  }

  Future<void> _declineDriverOffer(Map<String, dynamic> order) async {
    final controller = TextEditingController();
    final form = GlobalKey<FormState>();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('رفض عرض التوصيل'),
          content: Form(
            key: form,
            child: TextFormField(
              controller: controller,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'سبب الرفض'),
              validator: (value) => value == null || value.trim().length < 3
                  ? 'اكتب سبباً واضحاً'
                  : null,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('رجوع'),
            ),
            FilledButton(
              onPressed: () {
                if (form.currentState?.validate() ?? false)
                  Navigator.pop(dialogContext, true);
              },
              child: const Text('تأكيد الرفض'),
            ),
          ],
        ),
      ),
    );
    if (accepted == true) {
      try {
        await widget.api.declineDriverOffer(
          order['id'].toString(),
          controller.text.trim(),
        );
        await _load();
      } on WaselApiException catch (error) {
        if (mounted) setState(() => _error = error.message);
      }
    }
    controller.dispose();
  }

  Future<void> _completeDelivery(Map<String, dynamic> order) async {
    final expectedCash =
        order['total_customer_due']?.toString() ??
        order['food_amount_f']?.toString() ??
        '0.00';
    final controller = TextEditingController(text: expectedCash);
    final key = GlobalKey<FormState>();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تأكيد التسليم والتحصيل'),
          content: Form(
            key: key,
            child: TextFormField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'المبلغ النقدي المقبوض من الزبون (ل.س)',
                helperText: 'المبلغ المتوقع: ' + formatSyp(expectedCash),
              ),
              validator: (value) {
                final amount = double.tryParse(value ?? '');
                return amount == null || amount < 0
                    ? 'أدخل مبلغاً صحيحاً'
                    : null;
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                if (key.currentState?.validate() ?? false)
                  Navigator.pop(dialogContext, true);
              },
              child: const Text('تأكيد التسليم'),
            ),
          ],
        ),
      ),
    );
    if (accepted != true) {
      controller.dispose();
      return;
    }
    try {
      final result = await widget.api.completeDelivery(
        order['id'].toString(),
        controller.text.trim(),
      );
      if (!mounted) return;
      final pending = result['commissionStatus'] == 'PENDING_CONFIGURATION';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            pending
                ? 'تم تأكيد التسليم. العمولة معلّقة حتى تضبط الإدارة نسبتها.'
                : 'تم تأكيد التسليم وتسجيل العملية المالية.',
          ),
        ),
      );
      await _load();
    } on WaselApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      controller.dispose();
    }
  }

  Future<void> _submitTopup() async {
    if (!_driverCanReceiveOrders) {
      setState(
        () => _error = 'يمكنك طلب شحن رصيد العمولات بعد اعتماد حساب السائق وتفعيل منطقة خدمتك.',
      );
      return;
    }
    final amount = TextEditingController();
    final proof = TextEditingController();
    var method = 'BANK_OR_TRANSFER';
    final key = GlobalKey<FormState>();
    final submitted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('طلب شحن رصيد العمولات'),
            content: Form(
              key: key,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'مبلغ الشحن (ل.س)',
                    ),
                    validator: (value) {
                      final number = double.tryParse(value ?? '');
                      return number == null || number <= 0
                          ? 'أدخل مبلغاً أكبر من صفر'
                          : null;
                    },
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: method,
                    decoration: const InputDecoration(labelText: 'طريقة الشحن'),
                    items: const [
                      DropdownMenuItem(
                        value: 'BANK_OR_TRANSFER',
                        child: Text('تحويل مالي'),
                      ),
                      DropdownMenuItem(
                        value: 'CASH_AT_OFFICE',
                        child: Text('نقداً لدى مسؤول المنصة'),
                      ),
                    ],
                    onChanged: (value) =>
                        setDialogState(() => method = value ?? method),
                  ),
                  TextFormField(
                    controller: proof,
                    decoration: const InputDecoration(
                      labelText: 'رقم المرجع / إثبات الدفع',
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'هذا الحقل مطلوب'
                        : null,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () {
                  if (key.currentState?.validate() ?? false)
                    Navigator.pop(dialogContext, true);
                },
                child: const Text('إرسال الطلب'),
              ),
            ],
          ),
        ),
      ),
    );
    if (submitted == true) {
      try {
        await widget.api.submitTopup(
          amount: amount.text.trim(),
          method: method,
          proofReference: proof.text.trim(),
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('تم إرسال طلب الشحن، وينتظر مراجعة الإدارة.'),
            ),
          );
        }
        await _load();
      } on WaselApiException catch (error) {
        if (mounted) setState(() => _error = error.message);
      }
    }
    amount.dispose();
    proof.dispose();
  }

  Widget _orderActions(Map<String, dynamic> order) {
    final status = order['status']?.toString() ?? '';
    final actions = <Widget>[];

    if (_isRestaurant) {
      if (status == 'PENDING') {
        actions.add(
          FilledButton(
            onPressed: () => _changeOrderStatus(order, 'ACCEPTED'),
            child: const Text('قبول الطلب'),
          ),
        );
        actions.add(
          OutlinedButton(
            onPressed: () => _requestReasonedTransition(
              order,
              'REJECTED',
              title: 'رفض الطلب',
              label: 'سبب الرفض',
            ),
            child: const Text('رفض الطلب'),
          ),
        );
      } else if (status == 'ACCEPTED') {
        actions.add(
          FilledButton(
            onPressed: () => _changeOrderStatus(order, 'PREPARING'),
            child: const Text('بدء التحضير'),
          ),
        );
      } else if (status == 'PREPARING') {
        actions.add(
          FilledButton(
            onPressed: () => _changeOrderStatus(order, 'READY'),
            child: const Text('الطلب جاهز'),
          ),
        );
      }
    } else if (_isDriver) {
      if (status == 'DRIVER_ASSIGNED') {
        actions.add(
          FilledButton(
            onPressed: () => _changeOrderStatus(order, 'DRIVER_ACCEPTED'),
            child: const Text('قبول طلب التوصيل'),
          ),
        );
        actions.add(
          OutlinedButton(
            onPressed: () => _declineDriverOffer(order),
            child: const Text('رفض العرض'),
          ),
        );
      } else if (status == 'DRIVER_ACCEPTED') {
        actions.add(
          FilledButton(
            onPressed: () => _changeOrderStatus(order, 'PICKED_UP'),
            child: const Text('تأكيد استلام الطلب من المطعم'),
          ),
        );
      } else if (status == 'PICKED_UP') {
        actions.add(
          FilledButton(
            onPressed: () => _changeOrderStatus(order, 'ON_THE_WAY'),
            child: const Text('بدأت التوصيل'),
          ),
        );
      } else if (status == 'ON_THE_WAY') {
        actions.add(
          FilledButton(
            onPressed: () => _completeDelivery(order),
            child: const Text('تأكيد التسليم والتحصيل'),
          ),
        );
      }
    } else if (_isCustomer && (status == 'PENDING' || status == 'ACCEPTED')) {
      actions.add(
        OutlinedButton(
          onPressed: () => _requestReasonedTransition(
            order,
            'CANCELLED',
            title: 'إلغاء الطلب',
            label: 'سبب الإلغاء',
          ),
          child: const Text('إلغاء الطلب'),
        ),
      );
    }

    return Wrap(spacing: 8, runSpacing: 4, children: actions);
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'PENDING':
        return 'بانتظار المطعم';
      case 'ACCEPTED':
        return 'تم قبول الطلب';
      case 'REJECTED':
        return 'رفض المطعم';
      case 'PREPARING':
        return 'قيد التحضير';
      case 'READY':
        return 'جاهز للاستلام';
      case 'DRIVER_ASSIGNED':
        return 'بانتظار قبول السائق';
      case 'DRIVER_ACCEPTED':
        return 'السائق قبل التوصيل';
      case 'PICKED_UP':
        return 'تم الاستلام من المطعم';
      case 'ON_THE_WAY':
        return 'في الطريق للزبون';
      case 'DELIVERED':
        return 'تم التسليم';
      case 'CANCELLED':
        return 'ملغى';
      default:
        return 'حالة غير معروفة';
    }
  }

  Widget _moneyRow(String label, dynamic amount) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: const TextStyle(color: Color(0xFF827A72), fontSize: 10),
        ),
      ),
      Text(
        formatSyp(amount),
        style: const TextStyle(
          color: Color(0xFF1F1C18),
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );

  Widget _orderCard(Map<String, dynamic> order) {
    final status = order['status']?.toString() ?? '—';
    final paidByRestaurant = order['delivery_fee_paid_by'] == 'RESTAURANT';
    final commissionPending =
        order['is_delivery_completed'] == true &&
        order['is_commission_deducted'] != true;
    return Container(
      margin: const EdgeInsets.only(bottom: 13),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(21),
        border: Border.all(color: const Color(0xFFEEE5DC)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1F1C18).withOpacity(.03),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF3EF),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.receipt_long_rounded,
                  color: Color(0xFF145C4C),
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'طلب ${order['order_number']?.toString() ?? 'واصل'}',
                      style: const TextStyle(
                        color: Color(0xFF1F1C18),
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'تفاصيل العملية المالية والتوصيل',
                      style: const TextStyle(
                        color: Color(0xFF827A72),
                        fontSize: 9,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: status == 'DELIVERED'
                      ? const Color(0xFFEAF3EF)
                      : status == 'CANCELLED'
                      ? const Color(0xFFFFEEE7)
                      : const Color(0xFFFFF5E4),
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Text(
                  _statusLabel(status),
                  style: TextStyle(
                    color: status == 'DELIVERED'
                        ? const Color(0xFF145C4C)
                        : status == 'CANCELLED'
                        ? const Color(0xFFC9431F)
                        : const Color(0xFF9B6B19),
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF9F3),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                _moneyRow('قيمة الطعام', order['food_amount_f']),
                const SizedBox(height: 8),
                _moneyRow('أجرة التوصيل', order['delivery_fee_d']),
                const Divider(height: 18),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'المبلغ المطلوب من الزبون',
                        style: TextStyle(
                          color: Color(0xFF1F1C18),
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    Text(
                      formatSyp(order['total_customer_due']),
                      style: const TextStyle(
                        color: Color(0xFF145C4C),
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Icon(
                paidByRestaurant
                    ? Icons.storefront_outlined
                    : Icons.person_outline_rounded,
                color: const Color(0xFF827A72),
                size: 14,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  paidByRestaurant
                      ? 'أجرة التوصيل على المطعم — مستحق للسائق'
                      : 'أجرة التوصيل على الزبون',
                  style: const TextStyle(color: Color(0xFF827A72), fontSize: 9),
                ),
              ),
            ],
          ),
          if (commissionPending) ...[
            const SizedBox(height: 9),
            const Text(
              'العمولة معلّقة حتى تضبط الإدارة النسبة؛ لم يسجل خصم.',
              style: TextStyle(color: Color(0xFFC9431F), fontSize: 10),
            ),
          ],
          const SizedBox(height: 12),
          _orderActions(order),
        ],
      ),
    );
  }

  Future<void> _openRestaurant(Map<String, dynamic> restaurant) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            RestaurantMenuScreen(api: widget.api, restaurant: restaurant),
      ),
    );
    if (changed == true) await _load();
  }

  Future<void> _openRestaurantPortal() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => RestaurantOwnerScreen(api: widget.api)),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_isCustomerOnly) {
      return CustomerHomeScreen(
        api: widget.api,
        session: widget.session,
        onLogout: widget.onLogout,
      );
    }
    return Scaffold(
      backgroundColor: const Color(0xFFFFF9F3),
      appBar: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: const Color(0xFFFFF9F3),
        title: const Text(
          'واصل | WASEL',
          style: TextStyle(
            color: Color(0xFF1F1C18),
            fontWeight: FontWeight.w900,
          ),
        ),
        actions: [
          IconButton(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            tooltip: 'تحديث',
          ),
          IconButton(
            onPressed: widget.onLogout,
            icon: const Icon(Icons.logout),
            tooltip: 'تسجيل الخروج',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 30),
          children: [
            Container(
              margin: const EdgeInsets.only(bottom: 17),
              padding: const EdgeInsets.all(21),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: _isDriver
                      ? const [Color(0xFF145C4C), Color(0xFF0F493B)]
                      : const [Color(0xFFF1592A), Color(0xFFE84824)],
                ),
                borderRadius: BorderRadius.circular(25),
                boxShadow: [
                  BoxShadow(
                    color:
                        (_isDriver
                                ? const Color(0xFF145C4C)
                                : const Color(0xFFC9431F))
                            .withOpacity(.16),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(.16),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(
                      _isDriver
                          ? Icons.delivery_dining_rounded
                          : _isRestaurant
                          ? Icons.storefront_rounded
                          : Icons.dashboard_rounded,
                      color: Colors.white,
                      size: 29,
                    ),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isDriver
                              ? 'لوحة السائق'
                              : _isRestaurant
                              ? 'إدارة مطعمك على واصل'
                              : 'لوحة المستخدم',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          widget.session.email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 10,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(.13),
                            borderRadius: BorderRadius.circular(30),
                          ),
                          child: Text(
                            'حساب $_roleLabel',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_isDriver && _walletData != null) ...[
              if (!_driverCanReceiveOrders)
                Card(
                  color: const Color(0xFFFFF1EA),
                  child: ListTile(
                    leading: const Icon(
                      Icons.hourglass_top_rounded,
                      color: Color(0xFFB85A2C),
                    ),
                    title: const Text(
                      'حسابك قيد مراجعة الإدارة',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: const Text(
                      'لن تتمكن من الاتصال أو استقبال طلبات حتى تعتمد الإدارة حسابك وتفعّل منطقة خدمتك. لا تحتاج لرفع وثائق في مرحلة الاختبار الحالية.',
                    ),
                  ),
                ),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      value: _isOnline,
                      onChanged: _driverCanReceiveOrders ? _toggleOnline : null,
                      title: Text(
                        _driverCanReceiveOrders
                            ? 'متاح لاستلام الطلبات'
                            : 'استقبال الطلبات غير متاح حالياً',
                      ),
                      subtitle: Text(
                        _driverCanReceiveOrders
                            ? 'المنطقة: ' +
                                  (_walletData!['profile']?['zone_name_ar']
                                          ?.toString() ??
                                      'غير محددة')
                            : 'يظهر خيار الاتصال بعد اعتماد الحساب وتفعيل منطقة خدمة صالحة.',
                      ),
                    ),
                    ListTile(
                      title: const Text('الرصيد المسبق للعمولات'),
                      trailing: Text(
                        formatSyp(
                          _walletData!['wallet']?['prepaid_balance_p'] ??
                              '0.00',
                        ),
                      ),
                    ),
                    ListTile(
                      title: const Text('مستحقات التوصيل على المطاعم'),
                      trailing: Text(
                        formatSyp(_unpaidReceivablesAmount),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: OutlinedButton.icon(
                        onPressed: _driverCanReceiveOrders
                            ? _submitTopup
                            : null,
                        icon: const Icon(Icons.account_balance_wallet_outlined),
                        label: const Text('طلب شحن الرصيد'),
                      ),
                    ),
                    if ((_walletData!['topupRequests'] as List? ?? const [])
                        .isNotEmpty) ...[
                      const Divider(),
                      const ListTile(
                        dense: true,
                        title: Text('سجل طلبات الشحن'),
                      ),
                      ...(_walletData!['topupRequests'] as List).map((topup) {
                        final status = topup['status']?.toString() ?? 'PENDING';
                        final statusLabel = status == 'APPROVED'
                            ? 'معتمد'
                            : status == 'REJECTED'
                            ? 'مرفوض'
                            : 'بانتظار المراجعة';
                        return ListTile(
                          dense: true,
                          title: Text(formatSyp(topup['amount'])),
                          subtitle: Text(
                            (topup['method'] == 'CASH_AT_OFFICE'
                                    ? 'نقداً لدى المكتب'
                                    : 'تحويل مالي') +
                                (topup['review_reason'] == null
                                    ? ''
                                    : ' — ' +
                                          topup['review_reason'].toString()),
                          ),
                          trailing: Chip(label: Text(statusLabel)),
                        );
                      }),
                    ],
                  ],
                ),
              ),
            ],
            if (_error != null)
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(_error!),
                ),
              ),
            if (_isRestaurant)
              Card(
                child: ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.storefront_outlined),
                  ),
                  title: const Text('بوابة المطعم'),
                  subtitle: const Text(
                    'تقديم طلب انضمام، متابعة الموافقة، وإدارة الأقسام والأصناف',
                  ),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: _openRestaurantPortal,
                ),
              ),
            if (_isCustomer) ...[
              Text(
                'المطاعم النشطة',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (!_isLoading && _restaurants.isEmpty)
                const Text('لا توجد مطاعم نشطة حالياً.')
              else
                ..._restaurants.map(
                  (restaurant) => Card(
                    child: ListTile(
                      leading: const CircleAvatar(
                        child: Icon(Icons.restaurant),
                      ),
                      title: Text(restaurant['name_ar']?.toString() ?? 'مطعم'),
                      subtitle: Text(
                        restaurant['description_ar']?.toString() ?? '',
                      ),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () => _openRestaurant(restaurant),
                    ),
                  ),
                ),
            ],
            if (_isLoading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              ),
            const SizedBox(height: 12),
            Text(
              _isRestaurant
                  ? 'طلبات المطعم'
                  : _isDriver
                  ? 'طلباتي المسندة'
                  : 'طلباتي',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (!_isLoading && _orders.isEmpty)
              const Text('لا توجد طلبات حالياً.')
            else
              ..._orders.map(_orderCard),
          ],
        ),
      ),
    );
  }
}

class DriverHomeScreen extends WaselHomeScreen {
  const DriverHomeScreen({
    super.key,
    required super.api,
    required super.session,
    required super.onLogout,
  }) : assert(session.roles.contains('DRIVER'));
}

class RestaurantHomeScreen extends WaselHomeScreen {
  const RestaurantHomeScreen({
    super.key,
    required super.api,
    required super.session,
    required super.onLogout,
  }) : assert(session.roles.contains('RESTAURANT_OWNER') || session.roles.contains('RESTAURANT_STAFF'));
}
