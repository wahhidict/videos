import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:maplibre/maplibre.dart';

import 'package:wasel_mobile/widgets/wasel_maplibre_location_picker.dart';

void main() {
  group('WaselSupabaseMapLookup', () {
    test('search uses the bounded Supabase RPC with the publishable key', () async {
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(
          request.url.path,
          '/rest/v1/rpc/wasel_map_search_places',
        );
        expect(request.headers['apikey'], 'sb_publishable_test');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['p_query'], 'المزة');
        expect(body['p_center_lat'], 33.5138);
        expect(body['p_center_lng'], 36.2765);
        expect(body['p_limit'], 8);
        return http.Response(
          jsonEncode([
            {
              'id': 7,
              'name_ar': 'المزة',
              'name_en': 'Mezzeh',
              'address_parts': {'city': 'دمشق'},
              'latitude': 33.5101,
              'longitude': 36.2452,
            }
          ]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final lookup = WaselSupabaseMapLookup(
        projectUrl: 'https://example.supabase.co/',
        publishableKey: 'sb_publishable_test',
        client: client,
      );
      final rows = await lookup.search(
        '  المزة  ',
        const Geographic(lon: 36.2765, lat: 33.5138),
      );

      expect(rows, hasLength(1));
      expect(rows.single['name_ar'], 'المزة');
      expect(rows.single['lat'], 33.5101);
      expect(rows.single['lng'], 36.2452);
    });

    test('reverse lookup returns null when no OSM feature is nearby', () async {
      final client = MockClient((request) async {
        expect(
          request.url.path,
          '/rest/v1/rpc/wasel_map_reverse_lookup',
        );
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['p_lat'], 33.5138);
        expect(body['p_lng'], 36.2765);
        expect(body['p_radius_m'], 800);
        return http.Response('[]', 200);
      });

      final lookup = WaselSupabaseMapLookup(
        projectUrl: 'https://example.supabase.co',
        publishableKey: 'sb_publishable_test',
        client: client,
      );
      final result = await lookup.reverse(
        const Geographic(lon: 36.2765, lat: 33.5138),
      );

      expect(result, isNull);
    });

    test('refuses to call Supabase without client configuration', () async {
      final lookup = WaselSupabaseMapLookup(
        projectUrl: '',
        publishableKey: '',
      );

      await expectLater(
        lookup.search(
          'المزة',
          const Geographic(lon: 36.2765, lat: 33.5138),
        ),
        throwsStateError,
      );
    });
  });
}
