# WASEL Android background location and push setup

This branch contains the application-side integration only. No Firebase project,
service-account key, FCM server credential, or `google-services.json` is committed.

## Driver background location

The driver location stream uses Geolocator's Android foreground-location
service. It is started only after the driver explicitly switches online and
grants the required permissions. Android displays an ongoing notification while
the stream is active. The service is stopped when the driver goes offline or
the driver workspace is disposed.

The app manifest declares:

- `ACCESS_COARSE_LOCATION` and `ACCESS_FINE_LOCATION`: foreground location.
- `ACCESS_BACKGROUND_LOCATION`: continued location access while the app is not visible.
- `FOREGROUND_SERVICE`: foreground-service base permission.
- `FOREGROUND_SERVICE_LOCATION`: Android 14+ location foreground-service type.
- `POST_NOTIFICATIONS`: visible service notification on Android 13+.

Geolocator contributes its own `GeolocatorLocationService` declaration with
`foregroundServiceType="location"` through manifest merging. Do not add a
second manual service declaration for the same plugin service.

Before testing, install the app, sign in as an approved driver, switch Location
Services on, grant precise location, then grant **Allow all the time** in
Android App Info → Permissions → Location. The app first requests foreground
location and then requests background location; Android may require the user
to finish the latter in Settings. If the permission is denied, the app refuses
to start driver online tracking instead of pretending background GPS is active.

The foreground service must be started while the app is visible. Android
restricts starting location foreground services from the background. Battery
optimization and vendor-specific task managers may still affect delivery; test
on the target Samsung/Xiaomi/etc. devices. Do not describe this as guaranteed
tracking after force-stop: Android stops app work after a force-stop.

For Google Play, declare the background location use in the Play Console
permissions declaration and provide a prominent in-app disclosure. Request
background location only for the core driver-online workflow and only after the
driver chooses to go online. Review the current Play policy before publishing.

## Firebase Cloud Messaging (optional; disabled until configured)

The Flutter dependencies and token lifecycle service are present, but Firebase
is deliberately not initialized by the app. If `Firebase.apps` is empty, token
registration and revocation are safe no-ops. No placeholder Firebase project or
credentials are supplied.

To enable FCM:

1. Create a real Firebase project owned by WASEL.
2. Register Android app ID `com.wasel.platform.wasel_mobile`.
3. Download the matching real `google-services.json` into
   `apps/mobile/android/app/google-services.json` (do not commit it unless the
   repository's secrets policy explicitly permits it; use a secure CI secret
   or private build artifact where possible).
4. Add the Google Services Gradle plugin to `apps/mobile/android/settings.gradle.kts`
   and apply `com.google.gms.google-services` in
   `apps/mobile/android/app/build.gradle.kts`, using the current Firebase
   documented plugin version.
5. Rebuild and confirm that Firebase's native default app is initialized.
   `WaselPushTokenService` will then request notification permission, fetch
   the FCM token, upsert it into `device_push_tokens`, track token refreshes,
   and mark it revoked before logout.
6. Apply the push-token SQL migration after reviewing it. The table stores
   FCM device tokens; it does not send notifications by itself.
7. Implement server-side sending later using a trusted server environment and
   Firebase Admin credentials. Never place service-account JSON or FCM server
   credentials in the Flutter app.

The current app has no sender, no notification payload contract, and no
background message handler. This change is the registration/storage foundation
only; it does not claim that push notifications are already delivered.

## Restaurant response SLA

The SQL migration adds a configurable response timeout (default 60 seconds),
sets a due timestamp for new PENDING orders, marks accepted/rejected orders as
resolved, and provides `public.wasel_escalate_overdue_restaurant_orders`.
That RPC marks overdue PENDING orders ESCALATED and creates in-app notifications
for ADMIN/SUPER_ADMIN accounts. It does not cancel orders automatically.

After the migration is reviewed and applied, configure a trusted scheduler
(e.g. Supabase Cron or an external secured scheduled worker) to call the RPC
every 30–60 seconds using the service role in a server-side secret store. Never
ship the service-role key to Flutter. Admins can then inspect the escalation
and use the existing order status workflow to accept/reject/cancel with reason.
