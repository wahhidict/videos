# WASEL — Cloudinary legacy image provider (dormant)

> Current decision: Supabase Storage is the active provider for new restaurant product-image uploads. Cloudinary is retained only as a dormant compatibility/fallback option. Do not route new uploads to Cloudinary and do not delete existing Cloudinary assets or URLs.

## Legacy implementation

The repository retains `backend/src/modules/media/cloudinary-media.service.ts` and the environment variable names below for reference and a possible controlled fallback. The active `MediaController` is wired to `SupabaseMediaService`; Cloudinary is not registered as the active media provider.

Existing Cloudinary URLs stored in Neon remain valid and are returned unchanged by the image URL resolver. No bulk migration or deletion has been performed.

## Legacy environment variables

These values are not required for the current Supabase upload flow:

```env
CLOUDINARY_CLOUD_NAME=
CLOUDINARY_API_KEY=
CLOUDINARY_API_SECRET=
CLOUDINARY_ASSET_FOLDER=wasel/products
```

Keep any existing credentials in a server-side secret manager only. Never put the API secret in Flutter, React, GitHub, or chat.

## Re-enabling Cloudinary

Do not re-enable this provider by simply adding environment variables. First create an explicit provider-selection design, test old and new image references, and verify rollback behavior. Supabase remains the default until the project owner approves a provider change.
