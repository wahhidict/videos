# WASEL Maps — OpenStreetMap + MapLibre + Supabase

Status: **basemap built and uploaded; restaurant location picker now uses MapLibre**. The map/place and road-routing datasets remain separate import gates, and customer order-tracking now also renders the Supabase-hosted MapLibre basemap with distinct driver/drop-off markers and the backend's driving polyline when present.

## Latest verified milestone — 2026-12-27

- GitHub Actions build/publish run `52164953454` completed successfully on commit `6e5fae6e29518cf66302e761dea4f0dfa3fe15c3`. Duplicate runs `52164959635` and `52164959651` also completed successfully.
- The workflow downloaded the verified Damascus candidate artifact, built Tippecanoe and PMTiles, verified the archive, uploaded the build artifact, published the map assets to Supabase Storage, and completed its HTTP byte-range read check.
- A direct read-only query of `storage.objects` confirmed 15 objects in `wasel-map-assets`: the PMTiles archive (7,539,421 bytes), light/dark style JSON, licence and 11 Noto Sans Regular glyph ranges.
- `apps/mobile/lib/widgets/wasel_maplibre_location_picker.dart` now creates its read-only lookup client from the project's URL and client-safe publishable key. It never uses the Supabase secret/service-role key. The 42-row source snapshot is preserved in `supabase/seed/damascus_map_places.sql` and is idempotent by OSM type/ID.
- `apps/mobile/lib/screens/restaurant_owner_screen.dart` now opens `WaselMapLibreLocationPicker` for restaurant location selection. The MapLibre map style references the published remote PMTiles archive and self-hosted Arabic glyphs.
- The old picker file remains as a rollback/reference path. `order_tracking_screen.dart` still uses the legacy raster `flutter_map` renderer and has **not** yet migrated. The restaurant-owner location flow is now wired to MapLibre.
- `public.map_places` now contains 42 curated OSM city/town/neighbourhood/quarter/suburb records with Arabic names. Search for `باب توما` and reverse lookup at its OSM point were both tested successfully under the `anon` database role. `public.map_road_edges` remains empty, so road routing/ETA is not yet available.
- Android build, tests and on-device visual review for this new screen must pass before the legacy picker is removed. CI after the screen-wiring commit is pending until its workflow run completes.



## Product decision

- Geographic source: OpenStreetMap (OSM), with visible `© OpenStreetMap contributors` attribution.
- Flutter renderer: MapLibre Flutter, replacing the current `flutter_map` renderer after a controlled migration.
- Visual design: WASEL-owned MapLibre style JSON (Arabic-first labels where available), not a third-party branded map theme.
- Runtime backend: Supabase only — Postgres/PostGIS, pgRouting, Edge Functions, Storage and Realtime.
- No Google Maps, Mapbox, MapTiler, Photon, Komoot, OSRM-hosted API or external routing SaaS in the target runtime architecture.

## How the map will look

The WASEL style will define its own visual hierarchy:
- warm off-white land, muted green parks, pale blue water;
- thin local streets, stronger arterial roads and clearly differentiated highways;
- legible Arabic-first labels, with English fallback when Arabic names are absent;
- subdued administrative boundaries and neighbourhood labels;
- custom WASEL restaurant, customer, driver, pickup and drop-off markers;
- high-contrast route casing plus a WASEL green route line;
- light and dark style variants;
- persistent OSM attribution, never hidden behind controls.

MapLibre is the rendering/style engine; it does not supply map data or hosting by itself. The style and map data remain separate assets.

## Map data and Supabase hosting

1. Prepare a bounded OSM extract covering the Damascus metropolitan service area only for the initial launch (start with Damascus and its approved delivery-zone buffer; do not download the whole planet).
2. Produce a vector-tile PMTiles archive and a matching MapLibre style.
3. Store the archive in a dedicated Supabase Storage bucket, with public read only for the public OSM-derived map asset and no client write permission. Keep the style JSON bundled in the app or served from Supabase Storage.
4. Verify HTTP byte-range requests, cache headers, archive size, Android memory use and Supabase Storage limits before switching production screens.
5. Keep an OSM data attribution and licence notice in the map UI and app legal/about screen. OSM data is ODbL-licensed; preserve required notices and assess share-alike obligations for any derived database.

