# WASEL MapLibre assets

## Supabase Storage object layout

The public-read bucket is `wasel-map-assets`. Static OSM map data is public reference content; writes remain service-role only.

| Object path | Content type | Purpose |
|---|---|---|
| `damascus/wasel-damascus.pmtiles` | `application/vnd.pmtiles` | Vector tiles for Damascus |
| `damascus/wasel-damascus-style.json` | `application/json` | Light MapLibre style |
| `damascus/wasel-damascus-dark-style.json` | `application/json` | Dark MapLibre style |
| `glyphs/Noto Sans Regular/{range}.pbf` | `application/x-protobuf` | Self-hosted Latin/Arabic glyph ranges |
| `glyphs/LICENSE.md` | `application/octet-stream` | Noto Sans SIL Open Font License 1.1 |

## Publication

The GitHub Actions PMTiles workflow builds and verifies the archive, prepares glyph ranges and optionally uploads all objects. It requires one repository secret:

- `SUPABASE_SECRET_KEY`: the Supabase secret API key for project `tvylfueqtysgwroeoanm`. Add it under GitHub repository Settings → Secrets and variables → Actions. Never commit it or send it in chat.

The project URL is configured in the workflow. When the secret is absent, upload is skipped and the workflow artifact remains available. When configured, the workflow uploads with the `apikey` header only and validates a byte-range GET from the public object URL.

## Important boundaries

- OSM relation 7328462 (Damascus Governorate) is used only to clip the basemap. It is not the WASEL delivery coverage polygon.
- PMTiles and glyph files are not currently in Supabase Storage; the live bucket object count is zero until the secret is configured and the workflow is rerun.
- The Flutter location picker is not yet migrated to MapLibre. Do not remove the legacy map until the new style, PMTiles and glyph assets have been uploaded and visually verified on Android.
- OSM attribution must remain visible in the map UI.
