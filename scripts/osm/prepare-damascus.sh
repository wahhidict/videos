#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
OUT_DIR="${1:-data/osm/damascus}"
mkdir -p "$OUT_DIR"
cd "$OUT_DIR"

SOURCE_URL="${OSM_SOURCE_URL:-https://download.geofabrik.de/asia/syria-latest.osm.pbf}"
SOURCE_FILE="${OSM_SOURCE_FILE:-syria-latest.osm.pbf}"
SOURCE_DESCRIPTION="$SOURCE_URL"

# Prefer the immutable staging snapshot already archived by the first
# successful preparation run. This avoids depending on a fresh external
# download when rebuilding candidate layers.
if [[ -n "${OSM_STAGING_PBF:-}" ]]; then
  test -s "$OSM_STAGING_PBF"
  cp "$OSM_STAGING_PBF" damascus-staging.osm.pbf
  SOURCE_DESCRIPTION="Geofabrik Syria staging artifact from workflow run 52046088503"
  sha256sum damascus-staging.osm.pbf > damascus-staging.osm.pbf.sha256
  osmium fileinfo -e damascus-staging.osm.pbf > source-fileinfo.txt
else
  if [[ ! -s "$SOURCE_FILE" ]]; then
    curl -fL \
      --retry 8 \
      --retry-all-errors \
      --retry-delay 5 \
      --retry-max-time 180 \
      --connect-timeout 30 \
      --max-time 900 \
      "$SOURCE_URL" -o "$SOURCE_FILE"
  fi

  sha256sum "$SOURCE_FILE" > "$SOURCE_FILE.sha256"
  osmium fileinfo -e "$SOURCE_FILE" > source-fileinfo.txt

  # Staging envelope only. It is not the final delivery coverage polygon.
  # This workflow reruns on each update to the dedicated unification branch.
  osmium extract \
    --bbox 36.15,33.42,36.42,33.62 \
    --strategy=complete_ways \
    --overwrite \
    -o damascus-staging.osm.pbf \
    "$SOURCE_FILE"
fi

# Collect all administrative boundary relations in the Damascus envelope.
# Keep complete relation members so the candidate geometries can be inspected.
osmium tags-filter \
  --overwrite \
  -o damascus-admin-boundaries.osm.pbf \
  damascus-staging.osm.pbf \
  r/boundary=administrative

osmium export \
  --add-unique-id=type_id \
  --attributes=type,id \
  --overwrite \
  -o damascus-admin-boundary-candidates.geojson \
  damascus-admin-boundaries.osm.pbf

# A compact inventory helps identify the city/municipal boundary without
# guessing an admin_level or selecting a relation by name alone.
osmium tags-filter \
  --overwrite \
  -o damascus-place-candidates.osm.pbf \
  damascus-staging.osm.pbf \
  n/place=city,town,suburb,quarter,neighbourhood \
  w/place=city,town,suburb,quarter,neighbourhood \
  r/place=city,town,suburb,quarter,neighbourhood

osmium export \
  --add-unique-id=type_id \
  --attributes=type,id \
  --overwrite \
  -o damascus-place-candidates.geojson \
  damascus-place-candidates.osm.pbf

# Keep the routable road source separate from the human-place index.
# The final graph builder must still apply access/oneway/turn restrictions.
osmium tags-filter \
  --overwrite \
  -o damascus-road-candidates.osm.pbf \
  damascus-staging.osm.pbf \
  w/highway=motorway,trunk,primary,secondary,tertiary,unclassified,residential,living_street,service

osmium export \
  --add-unique-id=type_id \
  --attributes=type,id \
  --overwrite \
  -o damascus-road-candidates.geojson \
  damascus-road-candidates.osm.pbf

# Address and amenity features support address search and useful map POIs.
osmium tags-filter \
  --overwrite \
  -o damascus-address-candidates.osm.pbf \
  damascus-staging.osm.pbf \
  n/addr:housenumber \
  w/addr:housenumber \
  r/addr:housenumber

