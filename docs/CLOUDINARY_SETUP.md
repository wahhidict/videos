# WASEL — Cloudinary image storage

WASEL stores restaurant menu images in Cloudinary. The backend issues short-lived signed upload parameters; the restaurant app uploads the image directly to Cloudinary. The API secret never leaves the backend.

## Architecture

1. The authenticated restaurant app requests upload authorization from the NestJS API.
2. The API verifies restaurant isolation, confirms that the product belongs to the restaurant, validates the requested MIME type and size, then signs the Cloudinary upload parameters.
3. Flutter uploads the image to Cloudinary using a multipart request. The app receives no API secret.
4. Flutter sends the returned `public_id`, `version`, and Cloudinary response signature to the API.
5. The API verifies the response signature, fetches the resource through the Cloudinary Admin API, checks its actual type and size, and stores the verified secure URL in PostgreSQL `product_images`.
6. Customer and restaurant menu APIs continue returning the saved image URLs; no database schema change is required.

## Cloudinary API key permissions

Use a dedicated product-environment API key for WASEL.

- Preferred: **Media Library Admin**. This grants access to the Media Library without granting Master Admin access to the whole Cloudinary product environment.
- Do not use **Master Admin** for this integration.
- If the key uses **Media Library User**, it must also have a Contributor, Editor, or Manager folder role for the target folder. Cloudinary documents that API-key folder roles are assigned programmatically through the Admin API, not directly in the Console. Without that folder access, uploads or resource verification can be denied.

The upload folder defaults to `wasel/products`. Keep that folder accessible to the selected API key.

## EthioDeploy environment

Add these variables to the **Backend/API service** environment, not Flutter and not the Cloudflare Pages frontend:

```env
CLOUDINARY_CLOUD_NAME=
CLOUDINARY_API_KEY=
CLOUDINARY_API_SECRET=
CLOUDINARY_ASSET_FOLDER=wasel/products
```

Set values directly in EthioDeploy's secret/environment settings. Never commit real values, put the API secret in Flutter, or send it in chat.

## Upload constraints

- Accepted formats: JPEG, PNG, WebP.
- Maximum file size: 8 MiB.
- Upload authorization timestamp is generated per upload and Cloudinary signed uploads accept it for up to one hour.
- The backend verifies Cloudinary's response signature and then checks the resource metadata through the Admin API before saving its URL.
- The database table `product_images` is reused. No production migration is required for this provider change.

## Activation checklist

1. Confirm the dedicated API key has the permissions described above.
2. Set the four environment variables in EthioDeploy.
3. Redeploy the Backend/API service.
4. Test uploading one JPG, one PNG, and one WebP from the restaurant app.
5. Confirm the saved images load in the customer menu.
