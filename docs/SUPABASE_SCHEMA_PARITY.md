# WASEL — Supabase schema parity and migration inventory

**Status date:** 2026-12-27  
**Target Supabase project:** `tvylfueqtysgwroeoanm` (`eu-central-1`)  
**Source database:** Neon project `orange-shadow-62654585`, production branch `br-patient-sun-bj99hxq4`, database `neondb`  
**Source code baseline:** `wasel-delivery`  
**Working branch:** `wasel-supabase-unification`

## Executive status

- Applied the repository's PostgreSQL schema migrations 001–009 to the Supabase project, in order, through the Supabase migration API.
- Applied migration 010 to enable Row Level Security (RLS) on every WASEL application table. All these tables currently have **zero policies**, intentionally producing a default-deny posture for `anon` and `authenticated`.
- Verified that the two immutable-history triggers exist on `audit_logs` and `financial_ledger`.
- Supabase has the application schema and seed role/config rows, but **no production application data has been copied**.
- Neon remains authoritative and unchanged. Do not cut over clients or stop NestJS/Neon.

## Source migration manifest

The following source files were fetched from `wasel-delivery` and applied in sequence:

| Order | Source file | Purpose |
|---|---|---|
| 001 | `database/migrations/001_initial_wasel_schema.sql` | Core schema, PostGIS, RBAC, orders, financial tables, immutable audit/ledger triggers, base seeds |
| 002 | `database/migrations/002_driver_offer_acceptance.sql` | Driver offer acceptance lifecycle and active-order index |
| 003 | `database/migrations/003_system_order_history_actor.sql` | Allows system-generated order history events |
| 004 | `database/migrations/004_optional_low_balance_threshold.sql` | Removes unapproved currency-dependent default |
| 005 | `database/migrations/005_restaurant_soft_delete.sql` | Soft-delete metadata and partial index |
| 006 | `database/migrations/006_financial_ledger_reversal_guard.sql` | Prevents duplicate/invalid ledger reversals |
| 007 | `database/migrations/007_order_idempotency.sql` | Idempotent order-creation key table |
| 008 | `database/migrations/008_product_image_indexes.sql` | Product image lookup index |
| 009 | `database/migrations/009_driver_location_tracking_index.sql` | Latest driver GPS lookup index |
| 010 | `supabase/migrations/202612270010_enable_default_deny_rls.sql` | Enables RLS on WASEL application tables; no policies yet |
| 011 | `supabase/migrations/202612270011_pin_prevent_mutation_search_path.sql` | Pins `prevent_mutation()` search path; platform-owned PostGIS objects were deliberately left unchanged |

The existing private Storage bucket migration was already recorded in Supabase before this schema work.

## Verified database comparison

### Neon source

Exact `count(*)` queries were run for the 37 existing application tables. No row contents, credentials, password hashes, phone numbers, addresses, or location coordinates were exported.

Non-zero exact counts:

| Table | Rows |
|---|---:|
| users | 8 |
| restaurants | 2 |
| orders | 2 |
| order_items | 2 |
| order_status_history | 8 |
| customer_profiles | 2 |
| categories | 1 |
| commission_settings | 1 |
| platform_settings | 1 |
| roles | 6 |
| user_roles | 8 |
| service_zones | 2 |
| audit_logs | 6 |
| refresh_sessions | 39 |
| products | 1 |

All other queried existing application tables returned zero rows.

**Important source drift:** Neon production does not contain `order_idempotency_keys`, although migration 007 exists in Git. Supabase now has this table because migration 007 was applied there. This is a real schema mismatch that must be resolved deliberately; do not blindly apply migration 007 to Neon without checking current application behavior and deployment history.

### Supabase target

- 38 WASEL application tables created from migration 001 plus 002–009 (the 37 source tables plus `order_idempotency_keys`).
- `order_idempotency_keys` exists.
- Seeded static roles/configuration rows exist (six roles; singleton settings rows).
- WASEL business tables otherwise have zero application rows; no Neon records were copied.
- PostGIS system relation `spatial_ref_sys` is excluded from the WASEL application-table inventory.
- Supabase extension versions observed: PostGIS 3.3.7 and pgcrypto 1.3. Neon source observed PostGIS 3.6.4 and pgcrypto 1.4. Validate geography operations and query plans before cutover.

### Security verification

- RLS is enabled on all WASEL application tables in Supabase.
- Policy count is currently zero for each such table. This is intentional default-deny protection, **not a completed authorization model**.
- `spatial_ref_sys` remains a PostGIS system table and was excluded from the RLS loop.
- The immutable triggers for `audit_logs` and `financial_ledger` are present.
- Latest security advisor findings: 38 INFO findings for the intentional RLS-enabled/no-policy default-deny state; one ERROR for PostGIS system table `spatial_ref_sys` (platform-managed ownership prevented enabling RLS); WARN for PostGIS installed in `public` and three exposed `st_estimatedextent` SECURITY DEFINER overloads. The app-owned `prevent_mutation()` trigger function search path has been pinned. These remaining PostGIS findings are open and must be addressed or explicitly accepted before public launch.
- Performance advisor reports missing indexes on several foreign-key columns and unused indexes on an empty/new target. Do not remove indexes solely because they are currently unused; add/adjust FK indexes after workload review.

## Current migration state in Supabase

Recorded migrations:
- `create_private_wasel_storage_buckets` (pre-existing)
- `wasel_core_schema_001`
- `wasel_002_driver_offer_acceptance`
- `wasel_003_system_order_history_actor`
- `wasel_004_optional_low_balance_threshold`
- `wasel_005_restaurant_soft_delete`
- `wasel_006_financial_ledger_reversal_guard`
- `wasel_007_order_idempotency`
- `wasel_008_product_image_indexes`
- `wasel_009_driver_location_tracking_index`
- `wasel_enable_default_deny_rls`
- `wasel_pin_prevent_mutation_search_path`

