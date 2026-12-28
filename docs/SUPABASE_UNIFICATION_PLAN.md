# WASEL — Supabase Unification Plan

Status: controlled migration plan; **no production cutover has been performed**.

Target repository: `wahhidict/videos`  
Source branch: `wasel-delivery`  
Working branch: `wasel-supabase-unification`

## 1. Target architecture

Supabase is the intended consolidated platform:

- **Supabase Postgres** — system of record for users, roles, restaurants, menus, orders, deliveries, wallets, ledger, settings, audit logs, zones and location history.
- **Supabase Auth** — identity/session provider, subject to a verified account migration strategy.
- **Supabase Storage** — private media buckets; existing signed-upload flow must remain functional during transition.
- **Supabase Edge Functions** — authenticated application API and orchestration.
- **Postgres RPC functions / transactions** — critical atomic operations (order transitions, assignment, delivery completion, wallet debit, ledger posting, idempotency).
- **Supabase Realtime** — order and driver-location updates after authorization and load tests.
- **Flutter customer/driver apps and React admin** — clients only; never hold service-role/secret credentials.

Neon and NestJS remain operational until the final acceptance gate. They are not to be deleted, paused, or disconnected as part of preparatory work.

## 2. Verified starting state

### Supabase project

- Project: `wasel-storage` (`tvylfueqtysgwroeoanm`)
- Region: `eu-central-1`
- Project status observed: `ACTIVE_HEALTHY`
- Existing private buckets:
  - `wasel-menu-images` — private, JPEG/PNG/WebP, 8 MiB
  - `wasel-restaurant-assets` — private, JPEG/PNG/WebP, 8 MiB
  - `wasel-user-attachments` — private, JPEG/PNG/WebP/PDF, 10 MiB
- The `public` schema currently has no application tables. Storage buckets exist, but this is not yet a migrated application database.
- Security advisor had no findings at the time of the initial check; re-run after schema, grants and RLS are added.

### Current Neon source

- Project: `orange-shadow-62654585`
- Production branch: `br-patient-sun-bj99hxq4`
- PostgreSQL 18; PostGIS is installed.
- Application tables observed include: `users`, `user_roles`, `roles`, `permissions`, `addresses`, `customer_profiles`, `driver_profiles`, `driver_wallets`, `driver_receivables`, `restaurants`, `restaurant_staff`, `categories`, `products`, `product_options`, `product_images`, `orders`, `order_items`, `order_status_history`, `deliveries`, `driver_locations`, `service_zones`, `commission_settings`, `commission_history`, `financial_ledger`, `wallet_transactions`, `restaurant_settlements`, `topup_requests`, `topup_proofs`, `notifications`, `favorites`, `reviews`, `promotions`, `complaints`, `audit_logs`, `platform_settings`, and `refresh_sessions`.
- Existing data was previously observed (8 users, 2 restaurants, 2 orders). Recount all tables at migration time; never use these old counts as a migration manifest.
- Migration history needs reconciliation: migration 007 is present in source but its `order_idempotency_keys` table was previously absent in Neon; migration 009 (driver location index) is source-only and not confirmed applied. Do not blindly replay migrations.

## 3. Non-negotiable business invariants

These rules must be encoded and tested in database transactions, not trusted to client-side calculations:

1. Driver wallet is prepaid/top-up based.
2. Admin records cash/transfer top-ups with actor and audit trail.
3. Platform commission is a configurable percentage of the delivery fee only (D), never the food amount (F).
4. Commission is debited only after successful delivery completion.
5. Restaurant pays the driver the full delivery fare when the delivery fee payer is the restaurant.
6. Delivery completion and commission debit are idempotent; retries must never double-charge.
7. Financial records are append-only/auditable; corrections use compensating entries, not destructive edits.
8. Preserve all existing balances, transaction history, order snapshots and commission-rate snapshots exactly.

## 4. Migration sequence and gates

### Phase A — schema parity (no customer traffic)

- Export/inspect the complete source DDL, indexes, constraints, triggers, views, enums, extensions, functions and grants.
- Reconcile actual production schema against every migration file and the migration ledger.
- Produce a reviewed source-to-target mapping for every application table and column.
- Enable required extensions (including PostGIS) in the target project after compatibility checks.
- Build target schema in versioned migrations; do not create a simplified or newly invented schema.
- Add explicit constraints, indexes, foreign keys, numeric precision, timestamp semantics and delete/update behavior.
- Keep secrets out of SQL migrations and repository files.

