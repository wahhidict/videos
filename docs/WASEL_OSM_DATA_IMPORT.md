# WASEL OSM data intake — Damascus

Status: preparation pipeline documented; no OSM data has been imported into production Supabase yet.

## Source and licensing

- Source extract: [Geofabrik Syria OSM extract](https://download.geofabrik.de/asia/syria/index.html)
- Expected current file name: `syria-latest.osm.pbf` (the public listing reports approximately 79.4 MB at the time this workflow was prepared).
- Geofabrik's public extract omits contributor personal metadata. Download the file once, retain its checksum and source timestamp, and reuse the local copy for all processing stages. Do not repeatedly download the same extract.
- OSM-derived data is licensed under ODbL 1.0. Preserve `© OpenStreetMap contributors` attribution and publish the required database licensing notices.

## Geographic scope

The first product scope is Damascus metropolitan service area, with an approved delivery-zone buffer. Do not treat the Syria country extract, a rectangular bounding box, or the five demo restaurant coordinates as the delivery boundary.

The current approximate processing envelope is only a staging convenience around Damascus (roughly 36.15–36.42 E, 33.42–33.62 N). It is deliberately broader than the dense city centre and is not an authoritative municipal or delivery-zone polygon. Before a production import:
1. Identify and inspect the relevant OSM administrative boundary relation(s) and their `admin_level`, names and geometry.
2. Have the operator approve the delivery coverage polygon independently of administrative boundaries.
3. Save the approved polygon as a versioned GeoJSON artifact and use it to clip roads, places and vector tiles consistently.
4. Keep a buffer outside the service polygon so routing can reach boundary addresses, but do not allow order creation outside the approved service polygon.

## Reproducible preparation

Run this in a Linux build environment with Osmium Tool installed. Keep the downloaded source and generated outputs outside Git; do not commit PBF or PMTiles binaries.

```bash
mkdir -p data/osm/damascus
cd data/osm/damascus

# Download once; keep the exact file for this import run.
curl -fL --retry 3 \
  https://download.geofabrik.de/asia/syria-latest.osm.pbf \
  -o syria-latest.osm.pbf

sha256sum syria-latest.osm.pbf > syria-latest.osm.pbf.sha256
osmium fileinfo -e syria-latest.osm.pbf > source-fileinfo.txt

# Temporary staging extract only. Replace this rectangle with the
# approved polygon extract before production import.
osmium extract \
  --bbox 36.15,33.42,36.42,33.62 \
  --strategy=complete_ways \
  -o damascus-staging.osm.pbf \
  syria-latest.osm.pbf

osmium fileinfo -e damascus-staging.osm.pbf > staging-fileinfo.txt
```

The staging extract is not yet a production dataset. Once the approved polygon is available, regenerate the extract with `osmium extract --polygon approved-damascus-buffer.geojson --strategy=complete_ways`.

## Import gates

### Place/address index

- Extract named places, neighbourhoods, streets, amenities and address features from the approved OSM extract.
- Normalize Arabic and English names without discarding original OSM tags.
- Populate `public.map_places`, including `search_text` and structured `address_parts`.
- Preserve `osm_type` + `osm_id` as the stable source identity; use an upsert so a future refresh does not duplicate records.
- Validate geometry types, invalid geometries, duplicate OSM identities, Arabic name coverage and counts by `place_type`.

### Routing graph

- Build a routable graph from drivable road classes only; exclude footways, paths and non-drivable ways.
- Respect `oneway`, roundabouts, access restrictions, turn restrictions where supported, and road class.
- Split ways at graph intersections, assign stable vertex IDs, and calculate directional travel costs from length and a documented speed model.
- Map one-way reverse traversal to `reverse_cost = -1`; never encode a prohibited direction as a zero-cost edge.
- Import into a staging table first. Validate connected components, isolated edges, duplicate segments, geometry length, and route samples before replacing `public.map_road_edges`.
- Keep routing RPCs server-only. Never grant direct client reads on the raw graph.

### Vector map archive

- Generate vector tiles/PMTiles from the same approved regional extract, with a WASEL MapLibre style and Arabic-first label selection.
- Upload the archive to a dedicated Supabase Storage bucket. Client access is read-only; no anonymous or authenticated writes.
- Before enabling it in Flutter, verify HTTP Range (206) responses, cache headers, archive integrity, storage egress, Android memory and cold-start performance.

## Current Supabase state

- `public.map_places`: exists, RLS enabled, zero client policies, currently empty.
- `public.map_road_edges`: exists, RLS enabled, zero client policies, currently empty.
- `wasel_map_search_places` and `wasel_map_reverse_lookup`: deployed as bounded read-only RPCs for the Damascus staging envelope. Both are executable by anon/authenticated, but return no rows until the place import is completed.
- Routing RPC, PMTiles bucket/archive and MapLibre Flutter migration are not deployed.
- Existing Flutter screens still use `flutter_map`, the public OSM raster tile URL and Photon for address lookup. Do not remove the legacy flow until the Supabase/MapLibre replacement passes the acceptance tests.

## Refresh policy

- Keep one immutable source snapshot per import release, with source date, checksum, extraction polygon version and import report.
- Use OSM replication diffs only after a tested, repeatable update process exists. Until then, refresh by preparing a new snapshot and validating it in staging.
- Never truncate live map tables before a new snapshot has passed validation. Use staging tables and a controlled swap/transaction.


## Automated candidate-extraction workflow

A repeatable staging script is committed at `scripts/osm/prepare-damascus.sh`. It:
- downloads one public Geofabrik Syria PBF snapshot if no local copy exists;
- records SHA-256 and source metadata;
- clips a temporary Damascus envelope (not a final coverage boundary);
- extracts administrative-boundary relations and place candidates with complete referenced members;
- exports reviewable GeoJSON files.

The manual GitHub Actions workflow is `.github/workflows/prepare-damascus-osm.yml`. It is also configured to run when the extraction script/workflow changes on `wasel-supabase-unification`, and uploads a short-lived review artifact. The corrected workflow completed successfully in run `52047251639` and produced artifact `wasel-damascus-osm-candidates` (artifact ID `17950513762`).

Candidate boundary GeoJSON is for inspection only. It must not be used to activate delivery coverage without review and an explicitly approved polygon.


### Expanded candidate outputs

The preparation script now also exports separate review files for:
- drivable-road candidates (major and local road classes);
- OSM address features carrying `addr:housenumber`;
- amenity features for map POIs.

These are source candidates only, not production-ready search or routing tables. The road GeoJSON still needs a topology/turn-restriction-aware graph build; address/amenity imports need tag normalization and quality checks before upsert into `map_places`. The corrected candidate workflow now completes successfully; see the verified output inventory below.


## Latest extraction run notes (2026-12-27)

- Earlier run `52046088503` produced an incomplete 5.2 MB artifact; it was retained only as a staging source and is not the final candidate package.
- Run `52046536594` failed because the runner could not connect to Geofabrik. The pipeline was then changed to reuse the previously captured PBF, locate the archive's PBF file robustly, and continue offline from that immutable snapshot.
- Corrected run `52047251639` completed successfully and produced artifact `17950513762` (7.63 MB ZIP). The artifact includes the bounded PBF, separate boundary/place/road/address/amenity GeoJSON, checksums, and a manifest.
- The extracted staging envelope remains `36.15,33.42,36.42,33.62`; it is not a service-area polygon and must not be used to approve delivery coverage.
- Candidate inventory from the successful artifact: 119 administrative relation polygons in the review-only layer; 55 place candidates; 21,879 road LineString ways; 503 address features; and 6,093 amenity features. The broader administrative export contains 275 mixed features because it includes relation members and other referenced features; use the filtered review layer for boundary analysis.
- The review layer contains OSM relation `7328462`, `محافظة دمشق` / Damascus Governorate, `admin_level=4`, with valid MultiPolygon geometry and bounds `36.1971499,33.4586056,36.3559115,33.5718338`. This is a governorate boundary candidate, **not an approved WASEL delivery polygon**. Keep it as a map clipping/reference candidate only until the service area is explicitly approved.
- No OSM features have been imported into `map_places` or `map_road_edges`; no PMTiles archive has been generated or uploaded. Candidate review and topology-aware road-graph generation remain required before routing is enabled.


## Expanded basemap candidate snapshot (run 52047785775)

The OSM preparation pipeline was expanded to include the cartographic context needed for a polished city map, not just routing and address search.

- Artifact ID: `17951326633`, name `wasel-damascus-osm-candidates`, 16.88 MB ZIP.
- Candidate GeoJSON counts before clipping/normalization:
  - roads: 21,879 LineString ways (plus referenced nodes/areas in the raw export);
  - buildings: 168,836 raw features (the normalized tile layer keeps only polygonal building features);
  - landuse/leisure/natural: 9,573 raw features;
  - water/natural waterway: 665 raw features;
  - amenities: 6,093;
  - addresses: 503;
  - place candidates: 55;
  - administrative review polygons: 119.
- The new `scripts/osm/prepare-vector-layers.py` clips and normalizes these sources against the verified OSM Damascus Governorate relation 7328462. This boundary is used only to clip the basemap; it does not set WASEL delivery coverage.
- The PMTiles builder uses Tippecanoe for zoom levels 8–16 and the Protomaps PMTiles CLI for archive conversion/verification. The build workflow is `.github/workflows/build-damascus-pmtiles.yml`.
- A WASEL MapLibre style template is committed at `apps/mobile/assets/maps/wasel-damascus-style.json`. Its source URLs point to the public static map-assets bucket in Supabase. The style is not connected to Flutter yet, and its Arabic glyph PBF files have not been generated/uploaded.
- Supabase bucket `wasel-map-assets` now exists as public-read, service-role-write static map storage, with a 100 MiB per-object limit and explicit PMTiles/JSON/protobuf MIME types. No archive or glyph files have been uploaded yet.


## Arabic glyph and publication pipeline

- Self-hosted glyph ranges are generated from the pinned MapLibre demotiles Noto Sans Regular stack (SIL Open Font License 1.1), covering Latin and Arabic codepoint ranges needed by Damascus labels.
- Both light and dark WASEL styles reference the same glyph path in Supabase Storage.
- The PMTiles workflow has an optional upload step using GitHub Actions secrets SUPABASE_URL and SUPABASE_SECRET_KEY. It uploads the 7.2 MB PMTiles archive, styles and glyph PBFs into the public-read wasel-map-assets bucket and validates byte-range access. Missing secrets cause a clear skip, not a build failure.


## Noto Sans licensing and map asset publication
- The glyph preparation script downloads the Noto Sans Regular license text from the same pinned MapLibre demotiles commit as the glyph PBFs.
- The PMTiles artifact includes the license file alongside all 11 glyph ranges.
- Automatic upload now requires only the GitHub Actions secret SUPABASE_SECRET_KEY; the Supabase project URL is configured as a non-secret constant in the workflow.
