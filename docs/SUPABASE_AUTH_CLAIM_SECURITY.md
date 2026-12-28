# WASEL — Secure Auth claim hardening

Date: 2026-12-27
Branch: `wasel-supabase-unification`
Migration source: `supabase/migrations/202612270018_secure_preprovisioned_auth_claim.sql`
Supabase project: `tvylfueqtysgwroeoanm`

## Why this change was required

The previous `private.handle_auth_user_created()` trigger linked a newly created Supabase Auth user to an existing application profile by matching the email address alone. That could allow a pre-provisioned restaurant owner, driver or admin profile to be claimed before the identity was verified.

## Implemented

- Changed the Auth user-created trigger so it does not link an existing application profile by email.
- New sign-ups with no matching pre-provisioned profile still receive a new customer-only application profile.
- Added private table `private.auth_claim_invites` for one-time, expiring, hashed claim tokens.
- Added `public.claim_preprovisioned_wasel_profile(text)`:
  - requires an authenticated Supabase Auth user;
  - requires a verified email;
  - validates a one-time token by SHA-256 hash;
  - requires exact email/profile match and an active pre-provisioned profile;
  - prevents a second Auth identity from claiming an already linked application profile;
  - writes server-controlled roles to `auth.users.raw_app_meta_data`;
  - marks the invitation as claimed in the same transaction.
- Enabled RLS on the invite table and revoked table access from anon/authenticated. Only service_role can create/manage invite rows; the client cannot read invitation tokens or hashes.

## Live verification

The migration was applied successfully to the Supabase project.

A follow-up SQL check confirmed:
- `private.auth_claim_invites` exists and has RLS enabled;
- anon cannot SELECT the invite table;
- authenticated cannot SELECT the invite table;
- service_role has INSERT permission;
- the claim function checks for a verified email;
- the signup trigger refuses email-only linking.

## Remaining work

- Add a narrowly scoped Edge Function to issue invitations from a trusted admin workflow. Generate a high-entropy random token server-side, store only its SHA-256 hash, and deliver the token through a controlled invitation channel. Never store or log the raw token.
- Add an authenticated Flutter/React claim flow that calls the RPC only after Supabase Auth email verification.
- Test claim success, wrong email, unverified email, expired token, replay, already-claimed profile, and role preservation.
- Existing demo `.test` accounts are not automatically login-ready; no Auth identities or passwords were created by this migration.

This migration does not switch the app away from NestJS/Neon and does not change any financial or order behavior.
