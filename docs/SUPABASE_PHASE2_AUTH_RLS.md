# WASEL — Phase 2: Supabase Auth and Row-Level Security

**Date:** 2026-12-27  
**Supabase project:** `tvylfueqtysgwroeoanm`  
**Working branch:** `wasel-supabase-unification`

## Implemented and applied

### Auth identity bridge
- `private.auth_identity_map` maps Supabase Auth UUIDs to WASEL application user UUIDs.
- `private.handle_auth_user_created()` is installed as an `AFTER INSERT` trigger on `auth.users`.
- On signup, the trigger links a pre-provisioned WASEL profile by verified email where one exists; otherwise it creates a new application profile and assigns only the `CUSTOMER` role.
- A public signup cannot choose `DRIVER`, `RESTAURANT_OWNER`, `ADMIN`, or `SUPER_ADMIN` through user metadata.
- Server-controlled role codes are copied into Supabase `raw_app_meta_data`; user-controlled metadata is never trusted for authorization.
- Supabase-managed credentials are separate from legacy Neon Argon2id hashes. `public.users.password_hash` is nullable on the new target.

### RLS and grants
- RLS is enabled on all 38 WASEL application tables.
- 39 policies exist: 8 anonymous catalogue policies and 31 authenticated actor/tenant policies.
- Public users can read active restaurants, categories, available products/options/images, approved current promotions, reviews, and active service zones.
- Authenticated reads are scoped to the current linked application user, assigned driver, restaurant owner/staff membership, order participants, or admin.
- Restaurant profile updates are owner/admin only. Restaurant members can manage their scoped menus.
- Orders, deliveries, order history, driver wallet balances, transactions, receivables, settlements, notifications, and top-up requests have actor-scoped read policies.
- Top-up requests can only be created by the linked driver for their own account in PENDING state.
- Customer reviews can only be inserted for that customer's own DELIVERED order and matching restaurant.
- Audit logs, financial ledger, commission configuration/history, refresh sessions, platform settings, permissions, and complaints remain unavailable to client roles until their privileged workflows are designed.
- Promotion lifecycle is enforced: restaurant users can submit DRAFT/PENDING_APPROVAL records; only APPROVED promotions are public; admin approval is privileged.
- No broad `USING (true)` authenticated policy was added.

### Demo catalogue provisioned in Supabase

The following data has been applied to the Supabase target only:

| Resource | Count |
|---|---:|
| Al-Nabk demo service zone | 1 |
| Restaurant owner application profiles | 5 |
| Restaurants | 5 |
| Menu categories | 10 |
| Products | 20 |
| Product options | 5 |
| Approved demo promotions | 5 |
| Pre-provisioned driver profile | 1 |
| Pre-provisioned customer profile | 1 |

Restaurants:
1. مطبخ الشام
2. برغر هاوس النبك
3. بيت الشاورما
4. بيتزا تايم
5. فلافل وحمص

All restaurant records are ACTIVE and marked as demo data in their descriptions/notes. All use `delivery_fee_paid_by = 'RESTAURANT'`, preserving the WASEL rule that the restaurant pays the driver the full delivery fare. No demo orders, wallet credits, cash collections, commissions, or financial ledger entries were fabricated.

Demo sign-up email identifiers (reserved `.test` domain):
- `restaurant1@wasel-demo.test` — owner of مطبخ الشام
- `restaurant2@wasel-demo.test` — owner of برغر هاوس النبك
- `restaurant3@wasel-demo.test` — owner of بيت الشاورما
- `restaurant4@wasel-demo.test` — owner of بيتزا تايم
- `restaurant5@wasel-demo.test` — owner of فلافل وحمص
- `driver@wasel-demo.test` — pre-provisioned driver
- `customer@wasel-demo.test` — pre-provisioned customer

**These are application profiles, not yet Supabase Auth identities. No passwords have been issued and no `auth.users` rows were created.** The connector exposes schema/migration/function deployment tools but not the Supabase Auth Admin `createUser` action. Direct SQL writes to `auth.users` were blocked by security controls and were not bypassed. Once the app is switched to Supabase Auth, signing up with these reserved emails will link to the pre-provisioned role/profile through the trigger; the user sets the password through the supported Auth flow.

## Verification performed

- Confirmed the five restaurants and twenty products are visible under the actual PostgreSQL `anon` role.
- Confirmed all five restaurants are ACTIVE and `delivery_fee_paid_by='RESTAURANT'`.
- Confirmed 5 restaurant-owner role assignments, plus one pre-provisioned DRIVER and one CUSTOMER application profile.
- Confirmed the signup trigger, identity-map table, and nullable password hash column exist.
- Confirmed no Auth users have been created yet; therefore end-to-end signup/login and role-claim behavior remain untested.
- Confirmed no production data was copied from Neon and no Neon schema/data was modified.

## Outstanding security issue requiring explicit decision

Supabase's current security issue report still identifies `public.spatial_ref_sys` as a **critical RLS-disabled public table**. The platform-managed PostGIS table could not safely be changed through the prior migration. The advisor-proposed statement is:

```sql
ALTER TABLE "public"."spatial_ref_sys" ENABLE ROW LEVEL SECURITY;
```

This statement has **not** been run. It must be reviewed and explicitly approved before applying; enabling RLS without a deliberate read policy will block access to the table. The report also still flags three `st_estimatedextent` SECURITY DEFINER overloads as executable by anon/authenticated, and PostGIS installed in `public`. These require a separate PostGIS security decision. See the advisor links in the project dashboard.

## Not yet complete / not yet safe for app testing

- The Flutter client still calls the existing NestJS API at `https://videos.ethiodeploy.app/api/v1` and stores the legacy custom JWT session. It has not been switched to Supabase Auth.
- NestJS still authenticates against Neon using its own Argon2id/JWT implementation. It has not yet been changed to validate Supabase Auth JWTs.
- The five owner profiles and the driver/customer profiles cannot log in until the supported Supabase Auth signup/admin flow is connected to the client.
- The app's current backend path remains Neon/NestJS; the Supabase demo catalogue is not yet what the installed APK displays.
- Auth signup, cross-tenant RLS adversarial tests, storage signed upload/read tests, order RPCs, financial RPCs, Realtime authorization, and data migration are still pending.

## Migrations applied in Phase 2

- `wasel_phase2_auth_rbac_rls` (012)
- `wasel_restrict_restaurant_profile_owner` (013)
- `wasel_link_preprovisioned_auth_profiles` (014)
- `wasel_promotion_approval_rls` (016)
- `wasel_auth_app_metadata_roles` (017)

Demo SQL is stored under `supabase/seed/` and was executed against the Supabase target.
