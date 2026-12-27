import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { once } from 'node:events';
import { setTimeout as delay } from 'node:timers/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import pg from 'pg';
import argon2 from 'argon2';

const { Client } = pg;
const repoRoot = join(dirname(fileURLToPath(import.meta.url)), '..');
const databaseUrl = process.env.DATABASE_URL;
const baseUrl = 'http://127.0.0.1:3010/api/v1';
const password = 'WASEL-CI-Test-Password-2026!';
const accessSecret = 'wasel-ci-access-secret-not-for-production-64-characters';
const refreshSecret = 'wasel-ci-refresh-secret-not-for-production-64-characters';
const db = new Client({ connectionString: databaseUrl });
let apiProcess;
let apiOutput = '';

function logPass(label) {
  process.stdout.write(`PASS: ${label}\n`);
}

async function request(path, { method = 'GET', token, body, extraHeaders = {} } = {}) {
  const headers = { Accept: 'application/json', ...extraHeaders };
  if (body !== undefined) headers['Content-Type'] = 'application/json';
  if (token) headers.Authorization = `Bearer ${token}`;
  const response = await fetch(`${baseUrl}${path}`, {
    method,
    headers,
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const raw = await response.text();
  let data = null;
  try {
    data = raw ? JSON.parse(raw) : null;
  } catch {
    data = raw;
  }
  return { status: response.status, data };
}

async function createUser(email, role, phone) {
  const passwordHash = await argon2.hash(password, { type: argon2.argon2id });
  const user = await db.query(
    `INSERT INTO users (full_name, email, phone, password_hash, is_active, is_verified)
     VALUES ($1, $2, $3, $4, TRUE, TRUE) RETURNING id`,
    [`WASEL ${role} E2E`, email, phone, passwordHash],
  );
  const userId = user.rows[0].id;
  const roleRow = await db.query('SELECT id FROM roles WHERE code = $1', [role]);
  assert.ok(roleRow.rows[0], `role ${role} must exist after migrations`);
  await db.query('INSERT INTO user_roles (user_id, role_id) VALUES ($1, $2)', [
    userId,
    roleRow.rows[0].id,
  ]);
  if (role === 'CUSTOMER') {
    await db.query('INSERT INTO customer_profiles (user_id) VALUES ($1)', [userId]);
  }
  if (role === 'DRIVER') {
    await db.query(
      `INSERT INTO driver_profiles (user_id, zone_id, national_id_hash, is_online, is_available_for_dispatch)
       VALUES ($1, $2, 'wasel-e2e-driver-hash', TRUE, TRUE)`,
      [userId, zoneId],
    );
    await db.query(
      'INSERT INTO driver_wallets (driver_id, prepaid_balance_p) VALUES ($1, 1000.00)',
      [userId],
    );
  }
  return userId;
}

async function loginSession(email) {
  const result = await request('/auth/login', {
    method: 'POST',
    body: { email, password },
  });
  assert.equal(result.status, 201, `login failed for ${email}: ${JSON.stringify(result.data)}`);
  assert.ok(result.data?.accessToken);
  assert.ok(result.data?.refreshToken);
  return result.data;
}

async function login(email) {
  return (await loginSession(email)).accessToken;
}

async function createRestaurant(ownerId, name, feePaidBy, productPrice) {
  const restaurant = await db.query(
    `INSERT INTO restaurants (
       owner_user_id, zone_id, name_ar, description_ar, address_text, location,
       status, is_temporarily_closed, working_hours_json, min_order_amount,
       delivery_fee, delivery_fee_paid_by
     ) VALUES (
       $1, $2, $3, 'مطعم لاختبارات التكامل', 'عنوان الاختبار',
       ST_GeogFromText('SRID=4326;POINT(36.5 33.5)'),
       'ACTIVE', FALSE, '{}'::jsonb, 50.00, 10.00, $4
     ) RETURNING id`,
    [ownerId, zoneId, name, feePaidBy],
  );
  const restaurantId = restaurant.rows[0].id;
  const category = await db.query(
    'INSERT INTO categories (restaurant_id, name_ar, sort_order) VALUES ($1, $2, 1) RETURNING id',
    [restaurantId, `قسم ${name}`],
  );
  const product = await db.query(
    `INSERT INTO products (restaurant_id, category_id, name_ar, description_ar, price)
     VALUES ($1, $2, 'وجبة اختبار', 'صنف تجريبي', $3) RETURNING id`,
    [restaurantId, category.rows[0].id, productPrice],
  );
  const cheapProduct = await db.query(
    `INSERT INTO products (restaurant_id, category_id, name_ar, description_ar, price)
     VALUES ($1, $2, 'صنف أقل من الحد الأدنى', 'صنف لاختبار الحد الأدنى', 10.00) RETURNING id`,
    [restaurantId, category.rows[0].id],
  );
  return {
    id: restaurantId,
    productId: product.rows[0].id,
    cheapProductId: cheapProduct.rows[0].id,
  };
}

async function transition(orderId, token, targetStatus) {
  const result = await request(`/orders/${orderId}/status`, {
    method: 'PATCH',
    token,
    body: { targetStatus },
  });
  assert.equal(result.status, 200, `${targetStatus} failed: ${JSON.stringify(result.data)}`);
  assert.equal(result.data.status, targetStatus);
}

async function dispatchAndComplete({ orderId, adminToken, driverToken, wrongDriverToken, cashCollected }) {
  const assigned = await request(`/orders/${orderId}/assign-driver`, {
    method: 'POST',
    token: adminToken,
    body: { driverId },
  });
  assert.equal(assigned.status, 201, `driver assignment failed: ${JSON.stringify(assigned.data)}`);

  const wrongDriverAccept = await request(`/orders/${orderId}/status`, {
    method: 'PATCH',
    token: wrongDriverToken,
    body: { targetStatus: 'DRIVER_ACCEPTED' },
  });
  assert.equal(wrongDriverAccept.status, 403);

  const prematureCompletion = await request(`/orders/${orderId}/complete-delivery`, {
    method: 'POST',
    token: driverToken,
    body: { cashCollected },
  });
  assert.equal(prematureCompletion.status, 400);

  await transition(orderId, driverToken, 'DRIVER_ACCEPTED');
  await transition(orderId, driverToken, 'PICKED_UP');
  await transition(orderId, driverToken, 'ON_THE_WAY');
  const completed = await request(`/orders/${orderId}/complete-delivery`, {
    method: 'POST',
    token: driverToken,
    body: { cashCollected },
  });
  assert.equal(completed.status, 201, `delivery completion failed: ${JSON.stringify(completed.data)}`);
  assert.equal(completed.data.status, 'DELIVERED');
  return completed.data;
}

let zoneId;
let driverId;
let customerId;
let secondCustomerId;
let secondDriverId;
let ownerOneId;
let ownerTwoId;
let adminId;
let restaurantOne;
let restaurantTwo;

try {
  assert.ok(databaseUrl, 'DATABASE_URL must point to an isolated CI database');
  await db.connect();

  const zone = await db.query(
    `INSERT INTO service_zones (
       city_name, name_ar, coverage_polygon, center_point, base_delivery_fee, is_active
     ) VALUES (
       'دمشق', 'منطقة اختبار',
       ST_GeogFromText('SRID=4326;POLYGON((36 33, 37 33, 37 34, 36 34, 36 33))'),
       ST_GeogFromText('SRID=4326;POINT(36.5 33.5)'), 0.00, TRUE
     ) RETURNING id`,
  );
  zoneId = zone.rows[0].id;

  customerId = await createUser('customer-e2e@example.invalid', 'CUSTOMER', '+390000000101');
  secondCustomerId = await createUser('customer-two-e2e@example.invalid', 'CUSTOMER', '+390000000102');
  secondDriverId = await createUser('driver-two-e2e@example.invalid', 'DRIVER', '+390000000107');
  ownerOneId = await createUser('owner-one-e2e@example.invalid', 'RESTAURANT_OWNER', '+390000000103');
  ownerTwoId = await createUser('owner-two-e2e@example.invalid', 'RESTAURANT_OWNER', '+390000000104');
  driverId = await createUser('driver-e2e@example.invalid', 'DRIVER', '+390000000105');
  adminId = await createUser('admin-e2e@example.invalid', 'SUPER_ADMIN', '+390000000106');

  restaurantOne = await createRestaurant(ownerOneId, 'مطعم الزبون يدفع التوصيل', 'CUSTOMER', '120.00');
  restaurantTwo = await createRestaurant(ownerTwoId, 'مطعم المطعم يدفع التوصيل', 'RESTAURANT', '200.00');

  await db.query(
    'UPDATE commission_settings SET commission_rate_percent = 15.00 WHERE id = 1',
  );

  apiProcess = spawn(process.execPath, ['backend/dist/main.js'], {
    cwd: repoRoot,
    env: {
      ...process.env,
      PORT: '3010',
      DATABASE_URL: databaseUrl,
      JWT_ACCESS_SECRET: accessSecret,
      JWT_REFRESH_SECRET: refreshSecret,
      CORS_ORIGIN: 'http://127.0.0.1:3010',
    },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  apiProcess.stdout.on('data', (chunk) => { apiOutput += chunk.toString(); });
  apiProcess.stderr.on('data', (chunk) => { apiOutput += chunk.toString(); });

  let live = false;
  for (let attempt = 0; attempt < 60; attempt++) {
    if (apiProcess.exitCode !== null) break;
    try {
      const health = await fetch(`${baseUrl}/health/live`);
      if (health.ok) {
        live = true;
        break;
      }
    } catch {
      // The API is still starting.
    }
    await delay(250);
  }
  assert.ok(live, `API liveness check failed. Output: ${apiOutput}`);
  const readiness = await request('/health');
  assert.equal(readiness.status, 200, 'API must also be ready with a reachable database');
  assert.equal(readiness.data.database, 'connected');
  logPass('liveness and database readiness are checked independently');

  const customerSession = await loginSession('customer-e2e@example.invalid');
  let customerToken = customerSession.accessToken;
  const secondCustomerToken = await login('customer-two-e2e@example.invalid');
  const ownerOneToken = await login('owner-one-e2e@example.invalid');
  const ownerTwoToken = await login('owner-two-e2e@example.invalid');
  const driverToken = await login('driver-e2e@example.invalid');
  const wrongDriverToken = await login('driver-two-e2e@example.invalid');
  const adminToken = await login('admin-e2e@example.invalid');
  logPass('customer, restaurant owners, drivers and super-admin can authenticate');

  const rotatedSession = await request('/auth/refresh', {
    method: 'POST',
    body: { refreshToken: customerSession.refreshToken },
  });
  assert.equal(rotatedSession.status, 201);
  assert.notEqual(rotatedSession.data.refreshToken, customerSession.refreshToken);
  const replayedRefresh = await request('/auth/refresh', {
    method: 'POST',
    body: { refreshToken: customerSession.refreshToken },
  });
  assert.equal(replayedRefresh.status, 401);
  customerToken = rotatedSession.data.accessToken;
  logPass('refresh token rotates and replay of the previous token is rejected');

  const me = await request('/auth/me', { token: customerToken });
  assert.equal(me.status, 200);
  assert.equal(me.data.userId, customerId);
  logPass('authenticated session is accepted by the protected API');

  const missingAuth = await request('/orders', {
    method: 'POST',
    body: {
      restaurantId: restaurantOne.id, zoneId, addressText: 'عنوان', lat: 33.5, lng: 36.5,
      phone: '+390000000101', items: [{ productId: restaurantOne.productId, quantity: 1 }],
    },
  });
  assert.equal(missingAuth.status, 401);
  logPass('order creation without a bearer token is rejected');

  const missingIdempotencyKey = await request('/orders', {
    method: 'POST',
    token: customerToken,
    body: {
      restaurantId: restaurantOne.id, zoneId, addressText: 'عنوان', lat: 33.5, lng: 36.5,
      phone: '+390000000101', items: [{ productId: restaurantOne.productId, quantity: 1 }],
    },
  });
  assert.equal(missingIdempotencyKey.status, 400);
  logPass('authenticated order creation requires an idempotency key');

  const outsideZone = await request('/orders', {
    method: 'POST',
    token: customerToken,
    extraHeaders: { 'Idempotency-Key': randomUUID() },
    body: {
      restaurantId: restaurantOne.id, zoneId, addressText: 'خارج التغطية',
      lat: 35, lng: 38, phone: '+390000000101',
      items: [{ productId: restaurantOne.productId, quantity: 1 }],
    },
  });
  assert.equal(outsideZone.status, 400);
  logPass('delivery outside the active PostGIS service polygon is rejected');

  const belowMinimum = await request('/orders', {
    method: 'POST',
    token: customerToken,
    extraHeaders: { 'Idempotency-Key': randomUUID() },
    body: {
      restaurantId: restaurantOne.id, zoneId, addressText: 'داخل التغطية',
      lat: 33.5, lng: 36.5, phone: '+390000000101',
      items: [{ productId: restaurantOne.cheapProductId, quantity: 1 }],
    },
  });
  assert.equal(belowMinimum.status, 400);
  logPass('order below the restaurant minimum is rejected');

  const orderOneKey = randomUUID();
  const orderOneBody = {
    restaurantId: restaurantOne.id, zoneId, addressText: 'عنوان الزبون الأول',
    lat: 33.5, lng: 36.5, phone: '+390000000101',
    items: [{ productId: restaurantOne.productId, quantity: 1 }],
  };
  const [orderOneResult, concurrentDuplicateOrder] = await Promise.all([
    request('/orders', {
      method: 'POST',
      token: customerToken,
      extraHeaders: { 'Idempotency-Key': orderOneKey },
      body: orderOneBody,
    }),
    request('/orders', {
      method: 'POST',
      token: customerToken,
      extraHeaders: { 'Idempotency-Key': orderOneKey },
      body: orderOneBody,
    }),
  ]);
  assert.equal(orderOneResult.status, 201, JSON.stringify(orderOneResult.data));
  assert.equal(concurrentDuplicateOrder.status, 201, JSON.stringify(concurrentDuplicateOrder.data));
  const orderOneId = orderOneResult.data.id;
  assert.equal(concurrentDuplicateOrder.data.id, orderOneId);
  const reusedKeyWithDifferentBody = await request('/orders', {
    method: 'POST',
    token: customerToken,
    extraHeaders: { 'Idempotency-Key': orderOneKey },
    body: { ...orderOneBody, addressText: 'عنوان مختلف' },
  });
  assert.equal(reusedKeyWithDifferentBody.status, 409);
  const idempotencyRows = await db.query(
    'SELECT COUNT(*)::int AS count FROM order_idempotency_keys WHERE customer_id = $1 AND idempotency_key = $2',
    [customerId, orderOneKey],
  );
  assert.equal(idempotencyRows.rows[0].count, 1);
  logPass('same idempotency key replays the original order; changed payload is rejected without duplicate order');
  assert.equal(orderOneResult.data.totalCustomerDue, '130.00');
  logPass('customer order is created with food plus customer-paid delivery fee');

  const crossRestaurant = await request(`/orders/${orderOneId}/status`, {
    method: 'PATCH',
    token: ownerTwoToken,
    body: { targetStatus: 'ACCEPTED' },
  });
  assert.equal(crossRestaurant.status, 403);
  const isolatedRestaurantOrders = await request('/orders', { token: ownerTwoToken });
  assert.equal(isolatedRestaurantOrders.status, 200);
  assert.equal(isolatedRestaurantOrders.data.some((order) => order.id === orderOneId), false);
  logPass('a different restaurant owner cannot view or change another restaurant order');

  await transition(orderOneId, ownerOneToken, 'ACCEPTED');
  await transition(orderOneId, ownerOneToken, 'PREPARING');
  await transition(orderOneId, ownerOneToken, 'READY');
  logPass('restaurant accepts, prepares and marks the order ready');

  const firstCompletion = await dispatchAndComplete({
    orderId: orderOneId,
    adminToken,
    driverToken,
    wrongDriverToken,
    cashCollected: '130.00',
  });
  assert.equal(firstCompletion.financialSummary.commissionAmountC, '1.50');
  assert.equal(firstCompletion.financialSummary.cashCollectedFromCustomer, '130.00');
  assert.equal(firstCompletion.financialSummary.driverReceivableFromRestaurant, '0.00');
  logPass('driver accepts, picks up, travels and completes customer-paid delivery');

  const duplicateCompletion = await request(`/orders/${orderOneId}/complete-delivery`, {
    method: 'POST',
    token: driverToken,
    body: { cashCollected: '130.00' },
  });
  assert.equal(duplicateCompletion.status, 400);
  logPass('duplicate delivery completion and commission deduction are blocked');

  const firstWallet = await db.query(
    'SELECT prepaid_balance_p FROM driver_wallets WHERE driver_id = $1',
    [driverId],
  );
  assert.equal(firstWallet.rows[0].prepaid_balance_p, '998.50');

  const customerOrders = await request('/orders', { token: customerToken });
  assert.equal(customerOrders.status, 200);
  const completedOrder = customerOrders.data.find((order) => order.id === orderOneId);
  assert.ok(completedOrder);
  assert.ok(completedOrder.status_history.some((event) => event.to_status === 'DELIVERED'));
  const otherCustomerOrders = await request('/orders', { token: secondCustomerToken });
  assert.equal(otherCustomerOrders.status, 200);
  assert.equal(otherCustomerOrders.data.length, 0);
  logPass('customer sees their own full order timeline and not another customer orders');

  const orderTwoResult = await request('/orders', {
    method: 'POST',
    token: customerToken,
    extraHeaders: { 'Idempotency-Key': randomUUID() },
    body: {
      restaurantId: restaurantTwo.id, zoneId, addressText: 'عنوان الزبون الثاني',
      lat: 33.5, lng: 36.5, phone: '+390000000101',
      items: [{ productId: restaurantTwo.productId, quantity: 1 }],
    },
  });
  assert.equal(orderTwoResult.status, 201, JSON.stringify(orderTwoResult.data));
  const orderTwoId = orderTwoResult.data.id;
  assert.equal(orderTwoResult.data.totalCustomerDue, '200.00');
  await transition(orderTwoId, ownerTwoToken, 'ACCEPTED');
  await transition(orderTwoId, ownerTwoToken, 'PREPARING');
  await transition(orderTwoId, ownerTwoToken, 'READY');

  const secondCompletion = await dispatchAndComplete({
    orderId: orderTwoId,
    adminToken,
    driverToken,
    wrongDriverToken,
    cashCollected: '200.00',
  });
  assert.equal(secondCompletion.financialSummary.commissionAmountC, '1.50');
  assert.equal(secondCompletion.financialSummary.driverReceivableFromRestaurant, '10.00');
  const receivable = await db.query(
    'SELECT amount_d, status FROM driver_receivables WHERE order_id = $1',
    [orderTwoId],
  );
  assert.equal(receivable.rows[0].amount_d, '10.00');
  assert.equal(receivable.rows[0].status, 'UNPAID');
  const secondWallet = await db.query(
    'SELECT prepaid_balance_p FROM driver_wallets WHERE driver_id = $1',
    [driverId],
  );
  assert.equal(secondWallet.rows[0].prepaid_balance_p, '997.00');
  logPass('restaurant-paid delivery fee creates driver receivable and commission stays on delivery fee only');

  const cancelOrder = await request('/orders', {
    method: 'POST',
    token: customerToken,
    extraHeaders: { 'Idempotency-Key': randomUUID() },
    body: {
      restaurantId: restaurantOne.id, zoneId, addressText: 'طلب للإلغاء',
      lat: 33.5, lng: 36.5, phone: '+390000000101',
      items: [{ productId: restaurantOne.productId, quantity: 1 }],
    },
  });
  assert.equal(cancelOrder.status, 201);
  const cancelled = await request(`/orders/${cancelOrder.data.id}/status`, {
    method: 'PATCH',
    token: customerToken,
    body: { targetStatus: 'CANCELLED' },
  });
  assert.equal(cancelled.status, 200);
  assert.equal(cancelled.data.status, 'CANCELLED');
  logPass('customer can cancel their own pending order');

  process.stdout.write('WASEL API end-to-end scenarios passed.\n');
} catch (error) {
  process.stderr.write(`WASEL API end-to-end scenarios failed: ${error.stack || error}\n`);
  process.stderr.write(apiOutput);
  process.exitCode = 1;
} finally {
  if (apiProcess && apiProcess.exitCode === null) {
    apiProcess.kill('SIGTERM');
    await Promise.race([once(apiProcess, 'exit'), delay(3000)]);
    if (apiProcess.exitCode === null) apiProcess.kill('SIGKILL');
  }
  try {
    await db.end();
  } catch {
    // The test runner may already have closed the connection.
  }
}