A Supabase-hosted PMTiles archive is the target to avoid a separate map-tile vendor. It is not yet uploaded, and range-request/CDN behavior must be tested before relying on it.

## Search and reverse geocoding

- Remove the current direct Photon calls from the Flutter location picker.
- Import searchable OSM place, street and address features into `public.map_places`.
- Expose narrowly scoped, read-only Supabase RPCs for text search and nearest-feature reverse lookup; enforce result limits and spatial bounds.
- Cache normalized query results in Postgres. Do not send a request on every map pan; debounce and only reverse-lookup after the user pauses.
- Search must degrade gracefully to manual address text + selected coordinates when OSM has no matching name.
- No public Nominatim/Photon runtime dependency is planned.

## Road routing and driver tracking

- Enable pgRouting inside a non-exposed `extensions` schema.
- Import routable OSM road segments into `public.map_road_edges`, with topology vertex IDs, one-way direction, road class and routing costs.
- Build a server-only SQL routing function using pgRouting (for example, Dijkstra/A*) and return GeoJSON geometry, distance and estimated duration.
- Keep the graph restricted to the configured delivery zones; never expose raw road-edge tables to anon/authenticated clients.
- GPS points, assigned-order checks, stale-location logic and Realtime authorization remain in Supabase. Realtime is enabled only after RLS tests pass.
- Do not display straight-line distance as a road ETA. Until a route graph is imported and validated, return route unavailable and continue showing driver/destination markers.

## Database foundation already applied

Migration `202612270020_osm_maps_pgrouting` was added to this branch and applied to Supabase:
- `extensions.pgrouting` and `extensions.pg_trgm` are installed.
- `public.map_road_edges` and `public.map_places` were created with RLS enabled and no client policies (default deny).
- Spatial and graph/search indexes were added.
- Both data tables are currently empty. No routing or geocoding result can be claimed yet.

## Current code that still needs migration

- `apps/mobile/lib/widgets/wasel_location_picker.dart` is retained as a legacy rollback file; the restaurant-owner location screen no longer calls it. It still contains the historical Photon/raster implementation.
- `apps/mobile/lib/screens/order_tracking_screen.dart` currently uses `flutter_map`, OSM raster tiles and a route response from the old API contract.
- `apps/mobile/lib/api/wasel_api.dart` still calls NestJS endpoints for driver location and route.
- The mobile package currently depends on both `flutter_map` and `maplibre`: restaurant location selection uses MapLibre, while order tracking still uses `flutter_map`.
- No Supabase Edge Functions are deployed in the project yet.

## OSM service policy and operational constraints

- The public OSM standard raster tile service is best-effort, has no SLA and can block heavy/inappropriate use. It requires visible attribution, a clear application User-Agent, and compliant caching. It must not be treated as a guaranteed commercial tile CDN.
- Public Nominatim is tightly rate-limited (maximum 1 request/second per application) and is not suitable as a high-volume production geocoder. This design therefore avoids it at runtime.
- OSM data is open; OSM Foundation tile servers are not an unlimited hosting service. The preferred production direction is a bounded OSM extract with tiles hosted in WASEL's Supabase Storage.

## Acceptance gates before enabling in the customer app

1. MapLibre renders the local PMTiles archive on supported Android devices, including byte-range/cache tests.
2. Arabic labels, road hierarchy, dark/light styles, attribution and custom markers pass visual review.
3. OSM place search and reverse lookup work only through Supabase RPC and return bounded results.
4. pgRouting graph import is complete; route tests cover one-way roads, disconnected streets, nearest-edge snapping and unreachable destinations.
5. Driver/customer/admin authorization tests prove no cross-order location leakage.
6. Realtime reconnect and missed-event recovery pass; polling remains a fallback until then.
7. App tests and APK build pass; only then remove the legacy Photon and NestJS map calls.