**Gate A:** schema diff reviewed; every source object is mapped, intentionally excluded with rationale, or flagged as unresolved.

### Phase B — identity and authorization

- Inspect current password hash algorithm, token/session model, role mapping and refresh-session behavior.
- Decide whether Supabase Auth can safely import existing identities/password hashes. Do not assume bcrypt hashes can be imported as-is.
- If safe password migration is not supported, plan a secure password-reset / re-verification flow before cutover.
- Map existing users to stable Auth UUIDs without losing references; preserve role/profile relationships.
- Implement RLS for customer, driver, restaurant staff/owner and admin access.
- Keep service-role/secret key exclusively in Edge Function secrets; never expose it to Flutter, React, logs or Git.

**Gate B:** authorization matrix tests prove both permitted and denied access for every role and tenant boundary.

### Phase C — data copy and reconciliation

- Take a verified, restorable Neon backup before any copy.
- Copy in dependency order while preserving primary keys and foreign keys.
- Use deterministic, restartable batches and a migration ledger/checkpoint; never truncate target data to retry.
- Preserve exact decimal/numeric values; do not convert financial values through floating-point.
- Compare per-table row counts, primary-key coverage, null counts, FK orphans, unique constraints, financial totals, wallet balances, ledger debits/credits, order statuses and timestamps.
- Reconcile PostGIS geometry/SRID and spatial indexes.
- Run a second delta sync while source remains authoritative.

**Gate C:** zero unexplained differences; financial reconciliation must be exact to the smallest currency unit.

### Phase D — backend replacement

- Inventory every NestJS route, DTO, guard, interceptor, scheduled task and external adapter.
- Implement equivalent Edge Functions and SQL RPCs with contract-compatible request/response behavior.
- Put all multi-row financial/order state changes in serializable/appropriately locked database transactions.
- Add idempotency keys and unique constraints for order creation, assignment and financial posting.
- Enforce role checks server-side; RLS is defense-in-depth, not a substitute for validating business transitions.
- Reimplement health/readiness, structured logs, rate limits, validation and error mapping.
- Avoid long-running work inside Edge Functions; use durable database jobs/queues where required.

**Gate D:** API contract tests and domain tests pass against Supabase; no client points to the new API before this gate.

### Phase E — media, maps and realtime

- Preserve private buckets and signed upload/read flow.
- Test authorization, MIME magic bytes, object ownership, maximum size, signed URL expiry and rollback.
- Keep GPS updates restricted to an assigned active delivery; enforce freshness and rate limits.
- Do not use public demo routing infrastructure as a production routing dependency.
- Enable Realtime only for the minimum required tables/columns and only after RLS authorization tests and load tests.
- Keep polling fallback until Realtime reconnect, ordering and missed-event recovery are verified.

**Gate E:** upload/read, GPS, route fallback and realtime tests pass on real Android devices and staging data.

### Phase F — shadow, cutover and rollback

- Run source Neon/NestJS as authoritative while target receives a controlled shadow copy; do not dual-write money transactions without a designed consistency protocol.
- Compare read results and business decisions in shadow mode.
- Freeze writes briefly for final delta sync, verify checksums and balances, then switch API configuration.
- Keep Neon and NestJS intact and read-only during the rollback window.
- Define rollback triggers, owner, steps and maximum acceptable data-loss window before cutover.
- Retire Neon/NestJS only after an agreed stable observation period and verified backup/restore drill.

**Gate F:** signed operational acceptance; rollback drill completed; no unresolved critical/high security or financial defects.

## 5. Required automated test suites

- Schema parity and migration repeatability.
- RLS positive/negative matrix for every role and ownership boundary.
- Auth signup/login/refresh/revoke/password reset and account recovery.
- Create order, duplicate retry, concurrent order state transitions and cancellation.
- Driver assignment race, expired offer, rejection and reassignment.
- Delivery completion under concurrent retries; assert exactly one commission debit.
- Commission on D only; F excluded; restaurant-paid delivery fare remains fully payable to driver.
- Top-up authorization, ledger balance invariants and audit actor.
- Storage upload/sign/read/expiry/ownership and invalid file payloads.
- GPS accuracy, active-order requirement, stale location and rate limit.
- Realtime disconnect/reconnect and missed update recovery.
- Backup restore and disaster recovery.

