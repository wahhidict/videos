#!/usr/bin/env bash
set -euo pipefail

OUT_DIR="${1:-data/osm/damascus}"
mkdir -p "$OUT_DIR"
cd "$OUT_DIR"

SOURCE_URL="https://download.geofabrik.de/asia/syria-latest.osm.pbf"
SOURCE_FILE="syria-latest.osm.pbf"

if [[ ! -s "$SOURCE_FILE" ]]; then
  curl -fL --retry 3 --retry-delay 2 "$SOURCE_URL" -o "$SOURCE_FILE"
fi

sha256sum "$SOURCE_FILE" > "$SOURCE_FILE.sha256"
osmium fileinfo -e "$SOURCE_FILE" > source-fileinfo.txt

# Staging envelope only. It is not the final delivery coverage polygon.
osmium extract \
  --bbox 36.15,33.42,36.42,33.62 \
  --strategy=complete_ways \
  --overwrite \
  -o damascus-staging.osm.pbf \
  "$SOURCE_FILE"

# Collect all administrative boundary relations in the Damascus envelope.
# Keep complete relation members so the candidate geometries can be inspected.
osmium tags-filter \
  --overwrite \
  -o damascus-admin-boundaries.osm.pbf \
  damascus-staging.osm.pbf \
  r/boundary=administrative

osmium export \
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
  r/place=city,town,suburb,quarter,neighbourhood

osmium export \
  --overwrite \
  -o damascus-place-candidates.geojson \
  damascus-place-candidates.osm.pbf

osmium fileinfo -e damascus-staging.osm.pbf > staging-fileinfo.txt
printf 'Prepared staging data in %s\n' "$OUT_DIR"