No Neon/NestJS shutdown or production cutover is implied by this design record.


## Damascus data intake and lookup RPCs

The reproducible source preparation workflow is documented in `docs/WASEL_OSM_DATA_IMPORT.md`. It uses a single public Geofabrik Syria PBF snapshot as an offline source, then clips it to an approved Damascus delivery polygon before import. The temporary rectangular envelope is only for staging and must not be used as the production delivery boundary.

Migration `202612270022_damascus_map_lookup_rpcs` is applied to Supabase:
- `wasel_map_search_places`: bounded, read-only search returning at most 10 place records near a Damascus map centre.
- `wasel_map_reverse_lookup`: bounded nearest-feature lookup with a maximum 1 km radius.
- Both functions are SECURITY DEFINER with a fixed search path and explicit EXECUTE grants to anon/authenticated. Direct reads of `map_places` and `map_road_edges` remain blocked by RLS with no client policies.
- Both RPCs were invoked successfully against the current empty dataset and returned zero rows as expected. They are not yet a working geocoder until the OSM place import is completed.

No road graph, PMTiles archive, Storage bucket, Edge Function, or MapLibre Flutter screen has been deployed by this step.


## Server-side routing RPC (migration 023)

- `public.wasel_map_route(from_lat, from_lng, to_lat, to_lng, max_snap_m)` now delegates pathfinding to `extensions.pgr_dijkstra` over `public.map_road_edges`.
- Execution is granted only to `service_role`; anon and authenticated clients cannot invoke the raw routing function.
- Both endpoints are bounded to the Damascus staging envelope and snapped only to actual graph vertices within a capped distance.
- The function returns no route when the graph is empty, the snap is too distant, or both endpoints resolve to the same vertex. It never substitutes a straight-line path.
- Applied to Supabase as `wasel_damascus_pgrouting_rpc`; tested against the currently empty graph (zero route rows) and checked grants (anon=false, authenticated=false, service_role=true).
- A synthetic two-edge route was also executed inside a transaction and rolled back: pgRouting returned the expected ordered LineString, 237.59 m graph distance, 300 s cost, and zero snap offsets. No test edges were retained in the database.
- Routing costs are expected to represent seconds when the import pipeline is finalized; the OSM graph builder must encode one-way restrictions using `reverse_cost = -1` and validate turn restrictions before production routing is enabled.


## Security hardening update (migration 024)

- `public.map_places` now has one explicit SELECT-only RLS policy for `anon` and `authenticated`; it stores OSM-derived public reference data only.
- `wasel_map_search_places` and `wasel_map_reverse_lookup` now run as SECURITY INVOKER, not SECURITY DEFINER. Both were tested as the `anon` role against a temporary Arabic test feature, then the transaction was rolled back.
- `map_road_edges` remains RLS-enabled with no client policies or client SELECT grants.
- `wasel_map_route` remains SECURITY DEFINER but EXECUTE is revoked from PUBLIC, anon and authenticated; only `service_role` can call it. Its function definition is now committed as migration source `202612270023_damascus_pgrouting_rpc.sql`.
- Migration source `202612270024_public_map_places_read.sql` records the public read policy and invoker-function hardening.
- Current live advisor result: the two WASEL place lookup RPCs no longer appear as public SECURITY DEFINER findings. Remaining SECURITY DEFINER warnings are three PostGIS `st_estimatedextent` overloads managed by the platform and the verified-email/one-time-token account-claim RPC.


## Basemap build and storage preparation