osmium export \
  --add-unique-id=type_id \
  --attributes=type,id \
  --overwrite \
  -o damascus-address-candidates.geojson \
  damascus-address-candidates.osm.pbf

osmium tags-filter \
  --overwrite \
  -o damascus-amenity-candidates.osm.pbf \
  damascus-staging.osm.pbf \
  n/amenity \
  w/amenity \
  r/amenity

osmium export \
  --add-unique-id=type_id \
  --attributes=type,id \
  --overwrite \
  -o damascus-amenity-candidates.geojson \
  damascus-amenity-candidates.osm.pbf

# Buildings and land cover improve visual context and neighborhood texture.
osmium tags-filter \
  --overwrite \
  -o damascus-building-candidates.osm.pbf \
  damascus-staging.osm.pbf \
  w/building \
  r/building

osmium export \
  --add-unique-id=type_id \
  --attributes=type,id \
  --overwrite \
  -o damascus-building-candidates.geojson \
  damascus-building-candidates.osm.pbf

osmium tags-filter \
  --overwrite \
  -o damascus-landuse-candidates.osm.pbf \
  damascus-staging.osm.pbf \
  n/landuse w/landuse r/landuse \
  n/leisure w/leisure r/leisure \
  n/natural w/natural r/natural

osmium export \
  --add-unique-id=type_id \
  --attributes=type,id \
  --overwrite \
  -o damascus-landuse-candidates.geojson \
  damascus-landuse-candidates.osm.pbf

osmium tags-filter \
  --overwrite \
  -o damascus-water-candidates.osm.pbf \
  damascus-staging.osm.pbf \
  n/natural=water w/natural=water r/natural=water \
  w/waterway=river,stream,canal,ditch,riverbank

osmium export \
  --add-unique-id=type_id \
  --attributes=type,id \
  --overwrite \
  -o damascus-water-candidates.geojson \
  damascus-water-candidates.osm.pbf

osmium fileinfo -e damascus-staging.osm.pbf > staging-fileinfo.txt

# Produce a relation-only boundary review layer with stable OSM identities.
python3 "$REPO_ROOT/scripts/osm/filter-boundaries.py" damascus-admin-boundary-candidates.geojson damascus-admin-boundary-review.geojson

# Fail closed if any expected candidate output is missing or empty.
for candidate in \
  damascus-admin-boundary-candidates.geojson \
  damascus-admin-boundary-review.geojson \
  damascus-place-candidates.geojson \
  damascus-road-candidates.geojson \
  damascus-address-candidates.geojson \
  damascus-amenity-candidates.geojson \\\n  damascus-building-candidates.geojson \\\n  damascus-landuse-candidates.geojson \\\n  damascus-water-candidates.geojson; do
  test -s "$candidate"
done
sha256sum \
  damascus-admin-boundary-candidates.geojson \
  damascus-admin-boundary-review.geojson \
  damascus-place-candidates.geojson \
  damascus-road-candidates.geojson \
  damascus-address-candidates.geojson \
  damascus-amenity-candidates.geojson \\\n  damascus-building-candidates.geojson \\\n  damascus-landuse-candidates.geojson \\\n  damascus-water-candidates.geojson > candidate-files.sha256
{
  printf 'source=%s\n' "$SOURCE_DESCRIPTION"
  printf 'staging_bbox=36.15,33.42,36.42,33.62\n'
  printf 'generated_at_utc=%s\n' "$(date -u +%FT%TZ)"
  wc -c damascus-*-candidates.geojson damascus-admin-boundary-review.geojson
} > candidate-manifest.txt
test -s candidate-files.sha256
test -s candidate-manifest.txt
printf "boundary_filter=administrative relation polygons only\n" >> candidate-manifest.txt
printf 'Prepared staging data in %s\n' "$OUT_DIR"
