# WASEL — Supabase first-admin bootstrap and profile invitations

Date: 2026-12-28
Supabase project: `tvylfueqtysgwroeoanm`
Working branch: `wasel-supabase-unification`

## First SUPER_ADMIN

A one-time, 256-bit bootstrap token is held outside Git and outside the database in plaintext. Supabase stores only its SHA-256 hash in `private.wasel_first_admin_bootstrap`. The token expires 30 days after the migration was applied and is consumed atomically.

The owner must:
1. Create a new WASEL account using Supabase Auth email/password signup.
2. Complete email verification. The current Auth trigger creates a customer-only WASEL profile and links only this new Auth identity; it never claims an existing profile merely by email.
3. Sign in, then call `POST /functions/v1/wasel-bootstrap-admin` with the Supabase access token, publishable API key, and JSON body `{"bootstrapToken":"<one-time token>" }`.
4. The database function checks the verified email, the self-created profile identity mapping, CUSTOMER-only role, absence of any existing admin, token hash/expiry and one-time consumption. It then grants SUPER_ADMIN and writes server-controlled roles to `auth.users.raw_app_meta_data`.

The Edge Function requires a valid JWT and verifies the user through Supabase Auth. It uses no service key. The database function is callable only by `authenticated` and uses a pinned search path.

The raw token is not committed to this repository, does not appear in logs, and must not be shared publicly. The initial owner should rotate credentials and enable MFA after claiming the account.

## Invitations for pre-provisioned profiles

Existing WASEL profiles (restaurant owners, drivers and customers) are not linked automatically. After the first SUPER_ADMIN exists:
1. The admin calls `POST /functions/v1/wasel-issue-profile-invite` with a target `appUserId`.
2. The function verifies the admin's Supabase Auth bearer token, creates a random 256-bit token in memory, computes its SHA-256 hash and calls the service-only database RPC.
3. The RPC independently checks the actor's identity map and ADMIN/SUPER_ADMIN role, target is active and eligible, target is not already linked, and invite expiry is no more than 24 hours.
4. The raw invitation token is returned once to the authenticated admin; only its hash is stored. The target must sign up / verify the exact profile email and call `public.claim_preprovisioned_wasel_profile(text)` (or its future client wrapper).

The current function returns the invite token to the admin but does not send email or SMS. No SMTP, SMS gateway, or push provider has been assumed or enabled.

## Security / limits

- No secret key is included in Flutter, React, Git, or this document.
- Bootstrap token is one-use and hash-only in the database.
- Bootstrap cannot promote a pre-provisioned restaurant, driver or other user's profile.
- Invitations cannot grant ADMIN or SUPER_ADMIN; the first-admin bootstrap is separate.
- Invitation expiry is capped at 24 hours.
- `private.auth_identity_map` now has RLS enabled and remains inaccessible to anon/authenticated table grants.
- Neither function performs a production data migration or backend cutover.

## Remaining release blockers

Auth signup email delivery and verification must be tested in the Supabase project. Then the first owner must claim SUPER_ADMIN and issue profile invitations. Orders, menus, wallet/commission RPCs, media flows, RLS policy tests, Realtime authorization, Neon data reconciliation, service-zone polygon, routing-quality tests, and client migration remain separate gates. NestJS/Neon must stay online until all gates pass.
