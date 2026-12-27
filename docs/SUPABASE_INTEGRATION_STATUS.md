# WASEL — Supabase integration status

Updated: 2026-12-27
Repository: `wahhidict/videos`
Branch: `wasel-delivery`
Supabase project: `wasel-storage` (`tvylfueqtysgwroeoanm`)
Region: `eu-central-1`
Project status at verification: `ACTIVE_HEALTHY`

## Confirmed completed

- Created the Supabase project.
- Verified its API URL and an enabled publishable key are available. The publishable key is not a server secret.
- Verified the Supabase `public` schema initially had no application tables.
- Created and queried these three private Storage buckets:
  - `wasel-menu-images`: JPEG, PNG, WebP; max 8 MiB.
  - `wasel-restaurant-assets`: JPEG, PNG, WebP; max 8 MiB.
  - `wasel-user-attachments`: JPEG, PNG, WebP, PDF; max 10 MiB.
- Verified all three buckets have `public = false`.
- Kept Neon as the sole source of truth for WASEL users, restaurants, drivers, orders, addresses, financial records and audit history.
- Kept Cloudinary integration intact as the current image provider; no existing images or URLs were migrated or deleted.

## Not yet connected to application

The current NestJS backend uses its own JWT/RBAC authentication and PostgreSQL database. It does not yet use Supabase Auth. Therefore:

1. Storage access must be mediated by NestJS using a server-only Supabase secret/service credential. Do not put that credential in Flutter, React, or Git.
2. Do not create permissive Storage policies for `anon` or `authenticated` until the ownership model is implemented and tested. Buckets remain private.
3. Supabase Realtime private channels need a secure authorization bridge. Do not publish driver coordinates on public channels and do not assume WASEL's existing JWT is accepted by Supabase Realtime.
4. The server-side Supabase credential and, if using custom JWTs for private Realtime, the appropriate signing configuration must be stored only in the backend hosting provider's secret environment.
5. The hosting environment has not been updated by this change, and no live image upload or Realtime subscription test has been performed.

## Required backend environment configuration

Add values directly to the backend service's secret manager, never to this repository or a mobile build:

```env
SUPABASE_URL=https://tvylfueqtysgwroeoanm.supabase.co
SUPABASE_SECRET_KEY=<server-only Supabase secret key>
```

Use the modern server secret key if available. A legacy service-role key is also privileged and must remain server-only. Do not send either value in chat.

If implementing private Realtime channels with custom WASEL identities, first choose and document the supported token-signing design, then configure only the required signing material in the backend secret manager. Never reuse an arbitrary client JWT or expose signing secrets.

## Required implementation and acceptance tests

- Add a NestJS media adapter that checks the authenticated actor, restaurant ownership, product ownership, MIME signature and byte size before issuing a short-lived upload authorization or accepting a server-mediated upload.
- Use immutable object paths with generated UUIDs; do not trust client filenames.
- Store object bucket/path/checksum/status in Neon only after successful upload verification. Preserve Cloudinary URLs until a verified migration and rollback plan exists.
- Add signed read URLs for private objects and short expiry.
- Add per-order private Realtime authorization. Only the customer belonging to the active order and authorized operations staff may subscribe; only the assigned driver/backend may publish.
- Throttle GPS updates, include timestamps and accuracy, and treat stale positions as stale. Store durable location history only at the agreed retention interval in Neon.
- Test cross-restaurant access denial, cross-customer access denial, unauthorized Realtime join/publish, duplicate upload retries, interrupted uploads, unsupported MIME, oversized files, stale GPS and reconnect behavior.
- Load test gradually at 25, 50 and 100 concurrent sessions; record latency, failures and quota usage.
- Keep Neon financial and order transactions independent of Supabase availability.

## Migration source

The SQL used to provision the buckets is stored at:
`supabase/migrations/202612270001_create_wasel_storage_buckets.sql`

Supabase recorded the applied migration as version `20261227004424` (`create_private_wasel_storage_buckets`). The SQL source is retained in the repository path above. The resulting bucket rows were queried successfully. Security advisors returned no lints.
