# WASEL — Cloudflare R2 image storage

WASEL stores restaurant menu images in Cloudflare R2. Cloudinary is not required.

## Architecture

1. The authenticated restaurant app asks the NestJS API for a short-lived upload URL.
2. The API checks restaurant ownership/staff isolation and the product relationship.
3. The app uploads the image directly to R2 using the signed URL.
4. The app calls the completion endpoint. The API verifies the object with R2 HeadObject and stores its public URL in PostgreSQL `product_images`.
5. Customer and restaurant menu APIs return the stored image URLs.

The app never receives R2 credentials. Signed upload URLs expire after five minutes.

## Cloudflare setup

1. Create an R2 bucket, for example `wasel-media`.
2. Create an R2 API token scoped to that bucket with Object Read & Write permissions.
3. Configure a public custom domain for the bucket (recommended), for example `media.example.com`. Do not use the S3 API endpoint as the public image URL.
4. In the EthioDeploy API service environment, add:

```env
R2_ACCOUNT_ID=
R2_ACCESS_KEY_ID=
R2_SECRET_ACCESS_KEY=
R2_BUCKET_NAME=wasel-media
R2_PUBLIC_BASE_URL=https://media.example.com
```

Set the values directly in the hosting provider's secret/environment settings. Never commit real values or place them in Flutter.

## CORS

For the bucket's CORS policy, allow the WASEL app origins to send `PUT` requests with the `Content-Type` header. The Flutter native app is not browser-origin constrained, but this also supports future web clients. Do not enable public writes.

## Limits

- Accepted formats: JPEG, PNG, WebP.
- Maximum file size: 8 MiB.
- Upload URL lifetime: 5 minutes.
- Public read is served through the configured custom domain; writes remain signed and authenticated.

## Database

The existing `product_images` table is reused. Migration `008_product_image_indexes.sql` only adds a lookup index. Apply it through the normal reviewed migration process; it has not been run against production by this change.
