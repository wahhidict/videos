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
