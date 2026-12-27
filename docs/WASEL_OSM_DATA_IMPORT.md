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

The manual GitHub Actions workflow is `.github/workflows/prepare-damascus-osm.yml`. It is also configured to run when the extraction script/workflow changes on `wasel-supabase-unification`, and uploads a short-lived review artifact. The workflow has been added to the branch; no successful run/artifact has yet been confirmed.

Candidate boundary GeoJSON is for inspection only. It must not be used to activate delivery coverage without review and an explicitly approved polygon.


### Expanded candidate outputs

The preparation script now also exports separate review files for:
- drivable-road candidates (major and local road classes);
- OSM address features carrying `addr:housenumber`;
- amenity features for map POIs.

These are source candidates only, not production-ready search or routing tables. The road GeoJSON still needs a topology/turn-restriction-aware graph build; address/amenity imports need tag normalization and quality checks before upsert into `map_places`. The updated GitHub Actions run is queued for commit `4eb8dc4218e747f48c78c91bd977958a0b5ddd88`; do not treat artifacts as available until the run completes successfully.


## Latest extraction run notes (2026-12-27)

- Run `52046088503` completed successfully and produced artifact `wasel-damascus-osm-candidates` (5.2 MB). That artifact was generated by the earlier workflow revision and contains only the staging PBF plus the first boundary/place exports; it does **not** contain the later road/address/amenity candidate files or the relation-only boundary review output.
- Inspection of that first boundary GeoJSON showed a mixed feature collection (referenced member objects and boundary/place features), so it is not safe to treat the file as a clean municipal boundary layer.
- Run `52046536594` failed before extraction because the runner could not connect to `download.geofabrik.de:443`. No artifact was produced by that run.
- The script now retries transient download failures more aggressively, supports a pre-existing local source PBF, exports OSM `type`/`id` attributes, and filters review boundaries to polygonal administrative relations only. The workflow artifact list now includes roads, addresses, amenities, boundary review, checksums and a manifest.
- The corrected end-to-end extraction has not yet been confirmed successful. Do not import any candidate file or activate a delivery polygon until that run succeeds and the candidate relation IDs/geometries are reviewed.
