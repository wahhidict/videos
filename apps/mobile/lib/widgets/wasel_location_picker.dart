import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// Map picker centered on Damascus. The fixed pin represents the map center;
/// users move the map underneath it to select an exact delivery/restaurant point.
class WaselLocationPicker extends StatefulWidget {
  const WaselLocationPicker({
    super.key,
    required this.initialLatitude,
    required this.initialLongitude,
    this.title = 'تحديد الموقع على الخريطة',
    this.coveragePolygonGeoJson,
  });

  final double? initialLatitude;
  final double? initialLongitude;
  final String title;
  final String? coveragePolygonGeoJson;

  @override
  State<WaselLocationPicker> createState() => _WaselLocationPickerState();
}

class _WaselLocationPickerState extends State<WaselLocationPicker> {
  static const LatLng damascus = LatLng(33.5138, 36.2765);
  static const String _tileUrl = String.fromEnvironment(
    'MAP_TILE_URL',
    defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  );
  final MapController _mapController = MapController();
  LatLng? _center;
  bool _locating = false;
  String? _message;
  String _addressLabel = 'حرّك الخريطة لتحديد العنوان';
  final TextEditingController _searchController = TextEditingController();
  Timer? _reverseTimer;
  bool _searching = false;
  List<LatLng> _coveragePoints = [];

  @override
  void initState() {
    super.initState();
    final lat = widget.initialLatitude;
    final lng = widget.initialLongitude;
    final hasValidInitialPoint =
        lat != null &&
        lng != null &&
        lat.isFinite &&
        lng.isFinite &&
        lat >= -90 &&
        lat <= 90 &&
        lng >= -180 &&
        lng <= 180;
    _center = hasValidInitialPoint ? LatLng(lat, lng) : damascus;
    try {
      final geometry = jsonDecode(
        widget.coveragePolygonGeoJson ?? '',
      ) as Map<String, dynamic>;
      final coordinates = geometry['coordinates'] as List;
      final ring = coordinates.first as List;
      _coveragePoints = ring
          .map(
            (point) => LatLng(
              (point[1] as num).toDouble(),
              (point[0] as num).toDouble(),
            ),
          )
          .toList();
    } catch (_) {
      _coveragePoints = [];
    }
  }

