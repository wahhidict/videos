# Supabase migration source of truth

This directory mirrors the migration versions recorded in the live WASEL Supabase project. Filename prefixes are the exact migration-history versions, not the shorter legacy labels used by the NestJS migration folder.

- The original NestJS migrations remain in `database/migrations/001–009`; timestamped copies here are the Supabase deployment source.
- Historical migrations 013, 014, 016 and 017 had been applied directly before their source files were committed. Their source is reconstructed here from the live schema/policies. The 014/017 Auth trigger source is deliberately hardened: it never auto-links an existing profile by matching email; pre-provisioned profiles must be claimed with the verified-email one-time invitation flow from migration 018.
- There is no migration 015 in the live migration history.
- Migration 027 adds an authenticated read policy for approved public promotions and owner/admin workflow visibility. This fixes a gap where authenticated customers could not read the approved promotions visible to anon users.
- Do not renumber or rename these files without reconciling the Supabase migration history.
