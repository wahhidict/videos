# WASEL — Order-scoped routing Edge Function

## Endpoint

`POST /functions/v1/wasel-order-route`

Headers:
- `Authorization: Bearer <Supabase Auth access token>`
- `apikey: <publishable key>`
- `Content-Type: application/json`

Body:

```json
{ "orderId": "00000000-0000-4000-8000-000000000000" }
```

Successful response:

```json
{
  "route": { "type": "LineString", "coordinates": [] },
  "distanceMeters": 1234.5,
  "durationSeconds": 250,
  "snapFromMeters": 12.5,
  "snapToMeters": 8.2
}
```

The example values above are illustrative only.

## Authorization and data flow

1. Platform JWT verification remains enabled (`verify_jwt = true`).
2. The function independently validates the bearer token through Supabase Auth `GET /auth/v1/user`.
3. It accepts only an order UUID; callers cannot supply arbitrary origin/destination coordinates.
4. The database adapter resolves the verified Auth ID through `private.auth_identity_map`, requires an active internal user, then checks that the user is the order's customer, assigned driver, restaurant owner/staff, or an administrator.
5. The adapter loads the saved restaurant and delivery coordinates and calls the existing server-only `public.wasel_map_route` with its fixed 100m snap limit.
6. Both the adapter and the underlying graph router are executable only by `service_role`. No secret key is included in Flutter or returned to the caller.

Authorization is based on the verified Auth identity and database records. The function does not trust `user_metadata` or caller-supplied role claims.

## Deliberate limitations

- The returned line is the restaurant-to-delivery route for the order. It is not a turn-by-turn driver GPS navigation route.
- The router returns no route when the graph cannot connect the saved locations within the snap limit. There is no straight-line fallback.
- Static road speeds are used; live traffic, OSM turn restrictions, and route quality certification remain unfinished.
- A missing route and an order the caller cannot access intentionally share the same 404 response.
- Error responses do not disclose SQL details, database rows, or credentials.

## Rollout status

This function is a guarded backend building block only. Do not wire it into the Flutter tracking screen until Supabase Auth sign-in and identity linking are completed and tested. The last database verification showed 0 rows in `auth.users`, 0 rows in `private.auth_identity_map`, and 0 rows in `public.orders`; therefore there is no real signed-in order available for an end-to-end authorization test yet.

The existing NestJS/Neon API remains authoritative for application login and orders. This deployment does not constitute a backend cutover.
