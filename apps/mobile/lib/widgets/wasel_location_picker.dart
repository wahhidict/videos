import 'package:flutter/material.dart';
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
  });

  final double? initialLatitude;
  final double? initialLongitude;
  final String title;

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

  @override
  void initState() {
    super.initState();
    final lat = widget.initialLatitude;
    final lng = widget.initialLongitude;
    final hasValidInitialPoint = lat != null &&
        lng != null &&
        lat.isFinite &&
        lng.isFinite &&
        lat >= -90 &&
        lat <= 90 &&
        lng >= -180 &&
        lng <= 180;
    _center = hasValidInitialPoint ? LatLng(lat, lng) : damascus;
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
        setState(() => _message =
            'لم يتم السماح بالوصول إلى الموقع. يمكنك تحريك الخريطة يدوياً.');
        return;
      }
      if (permission == LocationPermission.deniedForever) {
        setState(() => _message =
            'إذن الموقع مرفوض نهائياً. فعّله من إعدادات الهاتف أو اختر الموقع يدوياً.');
        return;
      }
      final position = await Geolocator.getCurrentPosition();
      if (!mounted) return;
      final point = LatLng(position.latitude, position.longitude);
      _mapController.move(point, 16);
      setState(() => _center = point);
    } catch (_) {
      if (!mounted) return;
      setState(
          () => _message = 'تعذر تحديد موقعك الحالي. حرّك الخريطة يدوياً.');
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
        body: Column(children: [
          Expanded(
              child: Stack(alignment: Alignment.center, children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _center ?? damascus,
                initialZoom: widget.initialLatitude == null ? 11.5 : 15,
                onPositionChanged: (camera, hasGesture) {
                  if (hasGesture && mounted) {
                    setState(() => _center = camera.center);
                  }
                },
              ),
              children: [
                TileLayer(
                  urlTemplate: _tileUrl,
                  userAgentPackageName: 'com.wasel.platform.wasel_mobile',
                ),
                const RichAttributionWidget(
                  attributions: [
                    TextSourceAttribution('© OpenStreetMap contributors'),
                  ],
                ),
              ],
            ),
            const IgnorePointer(
                child: Icon(Icons.location_pin,
                    size: 48, color: Color(0xFFC9431F))),
            Positioned(
                top: 12,
                right: 12,
                child: FilledButton.tonalIcon(
                  onPressed: _locating ? null : _useCurrentLocation,
                  icon: _locating
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.my_location),
                  label: const Text('موقعي الحالي'),
                )),
            Positioned(
                bottom: 12,
                left: 12,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10)),
                  child: const Text('حرّك الخريطة حتى يصبح الدبوس فوق موقعك'),
                )),
          ])),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text(_message!,
                  style: const TextStyle(color: Colors.red),
                  textAlign: TextAlign.center),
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
                )),
          ),
        ]),
      ),
    );
  }
}