  @override
  void dispose() {
    _reverseTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _scheduleAddressLookup(LatLng point) {
    _reverseTimer?.cancel();
    _reverseTimer = Timer(const Duration(milliseconds: 900), () {
      _lookupAddress(point);
    });
  }

  Future<void> _lookupAddress(LatLng point) async {
    try {
      final uri = Uri.https('photon.komoot.io', '/reverse', {
        'lat': point.latitude.toString(),
        'lon': point.longitude.toString(),
        'lang': 'ar',
      });
      final response = await http.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final features = data['features'] as List? ?? const [];
      if (features.isEmpty || !mounted || _center != point) return;
      final properties =
          (features.first as Map<String, dynamic>)['properties']
              as Map<String, dynamic>? ??
          {};
      final parts =
          [
                properties['name'],
                properties['street'],
                properties['district'],
                properties['city'],
              ]
              .where(
                (value) => value != null && value.toString().trim().isNotEmpty,
              )
              .map((value) => value.toString())
              .toSet()
              .toList();
      if (parts.isNotEmpty) {
        setState(() => _addressLabel = parts.join('، '));
      }
    } catch (_) {
      // Address lookup is optional; the coordinates remain selectable.
    }
  }

  Future<void> _searchAddress(String query) async {
    if (query.trim().isEmpty) return;
    setState(() {
      _searching = true;
      _message = null;
    });
    try {
      final uri = Uri.https('photon.komoot.io', '/api/', {
        'q': query.trim(),
        'limit': '6',
        'lat': (_center ?? damascus).latitude.toString(),
        'lon': (_center ?? damascus).longitude.toString(),
        'lang': 'ar',
      });
      final response = await http.get(uri).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) throw Exception('search failed');
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final features = (data['features'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
      if (!mounted) return;
      if (features.isEmpty) {
        setState(() => _message = 'لم نعثر على هذا العنوان. جرّب اسماً آخر.');
        return;
      }
      await showModalBottomSheet<void>(
        context: context,
        builder: (sheetContext) => Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'نتائج البحث',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                  ),
                ),
                ...features.map((feature) {
                  final properties =
                      feature['properties'] as Map<String, dynamic>? ?? {};
                  final coordinates =
                      (feature['geometry']
                              as Map<String, dynamic>)['coordinates']
                          as List;
                  final title =
                      [
                            properties['name'],
                            properties['street'],
                            properties['district'],
                            properties['city'],
                          ]
                          .where(
                            (value) =>
                                value != null && value.toString().isNotEmpty,
                          )
                          .map((value) => value.toString())
                          .toSet()
                          .join('، ');
                  return ListTile(
                    leading: const Icon(Icons.location_on_outlined),
                    title: Text(title.isEmpty ? 'موقع على الخريطة' : title),
                    onTap: () {
                      final point = LatLng(
                        (coordinates[1] as num).toDouble(),
                        (coordinates[0] as num).toDouble(),
                      );
                      _mapController.move(point, 16);
                      setState(() {
                        _center = point;
                        _addressLabel = title;
                      });
                      Navigator.pop(sheetContext);
                    },
                  );
                }),
              ],
            ),
          ),
        ),
      );
    } catch (_) {
      if (mounted) setState(() => _message = 'تعذر البحث حالياً. حاول مجدداً.');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _useCurrentLocation() async {
    setState(() {
      _locating = true;
      _message = null;
    });
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!mounted) return;
      if (!enabled) {
        setState(() => _message = 'فعّل خدمة الموقع GPS ثم حاول مجدداً.');
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (!mounted) return;
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (!mounted) return;
      }
      if (permission == LocationPermission.denied) {
        setState(
          () => _message =
              'لم يتم السماح بالوصول إلى الموقع. يمكنك تحريك الخريطة يدوياً.',
        );
        return;
      }
      if (permission == LocationPermission.deniedForever) {
        setState(
          () => _message = 'إذن الموقع مرفوض نهائياً. فعّله من إعدادات الهاتف أو اختر الموقع يدوياً.',
        );
        return;
      }
      final position = await Geolocator.getCurrentPosition();
      if (!mounted) return;
      final point = LatLng(position.latitude, position.longitude);
      _mapController.move(point, 16);
      setState(() => _center = point);
      _scheduleAddressLookup(point);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _message = 'تعذر تحديد موقعك الحالي. حرّك الخريطة يدوياً.',
      );
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Column(
          children: [
            Expanded(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned(
                    top: 12,
                    left: 12,
                    right: 12,
                    child: Material(
                      elevation: 4,
                      borderRadius: BorderRadius.circular(16),
                      child: TextField(
                        controller: _searchController,
                        textInputAction: TextInputAction.search,
                        onSubmitted: _searchAddress,
                        decoration: InputDecoration(
                          hintText: 'ابحث عن حي أو شارع أو مكان',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _searching
                              ? const Padding(
                                  padding: EdgeInsets.all(14),
                                  child: SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                )
                              : IconButton(
                                  icon: const Icon(Icons.arrow_forward),
                                  onPressed: () =>
                                      _searchAddress(_searchController.text),
                                ),
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                  ),
                  FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: _center ?? damascus,
                      initialZoom: widget.initialLatitude == null ? 11.5 : 15,
                      onPositionChanged: (camera, hasGesture) {
                        if (hasGesture && mounted) {
                          setState(() => _center = camera.center);
                          _scheduleAddressLookup(camera.center);
                        }
                      },
                    ),
                    children: [
                      TileLayer(
                        urlTemplate: _tileUrl,
                        userAgentPackageName: 'com.wasel.platform.wasel_mobile',
                      ),
                      if (_coveragePoints.length >= 4)
                        PolygonLayer(
                          polygons: [
                            Polygon(
                              points: _coveragePoints,
                              color: const Color(0x33C9431F),
                              borderColor: const Color(0xFFC9431F),
                              borderStrokeWidth: 3,
                              isFilled: true,
                            ),
                          ],
                        ),
                      RichAttributionWidget(
                        attributions: [
                          TextSourceAttribution('© OpenStreetMap contributors'),
                        ],
                      ),
                    ],
                  ),
                  const IgnorePointer(
                    child: Icon(
                      Icons.location_pin,
                      size: 48,
                      color: Color(0xFFC9431F),
                    ),
                  ),
                  Positioned(
                    bottom: 64,
                    right: 12,
                    child: FilledButton.tonalIcon(
                      onPressed: _locating ? null : _useCurrentLocation,
                      icon: _locating
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.my_location),
                      label: const Text('موقعي الحالي'),
                    ),
                  ),
                  Positioned(
                    bottom: 12,
                    left: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _addressLabel,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.all(10),
                child: Text(
                  _message!,
                  style: const TextStyle(color: Colors.red),
                  textAlign: TextAlign.center,
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _center == null
                      ? null
                      : () => Navigator.pop(context, _center),
                  child: const Text('اعتماد هذا الموقع'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