## 6. Explicitly out of scope until proven safe

- No production schema migration or data copy has been executed by this plan.
- No Neon table, branch, project, secret or data is to be deleted.
- No NestJS service or deployment is to be stopped.
- No Cloudinary media or legacy URLs are to be deleted or bulk-migrated.
- No change to financial formulas, commission policy, order lifecycle or app UX.
- No production cutover based solely on a successful build.

## 7. Immediate next engineering deliverables

1. A machine-readable source schema inventory and source-to-target mapping.
2. Reconciled migration ledger, especially migration 007 and 009.
3. Target schema migrations reviewed against actual Neon DDL.
4. Auth migration decision record.
5. RLS policy matrix and executable tests.
6. Data migration tooling with checkpointing and reconciliation report.
7. Edge Function/RPC contract inventory mapped route-by-route to NestJS.
8. CI workflow that validates migrations and tests against an isolated Supabase branch/project before any production application.

This document is a migration control plan, not a claim that the migration or production cutover is complete.


---

## 8. Execution ledger — verified 2026-12-28

The sections above preserve the original migration-control plan and its initial observations. The following is the current execution record and supersedes any earlier statement that the target still has no application schema or that no data copy has occurred.

### Completed in Supabase

- Target project is ACTIVE_HEALTHY in `eu-central-1`.
- Core application schema, RLS policies and application RPCs have been established in Supabase.
- Legacy Neon data copy was executed transactionally and is restart-safe:
  - 8 legacy user profiles and 8 role assignments copied with original app UUIDs.
  - 2 service zones, 2 restaurant records, 2 customer profiles, 1 category, 1 product and 6 audit events copied.
  - 2 legacy READY orders, their line items and 8 status events stored in the private archive table `private.neon_legacy_order_archive`; they were not inserted into live dispatch.
  - Reconciliation showed 15 users, 15 role assignments, 7 restaurants, 3 service zones, 11 categories and 21 products, with zero checked orphan references. There were no legacy wallet or ledger rows to migrate.
- Legacy password hashes were not imported into Supabase Auth. Users must establish new credentials and claim their existing app profiles through a verified-email invitation.
- Map data, the PMTiles basemap, directed road graph, and the authenticated order-route Edge Function have been provisioned and smoke-tested. Routing still has known detour-quality and turn-restriction gaps; do not treat it as production navigation yet.
- `wasel-order-route`, `wasel-bootstrap-admin` and `wasel-issue-profile-invite` are deployed and ACTIVE with JWT verification enabled.

### Identity and invitation flow

- `private.auth_claim_invites` stores only SHA-256 token hashes, expiry and claim state; raw invitation tokens are generated once by the Edge Function and returned only to an authenticated administrator.
- `public.wasel_issue_profile_claim_invite` is executable only by `service_role`; its Edge Function validates the administrator JWT and calls it with the secret key server-side.
- `public.claim_preprovisioned_wasel_profile` is executable by authenticated users only. It requires a verified email, a matching unexpired single-use invitation, the same email as the pre-provisioned profile, and an unclaimed identity/profile mapping. It updates server-controlled `app_metadata` with the app profile ID and roles.
- Mobile Supabase service already exposes the profile-claim RPC. The React Supabase client now also exposes `claimPreprovisionedProfile()`, validates the token shape, performs the claim, refreshes the Auth session so updated server-controlled roles are loaded, and verifies the returned app profile ID.
- Current live state at the last verification: 0 Supabase Auth users, 0 identity links and 0 active claim invitations. Therefore no real-user invitation or end-to-end claim test has yet been possible.
- Current ACL check: anon cannot execute the claim or invitation-issuer RPCs; authenticated can execute the claim RPC only; authenticated cannot execute the invitation-issuer RPC; service_role can execute the issuer RPC.

### Current operational boundary

- Neon project `orange-shadow-62654585` and NestJS remain the production runtime. Flutter's `WaselApi` still uses the deployed NestJS API. The mobile Supabase service is intentionally a separate boundary until all workflows are migrated.
- The web Supabase adapter is feature-flagged and partial. It is not safe to enable globally yet.
- The last confirmed CI runs before the newest web profile-claim helper passed the quality gate, Flutter Android build, and map import workflow on commit `9e381c243eacdecc9d6d2f4d0a8b473574ea1cfe`. The later helper commit `9a6de1b3f04e09e0557752e0b08b5c0d9bef116d` still requires a fresh CI run; do not represent that latest commit as tested.
- PR #3 remains Draft, base `wasel-delivery`, head `wasel-supabase-unification`; it has not been merged.

