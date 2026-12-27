# WASEL — Supabase-only migration status

Updated: 2026-12-27
Repository: `wahhidict/videos`
Working branch: `wasel-supabase-unification`
Supabase project: `wasel-storage` (`tvylfueqtysgwroeoanm`)

## Decision

The target runtime architecture is Supabase-only for application backend services:

- Supabase Postgres + PostGIS: application data and transactional business rules.
- Supabase Auth: identity and sessions.
- Supabase Storage: private media.
- Supabase Edge Functions: authenticated API orchestration.
- Postgres functions/RPC: atomic order, delivery, wallet, commission and ledger operations.
- Supabase Realtime: authorized order/driver updates.
- Flutter and React: public clients using only Supabase publishable credentials.

Neon, NestJS, Cloudinary, OSRM-compatible routing hosts, Photon, public OSM tile hosts, third-party SMS/OTP gateways, and third-party push gateways are not target runtime dependencies. They must not be disabled until their replacement path passes acceptance tests and rollback is available.

"Supabase-only" does not mean Supabase provides every capability natively. Supabase does not provide a map renderer, global map tiles, road-network dataset, turn-by-turn routing engine, or a physical SMS carrier. The no-external-runtime policy therefore requires one of these explicit choices:
- maps: render from a bounded offline/local map dataset packaged with the app or stored in Supabase Storage; user pin + manual address remains available without geocoding;
- routing: use an in-database road graph only if a suitable licensed road dataset and a tested routing implementation are provisioned; otherwise show a straight-line estimate/route-unavailable state, never silently call a public OSRM server;
- phone verification: use email/password or another Supabase Auth flow that does not require an external SMS gateway, unless the owner later explicitly approves an SMS provider;
- push: use in-app notifications + Realtime first; no FCM/APNs provider is assumed in this target.

## Live audit findings

### Backend and clients still depend on the old API

- Flutter `WaselApi` defaults to `https://videos.ethiodeploy.app/api/v1` and still uses custom bearer access/refresh tokens and REST route paths.
- Root workspace still includes `backend`; backend package still depends on NestJS, `pg`, `argon2` and `jsonwebtoken`.
- React web dependencies currently include React, Leaflet and Vite, but no Supabase client dependency was present in the inspected manifest.
- Supabase Edge Functions list is currently empty. The repository has a demo seed function, not a deployed production application API.
- Therefore the current APK/web app is not yet operating directly on Supabase.

### External service inventory

| Existing dependency | Target |
|---|---|
| Neon PostgreSQL | Supabase Postgres; copy/reconcile data before cutover |
| NestJS API on EthioDeploy | Supabase Edge Functions + SQL RPC |
| Cloudinary legacy image URLs/service code | Supabase Storage only; retain legacy URLs until verified migration/rollback |
| OSRM-compatible `ROUTING_BASE_URL` | No public routing host; in-database/local road graph or explicit route-unavailable fallback |
| Photon geocoding | Remove runtime geocoder; pin-on-map + manual address |
| Public OpenStreetMap tile server | Local/offline map dataset or Supabase Storage-hosted tiles; verify data licensing and storage/egress cost |
| OTP/SMS gateway adapter | Supabase Auth email/password or email OTP; phone SMS is not provider-free |
| FCM/push adapter | Supabase Realtime + in-app notifications initially |
| Google Fonts runtime fetch via `google_fonts` | Bundle selected fonts as local app assets |
| EthioDeploy API service | Retire only after all app API calls run against Supabase and rollback gate passes |

Third-party libraries such as Flutter, Leaflet, and map rendering packages are code dependencies, not hosted runtime services. They may remain if they do not call an external service.

## Supabase target state observed during this audit

- Project status: `ACTIVE_HEALTHY`.
- Application schema contains 38 WASEL tables; all 38 have RLS enabled.
- The security advisor currently reports 11 application tables with RLS enabled but no policies. This conflicts with an earlier phase-2 note that described 39 policies; the live advisor result is authoritative until reconciled.
- Advisor also reports `public.spatial_ref_sys` with RLS disabled, PostGIS in the exposed `public` schema, and three public `st_estimatedextent` SECURITY DEFINER overloads executable by anon/authenticated. These are known PostGIS/platform-managed findings; do not apply blind changes to platform-owned objects.
- There are currently no deployed Supabase Edge Functions.
- Demo restaurants and test profiles exist in Supabase only; the current app still targets the old API and will not display them yet.
- Existing Supabase Storage buckets are private. The current media flow still passes through NestJS, so direct client integration is not complete.
- The Auth user-created trigger no longer links privileged profiles by email alone. Pre-provisioned claims require a verified email and one-time hashed invitation token. The invitation-issuing Edge Function and client claim UX are still pending.

## Required execution sequence

