# WASEL Maps — OpenStreetMap, MapLibre and Supabase

Last verified: 2026-12-27. All work described here is isolated on branch `wasel-supabase-unification` and remains in Draft PR #3; it has not been merged into the production basis branch.

## Current implementation status

- Damascus OSM vector basemap built, verified and hosted in Supabase Storage.
- MapLibre is wired into the restaurant location picker, customer delivery-address picker, and customer order-tracking map.
- Place/address lookup data is imported and searchable through bounded Supabase RPCs.
- The directed OSM road graph is fully imported into Supabase Postgres/PostGIS and the server-only pgRouting function returns route geometry.
- Routing is still a controlled preview, not production navigation: turn restrictions are not imported, costs are static estimates rather than live traffic, and selected city-pair tests show detours that require further QA.
- Supabase Auth/Edge Functions have not replaced the current NestJS/Neon application backend. No production cutover has occurred.
- The Damascus demo service-zone record has no coverage polygon. It is not a validated delivery area, and the OSM governorate clipping envelope must never be treated as delivery coverage.

## Verified live assets and data

### Static basemap

The GitHub Actions build/publish run `52164953454` completed successfully. It built the PMTiles archive (7,539,421 bytes, vector zooms 8–16), validated the archive, uploaded assets, and verified an HTTP byte-range read.

A direct query of Supabase Storage confirmed 15 objects in the public-read bucket `wasel-map-assets`:
- Damascus PMTiles archive.
- Light and dark MapLibre style JSON.
- Noto Sans Regular glyph PBF ranges for Arabic and Latin (11 ranges).
- Font licence file.

The styles are WASEL-owned and reference the Supabase-hosted PMTiles and glyph paths. OSM attribution `© OpenStreetMap contributors` is included. OSM data is ODbL-licensed; preserve attribution and assess obligations for derived databases.

The map archive includes roads, buildings, landuse, water, amenities, addresses, places and administrative boundaries. OSM relation 7328462 is used only as a basemap clipping envelope, not as the WASEL delivery coverage polygon.

### Place and address lookup

Current verified counts in `public.map_places`:
- 403 imported OSM place/address records.
- 275 records have Arabic names.
- 257 records are classified as addresses.
- 44 city/town/suburb/quarter/neighbourhood locality records.
- 16 POI-type records in the tracked type summary.

The 403-row import was built from the reviewed Damascus OSM candidate artifact. It deduplicates by OSM type/ID, preserves Arabic/English place labels and address fields, and strips phone, email, website, opening-hours and contact fields. The reproducible seed/import sources are:
- `supabase/seed/damascus_map_places.sql`
- `scripts/osm/prepare-map-place-import.py`
- `.github/workflows/import-damascus-map-places.yml`

The import workflow succeeded as run `52168468809`. Public lookup was tested under the `anon` role. Searching for `كازية الفيلات الغربية` returned a matching place with Arabic name and coordinates. Search for `باب توما` and reverse lookup were also tested. The public lookup functions are bounded, read-only RPCs; the raw table does not grant arbitrary client writes.

### Road graph and routing

The directed OSM road graph import workflow `52169531812` completed successfully. Supabase reports:
- 142,711 directed road segments.
- 21,186 distinct OSM ways.
- 24,390 segments with a one-way restriction in one direction.
- 14,835 named segments.

Source preparation and import are reproducible through:
- `scripts/osm/prepare-damascus-road-graph.py`
- `.github/workflows/import-damascus-road-graph.yml`
- `supabase/migrations/20261227204305_wasel_damascus_road_graph_import_rpc.sql`
- `supabase/migrations/20261227204600_wasel_road_graph_geodesic_tolerance.sql`

Import batches use a service-role-only RPC, fixed search path, endpoint/bounds/type checks and unique OSM way/segment upserts. The minimum geography-length tolerance is 0.9 m to avoid rejecting a valid 0.999081 m segment due to WGS84 spheroid rounding; all other validation remains in place. RLS stays default-deny for client access to raw road edges.

The routing RPC is `public.wasel_map_route`, executed only by `service_role`. It uses pgRouting Dijkstra and returns GeoJSON geometry, distance, static duration and snap distances. A snap guard caps both origin and destination to 100 m from a driveable graph node; when no road is close enough, it returns no route instead of snapping to an unrelated distant road. The guard source is `supabase/migrations/20261227205400_wasel_route_snap_distance_guard.sql`.

Routing smoke tests verified:
- A two-way road segment returned a 9.75 m route with zero snap offsets.
- A one-way segment returned the permitted 22.5 m forward route.
- The reverse direction did not travel against the one-way edge; it found a 5.66 km alternative loop in the imported graph.
- A candidate place with a nearest road 150.5 m away returned no route under the 100 m snap cap.

Important quality limitation: some close point pairs in central Damascus generated unexpectedly long routes (for example, about 3.56 km for a close pair near the Umayyad Square demo coordinates). This can be caused by one-way restrictions, network connectivity or approximate demo pins, but it must be investigated against verified field routes before exposing route distances/ETAs as production guidance. Turn restrictions are not yet imported, so this is not turn-aware production navigation. Static duration values are based on OSM maxspeed or conservative road-class fallback speeds; they do not represent live traffic.

