import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const read = (path) => readFile(new URL(path, import.meta.url), 'utf8');
const migration = await read('../supabase/migrations/20270102120000_wasel_wave_a_core_fixes.sql');
const dispatch = await read('../supabase/migrations/20261229140744_wasel_nearest_group_driver_dispatch.sql');
const tracking = await read('../apps/mobile/lib/screens/order_tracking_screen.dart');
const owner = await read('../apps/mobile/lib/screens/restaurant_owner_screen.dart');

test('Wave A migration remains review-only and uses bounded local road-graph snapping', () => {
  assert.match(migration, /MUST NOT be applied to production/);
  assert.match(migration, /p_max_snap_m integer DEFAULT 300/);
  assert.match(migration, /least\(coalesce\(p_max_snap_m, 300\), 300\)/);
  assert.match(migration, /p_from_lat,p_from_lng,p_to_lat,p_to_lng,300/);
  assert.doesNotMatch(migration, /router\.project-osrm\.org|routing\.openstreetmap\.de/i);
});

test('tracking snapshot exposes restaurant, driver, and customer coordinates', () => {
  assert.match(migration, /'restaurant_lat',v_restaurant_lat/);
  assert.match(migration, /'restaurant_lng',v_restaurant_lng/);
  assert.match(migration, /'driver',CASE/);
  assert.match(migration, /'destination',jsonb_build_object/);
});

test('manual wallet adjustment is admin-only, idempotent, atomic, audited, and cannot create negative balance', () => {
  assert.match(migration, /wasel_admin_adjust_driver_wallet/);
  assert.match(migration, /private\.has_role\('ADMIN'\) OR private\.has_role\('SUPER_ADMIN'\)/);
  assert.match(migration, /FROM public\.driver_wallets[\s\S]*FOR UPDATE/);
  assert.match(migration, /IF v_after < 0 THEN/);
  assert.match(migration, /INSERT INTO public\.wallet_transactions/);
  assert.match(migration, /INSERT INTO public\.financial_ledger/);
  assert.match(migration, /INSERT INTO public\.audit_logs/);
  assert.match(migration, /uq_audit_admin_wallet_adjustment_request/);
});

test('driver online guard uses the configured minimum prepaid balance', () => {
  assert.match(migration, /DRIVER_PREPAID_BALANCE_BELOW_MINIMUM/);
  assert.match(migration, /minimum_driver_prepaid_balance/);
  assert.match(migration, /FROM public\\.driver_wallets[\\s\\S]*FOR UPDATE/);
  assert.match(migration, /wasel_admin_update_driver_balance_minimum/);
});