### Gate 0 — security and dependency inventory
- Reconcile every public table's policies against role/tenant access tests.
- Fix the privileged Auth profile-linking flow using verified identity plus a one-time invitation/claim mechanism; do not trust user-editable metadata or an unverified email.
- Inventory every NestJS controller/route, DTO, guard, background task and adapter and map it to an Edge Function or SQL RPC.
- Inventory all client calls and external URLs, including tile/geocoding/font/image/OTP/push references.
- Resolve the PostGIS advisor findings safely; platform-owned PostGIS objects must not be mutated without a supported documented path.

### Gate 1 — Supabase Auth and clients
- Add the Supabase client to Flutter and React using only the publishable key.
- Replace custom JWT login/refresh with Supabase Auth session handling.
- Implement secure account claim/onboarding for customer, driver, restaurant owner/staff and admin.
- Test verified sign-up, login, logout, refresh, recovery, role claims, tenant isolation and denied access.
- Keep service/secret keys only in Edge Function secrets.

### Gate 2 — database business operations
- Implement and test transactional SQL RPCs for order creation/idempotency, restaurant acceptance, driver assignment, state transitions, delivery completion, wallet top-ups, commission debit, restaurant receivables/settlements, reversals and audit logs.
- Preserve the fixed financial rules: prepaid driver balance; admin-recorded cash/transfer top-ups; commission is a configurable percentage of delivery fee only; debit only after completed delivery; restaurant pays the driver the full delivery fare.
- Never let a client directly write financial ledger rows or choose commission amounts.

### Gate 3 — Edge Function API parity
- Port every required NestJS endpoint to Edge Functions or direct RLS-protected PostgREST/RPC calls.
- Preserve request/response contracts while migrating clients.
- Add rate limiting, validation, structured errors, idempotency, audit context and integration tests.
- Deploy to staging first; do not deploy incomplete handlers as production API.

### Gate 4 — media, maps and notifications
- Move signed upload/read authorization from NestJS into Edge Functions or narrowly scoped SQL/storage policies.
- Test private bucket upload, object ownership, file signature, size, signed URL expiry and read access.
- Remove Cloudinary runtime code after all existing image references have a verified migration or retained compatibility strategy.
- Remove external Photon/OSRM/tile runtime calls under the no-external policy; preserve a usable map experience through a documented local/offline strategy or explicit no-route fallback.
- Use Realtime only after channel authorization and reconnect/missed-event tests.
- Keep in-app notifications as the baseline; external SMS/push is excluded unless separately approved.

### Gate 5 — data migration and cutover
- Export and reconcile Neon schema/data into Supabase with restartable checkpoints.
- Verify every row, foreign key, order snapshot, wallet balance, ledger amount and financial total exactly.
- Run end-to-end customer/restaurant/driver/admin scenarios against Supabase.
- Switch app endpoints only after all gates pass; retain Neon/NestJS read-only for a rollback window.
- Retire Neon and NestJS only after backup/restore and rollback drills pass.

## Safety rules

- Do not delete, pause or disconnect Neon/NestJS during preparation.
- Do not expose Supabase secret/service-role keys in Flutter, React, Git, APKs or logs.
- Do not create passwords or send credentials through chat.
- Do not change the agreed finance rules.
- Do not delete Cloudinary objects or old image URLs before a verified migration and rollback.
- Do not claim the app is Supabase-only until Flutter, React, Auth, media, business operations, notifications and all production API routes have passed live tests.


## Current map asset bucket and mobile build
- Migration 025 created public-read bucket wasel-map-assets (100 MiB per object, PMTiles/JSON/protobuf/octet-stream types). It currently contains zero objects because the GitHub Actions secret SUPABASE_SECRET_KEY is not configured.
- Supabase Auth currently has zero users. The seven demo records are application profiles only; no passwords or login identities exist yet.
- MapLibre Flutter 0.5.0 resolves against Flutter 3.50.4 / Dart 3.13.4. The Android minSdk is 24; formatting, analysis, tests and Android debug build passed on the current PR head.
- The two OSM lookup RPCs are SECURITY INVOKER; route RPC remains service_role-only. No map data has been imported into map_places or map_road_edges.


## Migration source reconciliation (27 Dec 2026)

- Supabase migration history versions are now mirrored under supabase/migrations using the exact recorded timestamps.
- Legacy database/migrations/001–009 are retained for NestJS and copied into timestamped Supabase migration files.
- Historical 013, 014, 016 and 017 source files were missing from the repository despite being applied in Supabase. Their current-state source has been reconstructed; the 014/017 Auth trigger source is intentionally hardened to avoid email-only profile linking.
- Migration 027 (version 20261227032508) fixes authenticated promotion visibility: customers see approved active promotions, while restaurant members/admins can read workflow records. Live smoke test returned 5 approved promotions for authenticated role.
