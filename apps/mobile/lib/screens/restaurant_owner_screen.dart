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
    final timePattern = RegExp(r'^([01][0-9]|2[0-3]):[0-5][0-9]');
    if (!timePattern.hasMatch(_opensAt.text.trim()) ||
        !timePattern.hasMatch(_closesAt.text.trim())) {
      setState(() => _error = 'اكتب الوقت بصيغة 09:00 مثلاً.');
      return;
    }
    if (_restaurant == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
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