### Security advisor snapshot

- Private RLS-enabled tables without client policies are intentionally default-deny (including identity maps, invitation records and the legacy order archive); review their server-side grants separately rather than adding broad policies just to silence the advisor.
- `public.spatial_ref_sys` still triggers the public-schema RLS finding; PostGIS remains installed in `public`. Do not enable RLS or relocate/drop PostGIS without validating extension behavior and ownership first.
- Three extension-owned `st_estimatedextent` overloads remain executable by anon/authenticated and are an unresolved warning; the current SQL role cannot change their owner-managed ACLs.
- The advisor also flags application SECURITY DEFINER RPCs for authenticated execution. A catalog review confirmed the current application RPCs deny anon execution and include an `auth.uid()` check, but each function still needs role/ownership predicate review and positive/negative actor tests. The advisor warning is not itself proof of a vulnerability, nor proof that every RPC is safe.

### Remaining cutover blockers — do not delete Neon

1. Complete and test all customer, driver, restaurant and admin API contracts against Supabase, including the full mobile app path.
2. Finish Auth onboarding, password recovery, account claim UI and real-user identity linking; test each role and cross-tenant denial.
3. Review every SECURITY DEFINER function's actor/role/ownership predicates; resolve extension-owned advisor findings with a supported owner-level plan.
4. Validate service coverage polygons, route quality and turn restrictions; test map/GPS/realtime on physical Android devices.
5. Reconcile all source/target tables and finance invariants; run end-to-end order, delivery, top-up, settlement and commission concurrency tests.
6. Move every deployed service and client off Neon/NestJS, run shadow validation, freeze writes for final delta sync, verify rollback and observe stable production behavior.
7. Only then delete the Neon project and retire NestJS. Until those gates pass, Neon must remain available.


## 9. Supabase-backed Android test build — execution update

The Android test build is now configured with the Supabase project URL and the client-safe publishable key. No secret/service-role key is compiled into Flutter.

The Flutter `WaselApi` has a compile-time Supabase mode (`WASEL_USE_SUPABASE=true`) and, in that mode, routes the following operations to Supabase Auth, RLS-protected queries, or transactional RPCs rather than falling back to NestJS:
- customer sign-in and customer-only public registration;
- active restaurant and service-zone discovery;
- restaurant menu/category/product/option/image reads and restaurant menu management;
- restaurant application submission and temporary availability;
- idempotent customer order creation;
- participant-scoped order lists and status transitions;
- driver availability, location updates, offer decline, delivery completion, wallet/receivable/top-up reads and requests;
- admin driver/restaurant lists, restaurant review and driver assignment;
- authenticated order-tracking snapshot including driver/destination coordinates and a real road route when available.

Any API operation that has not been explicitly routed to Supabase fails with a clear migration error instead of silently calling the legacy NestJS/Neon API. This is deliberate to prevent a mixed-backend test from being mistaken for a Supabase cutover.

### Demo data readiness

- Five active demo restaurants are available in the Damascus test zone; each has seeded menu items.
- The demo zone previously had no delivery polygon, which caused the transactional order RPC to reject every address. A guarded migration copied the existing Damascus polygon only after verifying all five demo restaurant locations are inside it. This is test-only coverage, not an approved production service boundary.
- The Al-Nabk zone has a polygon but currently has no active restaurant available for a customer order; the legacy Al-Nabk restaurant remains suspended/soft-deleted and was not reactivated.
- A customer must choose an address inside the Damascus demo zone to submit a test order. A France GPS position or an address outside that polygon will correctly be rejected.

### Important test limitations

- New public sign-ups are CUSTOMER-only and may require email confirmation depending on Auth settings.
- Existing pre-provisioned restaurant/driver profiles still require a verified-email claim invitation before they can sign in. The five demo restaurants are not five independently usable owner logins yet.
- End-to-end actor tests with real Supabase Auth identities, restaurant accept/prepare, driver accept/complete and finance posting remain release gates. Do not call the whole app production-ready solely because the APK builds.
- The latest Android build and quality gate must pass on the same final commit before distributing its APK. The APK produced by this workflow is debug-signed; stable release signing requires a persistent keystore supplied through secure repository secrets.