test('restaurant location and hours writes enforce ownership/zone and validate HH:MM', () => {
  assert.match(migration, /wasel_admin_list_restaurant_locations/);
  assert.match(migration, /wasel_my_restaurant_location/);
  assert.match(migration, /wasel_owner_update_restaurant_location/);
  assert.match(migration, /owner_user_id=v_actor/);
  assert.match(migration, /ST_Covers\\(z\\.coverage_polygon/);
  assert.match(migration, /wasel_set_restaurant_availability\\(p_restaurant_id uuid, p_is_temporarily_closed boolean, p_opens_at text, p_closes_at text\\)/);
  assert.ok(migration.includes("p_opens_at !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'"));
  assert.ok(migration.includes("p_closes_at !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'"));
});

test('dispatch batches the nearest distance cohort for 30 seconds and has a server-side single winner gate', () => {
  assert.match(dispatch, /COALESCE\(driver_offer_timeout_seconds, 30\)/);
  assert.match(dispatch, /floor\(\(e\.distance_m - m\.minimum_m\) \/ v_band\)::integer \+ 1/);
  assert.match(dispatch, /SELECT \* INTO v_order[\s\S]*FOR UPDATE/);
  assert.match(dispatch, /Atomically make this driver the only winner and cancel every sibling\/farther offer/);
  assert.match(dispatch, /SET status = CASE WHEN driver_id = v_actor_id THEN 'ACCEPTED' ELSE 'CANCELLED' END/);
});

test('mobile tracking uses fit-to-points framing, approximate dashed segments, and a draggable sheet', () => {
  assert.match(tracking, /CameraUpdate\.points\(/);
  assert.match(tracking, /approximateSegments/);
  assert.match(tracking, /DraggableScrollableSheet\(/);
  assert.match(tracking, /مسار تقريبي · لا يوجد ETA/);
  assert.match(tracking, /المطعم/);
  assert.match(tracking, /السائق/);
  assert.match(tracking, /الزبون/);
});

test('restaurant owner loads and saves the existing restaurant coordinates', () => {
  assert.match(owner, /_restaurantLat = currentRestaurantLat/);
  assert.match(owner, /_chooseExistingRestaurantLocation/);
  assert.match(owner, /updateMyRestaurantLocation\(/);
});
"));
  assert.ok(migration.includes("p_closes_at !~ '^([01][0-9]|2[0-3]):[0-5][0-9]
});

test('dispatch batches the nearest distance cohort for 30 seconds and has a server-side single winner gate', () => {
  assert.match(dispatch, /COALESCE\(driver_offer_timeout_seconds, 30\)/);
  assert.match(dispatch, /floor\(\(e\.distance_m - m\.minimum_m\) \/ v_band\)::integer \+ 1/);
  assert.match(dispatch, /SELECT \* INTO v_order[\s\S]*FOR UPDATE/);
  assert.match(dispatch, /Atomically make this driver the only winner and cancel every sibling\/farther offer/);
  assert.match(dispatch, /SET status = CASE WHEN driver_id = v_actor_id THEN 'ACCEPTED' ELSE 'CANCELLED' END/);
});

test('mobile tracking uses fit-to-points framing, approximate dashed segments, and a draggable sheet', () => {
  assert.match(tracking, /CameraUpdate\.points\(/);
  assert.match(tracking, /approximateSegments/);
  assert.match(tracking, /DraggableScrollableSheet\(/);
  assert.match(tracking, /مسار تقريبي · لا يوجد ETA/);
  assert.match(tracking, /المطعم/);
  assert.match(tracking, /السائق/);
  assert.match(tracking, /الزبون/);
});

test('restaurant owner loads and saves the existing restaurant coordinates', () => {
  assert.match(owner, /_restaurantLat = currentRestaurantLat/);
  assert.match(owner, /_chooseExistingRestaurantLocation/);
  assert.match(owner, /updateMyRestaurantLocation\(/);
});
"));
});

test('dispatch batches the nearest distance cohort for 30 seconds and has a server-side single winner gate', () => {
  assert.match(dispatch, /COALESCE\(driver_offer_timeout_seconds, 30\)/);
  assert.match(dispatch, /floor\(\(e\.distance_m - m\.minimum_m\) \/ v_band\)::integer \+ 1/);
  assert.match(dispatch, /SELECT \* INTO v_order[\s\S]*FOR UPDATE/);
  assert.match(dispatch, /Atomically make this driver the only winner and cancel every sibling\/farther offer/);
  assert.match(dispatch, /SET status = CASE WHEN driver_id = v_actor_id THEN 'ACCEPTED' ELSE 'CANCELLED' END/);
});

test('mobile tracking uses fit-to-points framing, approximate dashed segments, and a draggable sheet', () => {
  assert.match(tracking, /CameraUpdate\.points\(/);
  assert.match(tracking, /approximateSegments/);
  assert.match(tracking, /DraggableScrollableSheet\(/);
  assert.match(tracking, /مسار تقريبي · لا يوجد ETA/);
  assert.match(tracking, /المطعم/);
  assert.match(tracking, /السائق/);
  assert.match(tracking, /الزبون/);
});

test('restaurant owner loads and saves the existing restaurant coordinates', () => {
  assert.match(owner, /_restaurantLat = currentRestaurantLat/);
  assert.match(owner, /_chooseExistingRestaurantLocation/);
  assert.match(owner, /updateMyRestaurantLocation\(/);
});
