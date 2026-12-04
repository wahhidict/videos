# WASEL Session, Data Persistence, and Currency Policy

## Purpose
Application updates must not sign users out unexpectedly or erase customer, restaurant, or driver data. Monetary values are displayed and entered in Syrian pounds (SYP / ل.س).

## Session lifecycle
- The mobile session is stored in Android secure storage under the stable key `wasel.auth.session.v1`.
- Do not rename or remove this key during routine releases. If a storage format change is necessary, implement a backward-compatible migration.
- Keep the Android application ID and release signing key stable across updates. Do not instruct users to uninstall the app to install an update.
- Increase the Android build number (`+N` in `pubspec.yaml`) for every published release while keeping the application ID unchanged.
- GitHub Actions currently produces a debug APK for testing only. Debug signing keys generated on hosted runners are not a stable production update identity. Before distributing updates to real users, configure one persistent release/upload keystore through protected GitHub Actions secrets, sign every release with that same key, and never commit the keystore or passwords to the repository.
- On startup, restore the local session and validate it through `GET /auth/me`.
- On HTTP 401, attempt one refresh-token rotation and retry the original request once.
- Concurrent refresh attempts share one in-flight refresh operation.
- Network errors, timeouts, and server 5xx responses must not erase a stored session.
- Clear local session state only after the refresh endpoint definitively rejects the refresh token (401/403), or after explicit user logout.
- When a session is definitively invalid, clear the authenticated UI state at the same time as the API session so the app never shows a stale signed-in account.
- Missing server-side JWT configuration is a server error, not an invalid-user-session response.

## Data persistence
- User accounts, restaurant profiles, menus, orders, addresses, driver records, and financial records are server-owned data in PostgreSQL/Neon.
- A mobile app update must never reset, recreate, truncate, or delete user records.
- Database changes must use new additive migrations. Existing migrations 001–005 are immutable.
- Do not change commission, driver wallet, prepaid balance, settlement, or receivable calculations as part of session or display-currency work.
- Server-backed profile data, restaurant menus, addresses, order history, driver wallet, and financial records are authoritative and must be fetched from PostgreSQL after sign-in.
- Any unsent cart or temporary draft held only in memory is not guaranteed to survive process termination or an update. If product requirements demand cart persistence, implement it explicitly in app-private storage with a versioned, backward-compatible format; never treat it as the source of truth for orders or balances.
- Uninstalling an app can remove local tokens and cache; server-owned records remain and are restored after the user signs in again.

## Currency
- WASEL's current operating currency is Syrian pound (SYP), displayed as `ل.س`.
- All price entry labels and displayed financial amounts should identify SYP.
- Formatting may add grouping separators and suppress insignificant trailing zeroes, but must not convert, rescale, round stored amounts, or alter API/database values.
- Commission and wallet business logic remain unchanged.

## Release verification checklist
1. Upgrade an existing installation without uninstalling it; confirm the same account remains signed in.
2. Start with a valid access token; confirm `/auth/me` validates the session.
3. Start with an expired access token and valid refresh token; confirm refresh rotation and one retry succeed.
4. Start with an expired/revoked refresh token; confirm the app clears the stale account state and asks for sign-in.
5. Simulate offline startup and refresh; confirm stored session and server data are not deleted.
6. Confirm user profile, restaurant menu, customer addresses, order history, driver wallet, and financial records remain unchanged after upgrade.
7. Confirm mobile and admin amounts are displayed in Syrian pounds.
8. Configure and verify the persistent release signing key before publishing any customer-facing Android update; the debug APK is test-only.
9. Run Flutter format/analyze/tests, Android APK build, web build, API build, and domain tests before release.


## 2026-12-04 — Public discovery and session recovery regression safeguards

- Public endpoints (restaurant discovery, service zones, and public restaurant menus) must not send a stored Bearer token.
- A 401 from a public endpoint must not trigger refresh-token rotation and must never clear a stored user session.
- Protected endpoints may refresh once after a 401. Only an explicit 401 from `/auth/refresh` is treated as definitive refresh-token rejection; 403, network failures, timeouts, and 5xx responses preserve the local session.
- A transient secure-storage read/platform-channel error must not delete the persisted session. Only successfully read but structurally invalid session data may be cleared.
- CI coverage includes a regression test where a public restaurant endpoint returns 401 while the saved session remains intact and no refresh request is issued.
- CI coverage also verifies refresh-token rotation and rejects replay of the previously rotated token against an isolated PostGIS-backed API.
