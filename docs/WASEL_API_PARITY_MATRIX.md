# WASEL API parity matrix — Neon/NestJS to Supabase

Date: 2026-12-28  
Working branch: `wasel-supabase-unification`  
Purpose: release checklist for replacing the current NestJS API without changing business behavior.

## Status definitions

- **Supabase primitive exists** — Auth, table, RPC, Edge Function or Storage object exists; this does not prove client integration or end-to-end parity.
- **Partial** — some server-side pieces or web adapter methods exist, but the complete mobile/admin contract is not covered.
- **Missing / verify** — no complete replacement was confirmed during this audit.
- **Legacy active** — the current mobile client still calls the NestJS route. Do not remove it until its replacement is complete.

## Auth — `/api/v1/auth`

| NestJS contract | Supabase replacement | Status / gate |
|---|---|---|
| POST `bootstrap-admin` | `wasel-bootstrap-admin` Edge Function + first-admin claim RPC | Primitive deployed. Must run controlled first-admin onboarding with verified email and bootstrap token. |
| POST `register` | Supabase Auth sign-up; DB trigger provisions CUSTOMER profile only | Primitive exists. Customer registration and email-confirmation behavior need real-device tests. |
| POST `login` | Supabase Auth password sign-in | Primitive exists. Mobile app still uses legacy login. |
| POST `refresh` | Supabase Auth refresh session | Primitive exists. Mobile app still uses legacy refresh token flow. |
| POST `password-reset/request` | Supabase Auth password recovery | Missing from the WASEL client flow; implement deep link / recovery screen and test expiry. |
| GET `me` | Supabase Auth getUser + server-controlled `app_metadata` + identity map | Partial. Claim helper refreshes JWT after identity linking; profile read contract and role checks need full parity. |
| Profile claim invitation | `wasel-issue-profile-invite` + `claim_preprovisioned_wasel_profile` | Server primitives deployed. React client claim helper added; mobile service helper exists. Claim UI and real identity test remain. |

## Orders — `/api/v1/orders`

| NestJS contract | Supabase replacement | Status / gate |
|---|---|---|
| GET `/` | RLS-scoped `orders` query | Partial; verify exact customer/driver/restaurant/admin visibility and response shape. |
| GET `:id/driver-location` | `wasel_order_driver_location` RPC | Primitive exists; actor/active-order tests and mobile wiring remain. |
| POST `/` | `wasel_create_order` transactional RPC | Primitive exists; validate item snapshots, zone eligibility, idempotency, fees and concurrency against NestJS contract. |
| PATCH `:id/status` | `wasel_transition_order_status` RPC | Primitive exists; verify allowed transition graph for each actor. |
| POST `:id/assign-driver` | `wasel_assign_driver` RPC | Primitive exists; test concurrent assignment and driver eligibility. |
| POST `:id/decline-driver-offer` | `wasel_decline_driver_offer` RPC | Primitive exists; verify offer expiry/reassignment behavior. |
| POST `:id/complete-delivery` | `wasel_complete_delivery` RPC | Primitive exists; financial concurrency/idempotency tests are mandatory. |
| GET order route | `wasel-order-route` Edge Function + service-only order route RPC | Deployed; requires a real linked Auth identity and order for end-to-end authorization test. No straight-line fallback. |

## Driver — `/api/v1/driver`

| NestJS contract | Supabase replacement | Status / gate |
|---|---|---|
| GET `/wallet` | RLS-scoped `driver_wallets`, `wallet_transactions`, `driver_receivables` reads | Partial; verify owner isolation and exact totals. |
| PATCH `/online-status` | `wasel_set_driver_online` RPC | Primitive exists; mobile wiring and availability lifecycle tests remain. |
| POST `/location` | `wasel_record_driver_location` RPC | Primitive exists; enforce active assignment, freshness and rate limits; test spoofed/stale coordinates. |
| POST `/topup-requests` | `wasel_request_driver_topup` RPC + private Storage proof upload | Primitive exists; test proof ownership, MIME, size, approval/rejection and wallet posting. |

## Restaurants — `/api/v1/restaurants`

| NestJS contract | Supabase replacement | Status / gate |
|---|---|---|
| GET `/mine` | RLS-scoped owner/staff restaurant lookup | Partial; verify staff membership and response contract. |
| POST `/applications` | `wasel_submit_restaurant_application` RPC | Primitive exists; mobile form and approval lifecycle tests remain. |
| GET `/service-zones` | RLS-safe service zone query | Partial; only approved active delivery polygons may be used for coverage decisions. |
| PATCH `:id/availability` | `wasel_set_restaurant_availability` RPC | Primitive exists; mobile wiring and staff-ownership tests remain. |
| GET `:id/manage-menu` | RLS-scoped categories/products/options/images queries | Partial; test restaurant ownership/staff boundaries. |
| POST `:id/categories` | Direct insert with RLS or dedicated RPC | Missing parity confirmation; implement and validate. |
| GET `/` | Active, non-deleted restaurant query | Partial; verify sorting, visibility, temporary closure and zone filtering. |
| GET `:id/menu` | RLS-scoped menu query | Partial; verify hidden/unavailable products and option pricing. |
| POST `:id/products/:productId/options` | Direct insert with RLS or dedicated RPC | Missing parity confirmation; implement and validate. |
| POST `:id/products` | Direct insert with RLS or dedicated RPC | Missing parity confirmation; implement and validate. |
| PATCH `:id/products/:productId/availability` | RLS update or dedicated RPC | Missing parity confirmation; implement and validate. |
| POST `:id/promotions` | Promotions schema/policies and write path | Missing parity confirmation; implement and validate. |