- Successful expanded OSM artifact: workflow run `52047785775`, artifact `17951326633`.
- Candidate sources now include roads, buildings, landuse/leisure/natural, water, amenities, addresses, places and administrative boundaries.
- `scripts/osm/prepare-vector-layers.py` clips and normalizes source layers to OSM relation 7328462 (Damascus Governorate). This is only a basemap clipping envelope, not the WASEL service-zone polygon.
- `scripts/osm/build-damascus-pmtiles.sh` builds a zoom 8–16 vector archive; `.github/workflows/build-damascus-pmtiles.yml` builds and verifies the archive and uploads a short-lived GitHub artifact.
- Supabase Storage bucket `wasel-map-assets` is public-read static map storage. It allows PMTiles, JSON and protobuf assets up to 100 MiB per object. The PMTiles archive, light/dark styles, licence and 11 glyph ranges have now been uploaded and verified.
- Style template: `apps/mobile/assets/maps/wasel-damascus-style.json`. It includes road hierarchy, buildings, green areas, water, amenities, administrative boundaries and Arabic-first labels. Eleven Noto Sans Regular glyph PBF ranges and the SIL OFL licence are now hosted in the configured Supabase glyph path.
- Flutter still uses the old `flutter_map`/Photon/public-raster flow. MapLibre dependency and widget migration are intentionally gated on a successful PMTiles build, glyph assets, Flutter/Dart compatibility and device CI.


## Arabic glyph assets and MapLibre runtime

- The light and dark MapLibre styles use the exact font stack Noto Sans Regular, with glyph URL served from the Supabase map-assets bucket.
- The PMTiles workflow fetches 11 required Latin/Arabic Unicode ranges from a pinned MapLibre demotiles commit, records SHA-256 hashes, and includes the glyph PBFs in its build artifact.
- If GitHub Actions secrets SUPABASE_URL and SUPABASE_SECRET_KEY are configured, the workflow uploads PMTiles, both styles and glyph files to wasel-map-assets, then verifies an HTTP Range read. If secrets are absent, it skips upload safely and preserves the artifact.
- MapLibre Flutter 0.5.0 dependency resolution, Dart analysis and tests passed; the Android debug APK build also succeeded. Android minimum SDK is now set to API 24 as required by MapLibre.
- The restaurant-owner map picker is wired to the new style and published assets. Order tracking remains on the legacy renderer until a separate migration and Android visual QA pass.


## Upload and license gate
- The latest PMTiles build also includes 11 Noto Sans Regular glyph PBF ranges for Latin and Arabic and their upstream SIL Open Font License 1.1 file.
- The upload workflow now needs only one repository Actions secret: SUPABASE_SECRET_KEY. The project URL is fixed to this Supabase project in the workflow; the key value is never printed or committed.
- If the secret is absent, assets remain available as a GitHub artifact and no Supabase Storage object is created. Current live bucket object count remains zero.


## MapLibre picker implementation staged (2026-12-27)

- Added `apps/mobile/lib/widgets/wasel_maplibre_location_picker.dart` as a separate implementation; the existing `wasel_location_picker.dart` and order tracking screen remain unchanged as the rollback path.
- The new widget uses the bundled WASEL light/dark MapLibre styles, Damascus camera defaults, fixed-center selection pin, current-location control, and debounced address lookup.
- Search and reverse lookup call only the bounded Supabase RPCs `wasel_map_search_places` and `wasel_map_reverse_lookup`, using a client publishable key supplied by the app configuration. No service-role key is used in Flutter.
- The new widget is not wired into production screens yet. This is deliberate: the Storage bucket currently has zero map objects, and `map_places` is empty. The widget cannot display the intended Damascus basemap or meaningful address labels until the PMTiles/style/glyph assets and OSM place data are imported.
- Earlier Supabase snapshot before OSM place seeding/upload showed `auth.users=0`, `map_places=0`, `map_road_edges=0`, and zero map objects. This snapshot is superseded by the latest verified state above: 42 place records and 15 Storage objects; `auth.users` and `map_road_edges` remain zero.
- CI is being rerun against the new widget before any screen wiring. Do not remove the legacy picker until the new APK is installed and visually checked on a physical Android device.