## Backend capability map (NestJS baseline)

This is the migration map for the existing REST API. It is an inventory, not a claim that replacement Edge Functions have been implemented.

| Existing API area | Current controller/service | Supabase replacement target |
|---|---|---|
| Authentication | `auth.controller.ts`, `auth.service.ts` | Supabase Auth + narrowly scoped Edge Functions for phone verification, bootstrap/admin controls, password reset and migration compatibility |
| Orders/lifecycle | `orders.controller.ts`, `orders.service.ts` | Transactional SQL RPC for create/transition/assign/decline/complete; Edge Functions for orchestration and notifications |
| Driver | `driver.controller.ts` | RLS-protected profile reads plus Edge Functions/RPC for online state, GPS acceptance and top-up requests |
| Finance/admin | `admin.controller.ts`, `financial-engine.service.ts` | Server-only transactional RPCs; append-only ledger and reversal guard retained |
| Restaurants/menu | `restaurants.controller.ts` | RLS-protected tenant access and Edge Functions for privileged writes |
| Media | `media.controller.ts`, `supabase-media.service.ts` | Keep current signed-upload authorization flow until an equivalent tested Edge Function is ready |
| Maps | `maps.controller.ts`, `adapters.ts` | Keep routing adapter external; Supabase is not a map/route provider |
| Health | `health.controller.ts` | Platform health/monitoring; not a business data API |

## Hard blockers before cutover

1. **RLS policies:** design and test policies per actor and ownership for customer, driver, restaurant owner/staff, admin and service-role workflows. Do not create broad `USING (true)` policies.
2. **Auth migration:** current NestJS uses Argon2id password hashes, custom JWT access/refresh tokens, SHA-256 hashed refresh-session records, and encrypted 2FA material. Supabase Auth migration needs a verified Argon2id compatibility/import strategy (or forced reset flow), user-ID preservation, recovery/OTP design, session invalidation/rotation policy, and a tested rollback. Never expose these fields through client APIs.
3. **Data transfer:** prepare a consistent snapshot/export/import and reconciliation plan for all source rows, PostGIS geography, sequences, foreign keys, financial ledger totals, order state history and audit logs. Preserve IDs and financial precision.
4. **Schema drift:** investigate missing Neon `order_idempotency_keys` and migration history. Also compare all deployed columns, constraints, indexes, functions and grants against source migrations.
5. **Application replacement:** Flutter and React currently rely on the NestJS REST contract. Implement and contract-test the replacement API before changing clients.
6. **Realtime:** define private channel authorization and test cross-customer/restaurant/driver isolation before enabling it.
7. **Storage:** buckets remain private. Live signed upload/read tests, object ownership checks, file-size behavior and rollback remain required.
8. **Operational acceptance:** backups/PITR, monitoring, rate limits, secrets, Edge Function deployment, load tests, recovery drills and staged cutover are required.

## Financial invariants — do not change

- Driver prepaid wallet is funded by admin-recorded cash/transfer top-ups.
- Platform commission is calculated from delivery fee only, never food amount.
- Commission is deducted only after completed delivery.
- Restaurant pays the driver the full delivery fare.
- Commission percentage remains admin-configurable.
- Financial ledger is append-only; corrections use reversal entries, never UPDATE/DELETE.

## Safety and rollback

- No production data was copied.
- No Neon production schema or data was changed.
- No Neon migration was applied.
- No client API base URL, deployment, DNS, or service was switched.
- Keep Neon and NestJS live as the source of truth until all acceptance gates pass.
- A rollback at this stage is simply to continue using the existing Neon/NestJS path; Supabase currently contains only the new schema, security baseline and its existing Storage buckets.

## Next implementation sequence

1. Finish schema parity by inspecting all Neon constraints, grants, RLS, functions, sequences, views and migration records; resolve migration 007 drift.
2. Design a complete RLS policy matrix and test it using real JWT roles and adversarial cross-tenant cases.
3. Design Supabase Auth migration and account recovery.
4. Implement transactional RPCs for order creation, lifecycle transitions, completion/commission, top-ups, settlement and ledger reversal.
5. Implement Edge Functions for privileged workflows and contract-compatible API responses.
6. Add isolated test data, run end-to-end contract tests, then execute a rehearsed data migration and reconciliation.
7. Only then request an explicit production cutover decision.


## Phase 2 update (2026-12-27)

Phase 2 Auth/RLS implementation and demo data are documented in [SUPABASE_PHASE2_AUTH_RLS.md](./SUPABASE_PHASE2_AUTH_RLS.md).

- Auth identity bridge and signup trigger installed; new signups default to CUSTOMER unless a pre-provisioned app profile is linked by email.
- RLS is enabled on all 38 WASEL application tables with 39 actor/tenant policies.
- Five demo restaurants, ten categories, twenty products, five menu options, five approved demo promotions, one demo driver profile, one demo customer profile, and one Al-Nabk service zone are provisioned in Supabase.
- The five restaurant-owner profiles plus the driver/customer profiles are **not yet Supabase Auth users**. No passwords were created. The Auth Admin create-user operation is not exposed by the current connector, and direct writes to the managed auth schema were blocked; no bypass was attempted.
- Flutter still uses the existing NestJS/Neon auth and API path. The Supabase demo catalogue is not yet visible in the installed app until the client/API cutover is implemented.
- Current Supabase security advisor still reports critical RLS-disabled PostGIS table `public.spatial_ref_sys`, plus PostGIS SECURITY DEFINER and extension-in-public warnings. These remain open and are not represented as resolved.