## Admin — `/api/v1/admin`

| NestJS contract | Supabase replacement | Status / gate |
|---|---|---|
| GET `/kpis` | `wasel_admin_dashboard_kpis` + commission settings read | Web adapter partial; admin role and totals tests remain. |
| PATCH `/commission` | `wasel_update_commission_rate` RPC | Primitive exists; verify audit trail and delivery-fee-only calculation. |
| GET `/receivables` | RLS/admin-scoped `driver_receivables` reads | Web adapter partial; reconcile unpaid totals. |
| GET `/topups` | Top-up/proof/user reads + signed Storage URLs | Web adapter partial; test signed URL ownership and expiry. |
| PATCH `/topups/:id/review` | `wasel_review_topup_request` RPC | Primitive exists; test duplicate review and exactly-once wallet posting. |
| GET `/service-zones` | `service_zones` read | Web adapter partial; coverage geometry still requires approval. |
| POST `/service-zones` | `wasel_admin_upsert_service_zone` RPC | Primitive exists; validate polygon topology and delivery boundaries. |
| PATCH `/restaurants/:id/location` | `wasel_admin_update_restaurant_location` RPC | Primitive exists; audit and coordinate-bound tests remain. |
| GET `/restaurants` | Admin-scoped restaurants/users/zones reads | Web adapter partial. |
| GET `/restaurants/:restaurantId/details` | Restaurant/menu/orders/images reads | Web adapter partial. |
| POST `/restaurants/:restaurantId/delete` | `wasel_admin_soft_delete_restaurant` RPC | Primitive exists; re-auth and audit tests remain. |
| PATCH `/restaurants/:id/review` | `wasel_admin_review_restaurant` RPC | Primitive exists; status and owner-notification tests remain. |
| GET `/drivers` | Driver profile/user/wallet/zone reads | Web adapter partial. |
| PATCH `/drivers/:driverId/verification` | `wasel_admin_review_driver` RPC | Primitive exists; audit and zone assignment tests remain. |
| POST `/settlements` | `wasel_record_restaurant_settlement` RPC | Primitive exists; exact receivable reconciliation and idempotency tests remain. |
| POST `/ledger/:id/reverse` | `wasel_post_ledger_reversal` RPC | Primitive exists; append-only reversal and duplicate prevention tests remain. |
| GET `/settings` | Platform and commission settings reads | Web adapter partial. |
| PATCH `/settings` | `wasel_admin_update_platform_settings` RPC | Primitive exists; range validation and audit tests remain. |
| GET `/audit-logs` | Admin-scoped `audit_logs` read | Web adapter partial. |

## Maps, media and health

| NestJS contract | Supabase replacement | Status / gate |
|---|---|---|
| GET `/maps/route` | Client map route RPC / order-scoped route Edge Function | Partial. Order route is deployed; graph quality, turn restrictions and live traffic are not complete. |
| POST product image upload | Supabase Storage private bucket `wasel-menu-images` | Storage helper exists; complete upload ownership/MIME/size/rollback test remains. |
| POST product image complete | Supabase Storage object verification + DB metadata update | Missing parity confirmation; implement before switching restaurant media. |
| GET health/live and health | Supabase project health + Edge Function readiness checks | Missing consolidated readiness contract; add operational checks before cutover. |

## Cutover rule

No route is considered migrated merely because its table or RPC exists. Each route must have:
1. contract-compatible request/response behavior;
2. authenticated actor and tenant/ownership enforcement;
3. positive and negative tests;
4. idempotency/concurrency tests where state or money changes;
5. client integration (Flutter or React) and end-to-end verification.

The Flutter app currently initializes a separate Supabase service boundary but the primary `WaselApi` still points to NestJS. The web adapter is feature-flagged and incomplete. Neon and NestJS must remain online until every row above is either verified complete or explicitly retired with an approved product decision.

## Financial invariants

All replacement flows must preserve:
- driver prepaid wallet and admin-recorded cash/transfer top-ups;
- commission as a configurable percentage of delivery fee only, never food subtotal;
- commission debit only after successful delivery completion;
- full delivery fare payable to the driver when restaurant is the payer;
- append-only ledger corrections through compensating entries.
