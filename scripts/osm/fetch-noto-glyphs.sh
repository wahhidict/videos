#!/usr/bin/env bash
set -euo pipefail
OUT="${1:-data/osm/damascus/glyphs}"
STACK="Noto Sans Regular"
DEST="$OUT/$STACK"
SOURCE_COMMIT="601ae60796ceceda2cbd2ed3d2ea92d17a84be4b"
BASE_URL="https://raw.githubusercontent.com/maplibre/demotiles/$SOURCE_COMMIT/font/Noto%20Sans%20Regular"
LICENSE_URL="https://raw.githubusercontent.com/maplibre/demotiles/$SOURCE_COMMIT/font/Noto%20Sans%20Regular/LICENSE.md"
RANGES=(0-255 256-511 512-767 768-1023 1024-1279 1280-1535 1536-1791 1792-2047 2048-2303 2304-2559 8192-8447)
mkdir -p "$DEST"
curl --fail --location --retry 5 --retry-all-errors --connect-timeout 20 --max-time 120 "$LICENSE_URL" -o "$OUT/LICENSE.md"
test -s "$OUT/LICENSE.md"
for range in "${RANGES[@]}"; do
  curl --fail --location --retry 5 --retry-all-errors --connect-timeout 20 --max-time 120 \
    "$BASE_URL/$range.pbf" -o "$DEST/$range.pbf"
  test -s "$DEST/$range.pbf"
done
sha256sum "$DEST"/*.pbf > "$OUT/glyph-files.sha256"
{
  printf 'fontstack=%s\n' "$STACK"
  printf 'source=https://github.com/maplibre/demotiles\n'
  printf 'source_commit=%s\n' "$SOURCE_COMMIT"
  printf 'font=Noto Sans Regular (Latin + Arabic coverage)\n'
  printf 'font_license=SIL Open Font License 1.1\n'
  printf 'ranges=%s\n' "${RANGES[*]}"
} > "$OUT/glyph-manifest.txt"
printf 'Prepared %s self-hosted glyph ranges.\n' "${#RANGES[@]}"
