#!/usr/bin/env bash
set -euo pipefail

# Rebuild and publish the verified Damascus basemap and self-hosted glyph assets.
ROOT="${1:-data/osm/damascus}"
cd "$ROOT"

for layer in roads places addresses amenities buildings landuse water boundaries; do
  test -s "tile-$layer.geojson"
done

tippecanoe \
  --force \
  --output=wasel-damascus.mbtiles \
  --name="WASEL Damascus" \
  --description="OpenStreetMap vector data clipped to the Damascus Governorate reference boundary; not delivery coverage." \
  --attribution="© OpenStreetMap contributors" \
  --minimum-zoom=8 \
  --maximum-zoom=16 \
  --drop-densest-as-needed \
  --extend-zooms-if-still-dropping \
  -L roads:tile-roads.geojson \
  -L places:tile-places.geojson \
  -L addresses:tile-addresses.geojson \
  -L amenities:tile-amenities.geojson \
  -L buildings:tile-buildings.geojson \
  -L landuse:tile-landuse.geojson \
  -L water:tile-water.geojson \
  -L boundaries:tile-boundaries.geojson

pmtiles convert wasel-damascus.mbtiles wasel-damascus.pmtiles
pmtiles show wasel-damascus.pmtiles --metadata > pmtiles-metadata.json
pmtiles verify wasel-damascus.pmtiles
sha256sum wasel-damascus.mbtiles wasel-damascus.pmtiles > tile-archive.sha256

{
  printf 'archive=wasel-damascus.pmtiles\n'
  printf 'attribution=© OpenStreetMap contributors\n'
  printf 'clip_boundary_osm_relation=7328462\n'
  printf 'clip_boundary_role=map-data-only-not-delivery-coverage\n'
  printf 'minzoom=8\n'
  printf 'maxzoom=16\n'
  du -h wasel-damascus.mbtiles wasel-damascus.pmtiles
} > tile-archive-manifest.txt

printf 'Built and verified Damascus PMTiles archive. Not uploaded to Supabase yet.\n'
