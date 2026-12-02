import 'package:flutter/material.dart';

import '../api/wasel_api.dart';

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

  bool get _isDriver => widget.session.roles.contains('DRIVER');
  bool get _isRestaurant => widget.session.roles.any(
        (role) => role == 'RESTAURANT_OWNER' || role == 'RESTAURANT_STAFF',
      );

  String get _roleLabel {
    if (widget.session.roles.contains('CUSTOMER')) return 'زبون';
    if (_isDriver) return 'سائق توصيل';
    if (_isRestaurant) return 'المطعم';
    if (widget.session.roles.contains('SUPER_ADMIN') || widget.session.roles.contains('ADMIN')) return 'الإدارة';
    return widget.session.roles.join('، ');
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final restaurants = await widget.api.listRestaurants();
      final orders = await widget.api.listOrders();
      Map<String, dynamic>? walletData;
      var online = false;
      if (_isDriver) {
        walletData = await widget.api.getDriverWallet();
        online = walletData['profile']?['is_online'] == true;
      }
      if (!mounted) return;
      setState(() {
        _restaurants = restaurants;
        _orders = orders;
        _walletData = walletData;
        _isOnline = online;
      });
    } on WaselApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر تحميل بيانات المنصة.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _toggleOnline(bool online) async {
    setState(() => _error = null);
    try {
      final result = await widget.api.setDriverOnline(online);
      if (mounted) setState(() => _isOnline = result['is_online'] == true);
    } on WaselApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('واصل | WASEL'),
        actions: [
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh), tooltip: 'تحديث'),
          IconButton(onPressed: widget.onLogout, icon: const Icon(Icons.logout), tooltip: 'تسجيل الخروج'),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.account_circle_outlined)),
                title: Text(widget.session.email),
                subtitle: Text('نوع الحساب: $_roleLabel'),
              ),
            ),
            if (_isDriver) ...[
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      value: _isOnline,
                      onChanged: _toggleOnline,
                      title: const Text('متاح لاستلام الطلبات'),
                      subtitle: const Text('يتطلب اعتماد الإدارة وتعيين منطقة خدمة نشطة'),
                    ),
                    if (_walletData != null)
                      ListTile(
                        title: const Text('الرصيد المسبق للعمولات'),
                        trailing: Text(_walletData!['wallet']?['prepaid_balance_p']?.toString() ?? '0.00'),
                      ),
                    if (_walletData != null)
                      ListTile(
                        title: const Text('مستحقات التوصيل على المطاعم'),
                        trailing: Text((_walletData!['receivables'] as List? ?? const []).length.toString()),
                      ),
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
            if (_isLoading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              ),
            if (!_isLoading && !_isRestaurant && !_isDriver &&
                !widget.session.roles.contains('ADMIN') &&
                !widget.session.roles.contains('SUPER_ADMIN')) ...[
              Text('المطاعم النشطة', style: Theme.of(context).textTheme.titleLarge),
              if (_restaurants.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('لا توجد مطاعم نشطة حالياً.'),
                )
              else
                ..._restaurants.map((restaurant) => Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.restaurant)),
                    title: Text(restaurant['name_ar']?.toString() ?? 'مطعم'),
                    subtitle: Text(restaurant['description_ar']?.toString() ?? ''),
                    trailing: Text(restaurant['delivery_fee']?.toString() ?? ''),
                  ),
                )),
            ],
            const SizedBox(height: 12),
            Text(
              _isRestaurant ? 'طلبات المطعم' : _isDriver ? 'طلباتي المسندة' : 'الطلبات',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (!_isLoading && _orders.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('لا توجد طلبات حالياً.'),
              )
            else
              ..._orders.map((order) => Card(
                child: ListTile(
                  title: Text(order['order_number']?.toString() ?? 'طلب'),
                  subtitle: Text(
                    'F: ' + (order['food_amount_f']?.toString() ?? '—') +
                    ' • D: ' + (order['delivery_fee_d']?.toString() ?? '—'),
                  ),
                  trailing: Chip(label: Text(order['status']?.toString() ?? '—')),
                ),
              )),
          ],
        ),
      ),
    );
  }
}