## Flutter integration

MapLibre Flutter 0.5.0 and the Android API 24 minimum SDK are in place. The widget `apps/mobile/lib/widgets/wasel_maplibre_location_picker.dart` uses:
- The Supabase-hosted WASEL light/dark style and PMTiles assets.
- Client-safe Supabase publishable key only; never the secret/service-role key.
- Bounded place search and reverse-lookup RPCs.
- Arabic UI, current-location action, fixed-center pin and service-zone overlay support.

MapLibre is wired into:
1. `apps/mobile/lib/screens/restaurant_owner_screen.dart` — restaurant location selection.
2. `apps/mobile/lib/screens/restaurant_menu_screen.dart` — customer delivery-address selection.
3. `apps/mobile/lib/screens/order_tracking_screen.dart` — driver and drop-off markers; route polyline only when a valid server route is supplied.

The tracking screen does not invent a straight-line route or ETA. The older picker file remains as a rollback/reference implementation. `flutter_map` remains in the dependency set until remaining usages are reviewed and on-device QA is complete.

A debug APK built successfully from the MapLibre screen-integration source and was uploaded as a GitHub Actions artifact. It is a debug build, not a release-signed production APK. Physical Android visual QA is still needed for tile loading, Arabic glyphs, GPS permissions, camera movement, low-network behavior, memory use and scrolling performance.

## Security and backend boundaries

- `wasel-map-assets` is public-read static map content; writes use server-side service role.
- `map_places` exposes only bounded read-only lookup through the approved RPCs.
- `map_road_edges` stays RLS-enabled with no anon/authenticated read policy or grants.
- `wasel_map_route` is executable only by service_role. Do not grant direct route-graph access to Flutter.
- The import RPCs are service-role-only and accept bounded batches; never place the Supabase secret in Flutter, React, GitHub source, or a public endpoint.
- Supabase currently has zero live `auth.users`; demo customer/driver/restaurant records are application profiles, not working login accounts.

## Current production boundary

The current app API continues to use the NestJS/Neon backend for orders, identity and the existing driver-location contract. The MapLibre map renderer and Supabase map datasets do not by themselves mean the application backend has been migrated. No Supabase Edge Function has yet replaced the full NestJS API, and route RPC results are not yet wired into the production order-tracking API.

Do not shut down Neon/NestJS or cut traffic over until Supabase Auth/invitation, RLS actor/tenant tests, order/financial migrations, Storage upload/download, Realtime authorization, API parity, data reconciliation, shadow traffic and rollback are all validated. Financial invariants remain unchanged.

## Remaining release gates

1. Confirm real Damascus delivery coverage polygon and verify every restaurant/customer/driver point against it. Current demo zone polygon is NULL.
2. Validate road routes against representative field routes, inspect suspicious detours, add OSM turn restrictions and consider better edge snapping/route geometry simplification before production navigation.
3. Add a server-side Edge Function/API adapter that authenticates the user and verifies assigned-order/tenant scope before calling the service-role route RPC. Never call it directly from Flutter.
4. Complete end-to-end GPS/order authorization and stale-location tests; Realtime may replace polling only after authorization/reconnect tests pass.
5. Complete Android on-device visual/performance QA and create a release-signed build only with an owner-controlled signing key.
6. Complete Supabase Auth and backend migration, reconcile records and rehearse rollback before any cutover.


## Latest routing performance update — 2026-12-28

- Added `public.map_road_nodes`, a 130,856-row graph vertex table with GiST spatial index `map_road_nodes_geom_gix`.
- `wasel_map_route` now snaps each endpoint through an indexed KNN query (`ORDER BY geom <-> point LIMIT 1`) rather than scanning both endpoints of all 142,711 road segments.
- Live `EXPLAIN ANALYZE` confirmed an `Index Scan using map_road_nodes_geom_gix`; measured execution was about 21 ms on a warm database for nearest-node lookup (planning time about 270 ms in that run).
- A two-way segment smoke test returned 9.75 m with zero snap offsets; the permitted direction of a one-way segment returned 22.48 m. The RPC still enforces a 100 m maximum snap and is executable only by `service_role`.
- The service-role road import RPC now upserts corresponding endpoint nodes along with each future batch; a full refresh helper can reconcile/remove orphan vertices after a bulk graph replacement.
- Source migration: `supabase/migrations/20261228000100_wasel_road_node_spatial_index.sql` (applied to the live Supabase project).

## Android artifact verification — 2026-12-28

- GitHub Actions mobile run `52170869823` passed formatting, Dart analysis, Flutter tests, Android debug APK build and artifact upload on branch commit `702de720a8d55c56291f95e8b9ee6a13188f234a`.
- Artifact ID `18000556579` contains `app-debug.apk` (about 214 MiB). Extracted APK SHA-256: `02747e1bc0c8f7f4d8b2e51cbfa4192bcc66b20c0c0aeb6a766810fedc3d028b`.
- This is a debug APK, not a release-signed production build. Physical-device visual/performance QA remains outstanding.
