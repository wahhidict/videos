import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:maplibre/maplibre.dart';

/// Public, read-only WASEL map lookup client. The publishable key is a client
/// identifier, never a service-role secret. RLS and RPC grants remain the
/// authorization boundary.
class WaselSupabaseMapLookup {
  /// Uses only the client-safe Supabase publishable key. Never put the
  /// service-role/secret key in a Flutter build.
  factory WaselSupabaseMapLookup.fromEnvironment({http.Client? client}) {
    return WaselSupabaseMapLookup(
      projectUrl: const String.fromEnvironment(
        'SUPABASE_URL',
        defaultValue: 'https://tvylfueqtysgwroeoanm.supabase.co',
      ),
      publishableKey: const String.fromEnvironment(
        'SUPABASE_PUBLISHABLE_KEY',
        defaultValue: 'sb_publishable_NTMHzls_Th-t3vmvm_5M0w_w9Ws9zYY',
      ),
      client: client,
    );
  }

  WaselSupabaseMapLookup({
    required this.projectUrl,
    required this.publishableKey,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String projectUrl;
  final String publishableKey;
  final http.Client _client;

  Future<List<Map<String, dynamic>>> search(
    String query,
    Geographic center,
  ) async {
    final rows = await _rpcList('wasel_map_search_places', {
      'p_query': query.trim(),
      'p_center_lat': center.lat,
      'p_center_lng': center.lon,
      'p_limit': 8,
    });
    // The SQL RPC deliberately names coordinate columns latitude/longitude.
    // Normalize them for the picker UI without changing the database contract.
    return rows
        .map((row) => {...row, 'lat': row['latitude'], 'lng': row['longitude']})
        .toList(growable: false);
  }

  Future<Map<String, dynamic>?> reverse(Geographic point) async {
    final rows = await _rpcList('wasel_map_reverse_lookup', {
      'p_lat': point.lat,
      'p_lng': point.lon,
      'p_radius_m': 800,
    });
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Map<String, dynamic>>> _rpcList(
    String function,
    Map<String, dynamic> body,
  ) async {
    if (projectUrl.isEmpty || publishableKey.isEmpty) {
      throw StateError('Supabase map configuration is missing.');
    }
    final base = projectUrl.replaceAll(RegExp(r'/+$'), '');
    final response = await _client
        .post(
          Uri.parse('$base/rest/v1/rpc/$function'),
          headers: {
            'apikey': publishableKey,
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 12));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw http.ClientException(
        'Map lookup failed with HTTP ${response.statusCode}.',
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! List) {
      throw const FormatException('Unexpected Supabase map response.');
    }
    return decoded.whereType<Map<String, dynamic>>().toList(growable: false);
  }
}

/// New MapLibre implementation. Keep the legacy picker available until the
/// PMTiles/glyph objects are published and this screen passes Android visual QA.
class WaselMapLibreLocationPicker extends StatefulWidget {
  const WaselMapLibreLocationPicker({
    super.key,
    required this.lookup,
    required this.initialLatitude,
    required this.initialLongitude,
    this.title = 'تحديد الموقع على الخريطة',
    this.coveragePolygonGeoJson,
  });

  final WaselSupabaseMapLookup lookup;
  final double? initialLatitude;
  final double? initialLongitude;
  final String title;
  final String? coveragePolygonGeoJson;

  @override
  State<WaselMapLibreLocationPicker> createState() =>
      _WaselMapLibreLocationPickerState();
}

class _WaselMapLibreLocationPickerState
    extends State<WaselMapLibreLocationPicker> {
  static const Geographic _damascus = Geographic(lon: 36.2765, lat: 33.5138);
  static const String _lightStyle = 'assets/maps/wasel-damascus-style.json';
  static const String _darkStyle = 'assets/maps/wasel-damascus-dark-style.json';

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  MapController? _mapController;
  Timer? _reverseTimer;
  Geographic _center = _damascus;
  bool _mapReady = false;
  bool _searching = false;
  bool _locating = false;
  String _address = 'حرّك الخريطة لتحديد الموقع';
  String? _message;
  int _lookupGeneration = 0;
  List<Feature<Polygon>> _coveragePolygons = [];

  List<Feature<Polygon>> _parseCoveragePolygon(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const [];
      final coordinates = decoded['coordinates'];
      final type = decoded['type'];
      final List<dynamic> polygonCoordinates;
      if (type == 'Polygon' && coordinates is List) {
        polygonCoordinates = [coordinates];
      } else if (type == 'MultiPolygon' && coordinates is List) {
        polygonCoordinates = coordinates;
      } else {
        return const [];
      }

      final polygons = <Feature<Polygon>>[];
      for (final rawPolygon in polygonCoordinates) {
        if (rawPolygon is! List) continue;
        final rings = <List<Geographic>>[];
        for (final rawRing in rawPolygon) {
          if (rawRing is! List) continue;
          final ring = <Geographic>[];
          for (final rawPoint in rawRing) {
            if (rawPoint is! List ||
                rawPoint.length < 2 ||
                rawPoint[0] is! num ||
                rawPoint[1] is! num) {
              continue;
            }
            final lon = (rawPoint[0] as num).toDouble();
            final lat = (rawPoint[1] as num).toDouble();
            if (!lon.isFinite ||
                !lat.isFinite ||
                lon < -180 ||
                lon > 180 ||
                lat < -90 ||
                lat > 90) {
              continue;
            }
            ring.add(Geographic(lon: lon, lat: lat));
          }
          if (ring.length >= 3) {
            final first = ring.first;
            final last = ring.last;
            if (first.lon != last.lon || first.lat != last.lat) {
              ring.add(first);
            }
            rings.add(ring);
          }
        }
        if (rings.isNotEmpty && rings.first.length >= 4) {
          polygons.add(Feature(geometry: Polygon.from(rings)));
        }
      }
      return polygons;
    } catch (_) {
      return const [];
    }
  }

  @override
  void initState() {
    super.initState();
    _coveragePolygons = _parseCoveragePolygon(widget.coveragePolygonGeoJson);
    final lat = widget.initialLatitude;
    final lon = widget.initialLongitude;
    if (lat != null &&
        lon != null &&
        lat.isFinite &&
        lon.isFinite &&
        lat >= 33.42 &&
        lat <= 33.62 &&
        lon >= 36.15 &&
        lon <= 36.42) {
      _center = Geographic(lon: lon, lat: lat);
    }
  }

  @override
  void dispose() {
    _reverseTimer?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onCameraMove(MapEventCameraMove event) {
    _center = event.camera.center;
    _scheduleAddressLookup(_center);
  }

  void _scheduleAddressLookup(Geographic point) {
    _center = point;
    _reverseTimer?.cancel();
    final generation = ++_lookupGeneration;
    _reverseTimer = Timer(const Duration(milliseconds: 650), () {
      _resolveAddress(point, generation);
    });
  }

  Future<void> _resolveAddress(Geographic point, int generation) async {
    try {
      final result = await widget.lookup.reverse(point);
      if (!mounted || generation != _lookupGeneration) return;
      final label = _labelFor(result);
      setState(() {
        _center = point;
        if (label.isNotEmpty) _address = label;
        _message = null;
      });
    } catch (_) {
      if (!mounted || generation != _lookupGeneration) return;
      setState(() {
        _center = point;
        _address = 'موقع محدد على الخريطة';
      });
    }
  }

  String _labelFor(Map<String, dynamic>? row) {
    if (row == null) return '';
    final direct = [
      row['name_ar'],
      row['name'],
      row['name_en'],
    ].where((value) => value != null && value.toString().trim().isNotEmpty);
    final parts = direct.map((value) => value.toString().trim()).toList();
    final address = row['address_parts'];
    if (address is Map) {
      for (final key in [
        'house_number',
        'street',
        'suburb',
        'district',
        'neighbourhood',
        'city',
      ]) {
        final value = address[key];
        if (value != null && value.toString().trim().isNotEmpty) {
          parts.add(value.toString().trim());
        }
      }
    }
    return parts.toSet().join('، ');
  }

  Future<void> _search(String rawQuery) async {
    final query = rawQuery.trim();
    if (query.length < 2) {
      setState(() => _message = 'اكتب حرفين على الأقل للبحث.');
      return;
    }
    setState(() {
      _searching = true;
      _message = null;
    });
    try {
      final rows = await widget.lookup.search(query, _center);
      if (!mounted) return;
      if (rows.isEmpty) {
        setState(() => _message = 'لم نعثر على نتيجة ضمن نطاق دمشق.');
        return;
      }
      final selected = await showModalBottomSheet<Map<String, dynamic>>(
        context: context,
        showDragHandle: true,
        builder: (context) => Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Text(
                    'نتائج البحث',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                  ),
                ),
                ...rows.map((row) {
                  final title = _labelFor(row);
                  return ListTile(
                    leading: const Icon(Icons.location_on_outlined),
                    title: Text(title.isEmpty ? 'موقع على الخريطة' : title),
                    subtitle: Text(
                      '${(row['lat'] as num?)?.toStringAsFixed(5) ?? ''}, '
                      '${(row['lng'] as num?)?.toStringAsFixed(5) ?? ''}',
                    ),
                    onTap: () => Navigator.pop(context, row),
                  );
                }),
              ],
            ),
          ),
        ),
      );
      if (selected == null || !mounted) return;
      final lat = (selected['lat'] as num?)?.toDouble();
      final lon = (selected['lng'] as num?)?.toDouble();
      if (lat == null || lon == null) return;
      final point = Geographic(lon: lon, lat: lat);
      setState(() {
        _center = point;
        _address = _labelFor(selected);
      });
      await _mapController?.animateCamera(
        CameraUpdate.position(center: point, zoom: 16),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'تعذر البحث عبر خدمة الخرائط حالياً.');
      }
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
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw StateError('فعّل خدمة GPS ثم حاول مجدداً.');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw StateError('لم يتم منح إذن الموقع. يمكنك تحديده يدوياً.');
      }
      final position = await Geolocator.getCurrentPosition();
      if (!mounted) return;
      final point = Geographic(lon: position.longitude, lat: position.latitude);
      setState(() => _center = point);
      await _mapController?.animateCamera(
        CameraUpdate.position(center: point, zoom: 16),
      );
      _scheduleAddressLookup(point);
    } catch (error) {
      if (mounted)
        setState(
          () => _message = error.toString().replaceFirst('Bad state: ', ''),
        );
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final style = isDark ? _darkStyle : _lightStyle;
    final scheme = Theme.of(context).colorScheme;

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
                  MapLibreMap(
                    options: MapOptions(
                      style: MapStyle.asset(style),
                      initCamera: CameraUpdate.position(
                        center: _center,
                        zoom: widget.initialLatitude == null ? 12 : 15,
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
                      if (_coveragePolygons.isNotEmpty)
                        PolygonLayer(
                          polygons: _coveragePolygons,
                          color: const .literal(Color(0x22F25C2A)),
                          outlineColor: const .literal(Color(0xFFF25C2A)),
                        ),
                    ],
                    onMapCreated: (controller) {
                      _mapController = controller;
                      if (mounted) setState(() => _mapReady = true);
                    },
                    onCameraMove: _onCameraMove,
                    children: const [SourceAttribution(keepExpanded: true)],
                  ),
                  const IgnorePointer(
                    child: Icon(
                      Icons.location_pin,
                      size: 50,
                      color: Color(0xFFF25C2A),
                      shadows: [Shadow(blurRadius: 5, color: Colors.black26)],
                    ),
                  ),
                  Positioned(
                    top: 12,
                    left: 12,
                    right: 12,
                    child: Material(
                      elevation: 3,
                      borderRadius: BorderRadius.circular(16),
                      child: TextField(
                        controller: _searchController,
                        focusNode: _searchFocus,
                        textInputAction: TextInputAction.search,
                        onSubmitted: _search,
                        decoration: InputDecoration(
                          hintText: 'ابحث عن حي أو شارع في دمشق',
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
                                  onPressed: () =>
                                      _search(_searchController.text),
                                  icon: const Icon(Icons.arrow_forward),
                                ),
                          filled: true,
                          fillColor: scheme.surface,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 62,
                    right: 12,
                    child: FilledButton.tonalIcon(
                      onPressed: !_mapReady || _locating
                          ? null
                          : _useCurrentLocation,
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
                    right: 12,
                    left: 12,
                    child: Material(
                      color: scheme.surface,
                      elevation: 2,
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Text(
                          _address,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  _message!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.error),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _mapReady
                      ? () => Navigator.pop(context, _center)
                      : null,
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
