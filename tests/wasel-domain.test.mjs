import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import {
  OrderStatus,
  assertActorCanTransition,
  assertValidTransition,
  calculateDeliveryFinancials,
} from '../shared/financial-engine.mjs';
import { hasValidWorkingHours, isWithinWorkingHours } from '../shared/restaurant-hours.mjs';
import { isRetryableTransactionError, withRetryableTransaction } from '../shared/transaction-retry.mjs';

test('Case A: Customer pays F + D, zero commission on F, C deducted from prepaid P only', () => {
  const res = calculateDeliveryFinancials({
    foodAmountF: '125000.00',
    deliveryFeeD: '10000.00',
    deliveryFeePaidBy: 'CUSTOMER',
    commissionRatePercent: '15.00',
    walletBalanceBeforeP: '50000.00',
  });

  assert.equal(res.commissionAmountC, '1500.00');
  assert.equal(res.cashCollectedFromCustomer, '135000.00');
  assert.equal(res.driverReceivableFromRestaurant, '0.00');
  assert.equal(res.walletBalanceAfterP, '48500.00');
  assert.equal(res.lowBalanceWarning, false);
  assert.equal(res.driverAutoBanned, false);
});

test('Case B: Restaurant pays D, cash collected is strictly F, D recorded in driver_receivables', () => {
  const res = calculateDeliveryFinancials({
    foodAmountF: '80000.00',
    deliveryFeeD: '8000.00',
    deliveryFeePaidBy: 'RESTAURANT',
    commissionRatePercent: '20.00',
    walletBalanceBeforeP: '6000.00',
    lowBalanceThreshold: '5000.00',
  });

  assert.equal(res.commissionAmountC, '1600.00');
  assert.equal(res.cashCollectedFromCustomer, '80000.00');
  assert.equal(res.driverReceivableFromRestaurant, '8000.00');
  assert.equal(res.walletBalanceAfterP, '4400.00');
  assert.equal(res.lowBalanceWarningConfigured, true);
  assert.equal(res.lowBalanceWarning, true);
  assert.equal(res.driverAutoBanned, false);
});

test('Unconfigured commission rate results in 0.00 without inventing a default', () => {
  const res = calculateDeliveryFinancials({
    foodAmountF: '45000.00',
    deliveryFeeD: '9000.00',
    deliveryFeePaidBy: 'CUSTOMER',
    commissionRatePercent: null,
    walletBalanceBeforeP: '10000.00',
  });

  assert.equal(res.commissionConfigured, false);
  assert.equal(res.commissionAmountC, '0.00');
  assert.equal(res.walletBalanceAfterP, '10000.00');
});

test('Order state machine enforces valid transitions and rejects illegal jumps', () => {
  assertValidTransition(OrderStatus.PENDING, OrderStatus.ACCEPTED);
  assertValidTransition(OrderStatus.READY, OrderStatus.DRIVER_ASSIGNED);
  assert.throws(() => assertValidTransition(OrderStatus.PENDING, OrderStatus.DELIVERED));
  assert.throws(() => assertValidTransition(OrderStatus.DELIVERED, OrderStatus.CANCELLED));
});


test('Actor permissions prevent restaurants and drivers from bypassing assignment and financial completion', () => {
  assertActorCanTransition({
    roles: ['RESTAURANT_OWNER'],
    fromStatus: OrderStatus.PENDING,
    toStatus: OrderStatus.ACCEPTED,
  });
  assertActorCanTransition({
    roles: ['DRIVER'],
    fromStatus: OrderStatus.DRIVER_ASSIGNED,
    toStatus: OrderStatus.DRIVER_ACCEPTED,
  });
  assertActorCanTransition({
    roles: ['DRIVER'],
    fromStatus: OrderStatus.DRIVER_ACCEPTED,
    toStatus: OrderStatus.PICKED_UP,
  });
  assertActorCanTransition({
    roles: ['CUSTOMER'],
    fromStatus: OrderStatus.ACCEPTED,
    toStatus: OrderStatus.CANCELLED,
  });

  assert.throws(() => assertActorCanTransition({
    roles: ['RESTAURANT_OWNER'],
    fromStatus: OrderStatus.READY,
    toStatus: OrderStatus.DRIVER_ASSIGNED,
  }));
  assert.throws(() => assertActorCanTransition({
    roles: ['DRIVER'],
    fromStatus: OrderStatus.PICKED_UP,
    toStatus: OrderStatus.DELIVERED,
  }));
  assert.throws(() => assertActorCanTransition({
    roles: ['CUSTOMER'],
    fromStatus: OrderStatus.PENDING,
    toStatus: OrderStatus.ACCEPTED,
  }));
  assert.throws(() => assertActorCanTransition({
    roles: [],
    fromStatus: OrderStatus.PENDING,
    toStatus: OrderStatus.CANCELLED,
  }));
});


test('Driver must accept an offer before confirming pickup', () => {
  assert.throws(() => assertActorCanTransition({
    roles: ['DRIVER'],
    fromStatus: OrderStatus.DRIVER_ASSIGNED,
    toStatus: OrderStatus.PICKED_UP,
  }));
  assert.throws(() => assertActorCanTransition({
    roles: ['DRIVER'],
    fromStatus: OrderStatus.DRIVER_ACCEPTED,
    toStatus: OrderStatus.ON_THE_WAY,
  }));
  assertActorCanTransition({
    roles: ['DRIVER'],
    fromStatus: OrderStatus.PICKED_UP,
    toStatus: OrderStatus.ON_THE_WAY,
  });
});


test('Driver cannot complete delivery before marking the order on the way', () => {
  assert.throws(() => assertValidTransition(OrderStatus.PICKED_UP, OrderStatus.DELIVERED));
  assert.doesNotThrow(() => assertValidTransition(OrderStatus.ON_THE_WAY, OrderStatus.DELIVERED));
});


test('Admin cannot impersonate driver acceptance, pickup, or delivery stages', () => {
  for (const toStatus of [
    OrderStatus.DRIVER_ACCEPTED,
    OrderStatus.PICKED_UP,
    OrderStatus.ON_THE_WAY,
    OrderStatus.DELIVERED,
    OrderStatus.READY,
  ]) {
    assert.throws(() => assertActorCanTransition({
      roles: ['ADMIN'],
      fromStatus: OrderStatus.DRIVER_ASSIGNED,
      toStatus,
    }));
  }
  assert.doesNotThrow(() => assertActorCanTransition({
    roles: ['ADMIN'],
    fromStatus: OrderStatus.DRIVER_ASSIGNED,
    toStatus: OrderStatus.CANCELLED,
  }));
  assert.throws(() => assertActorCanTransition({
    roles: ['ADMIN'],
    fromStatus: OrderStatus.ON_THE_WAY,
    toStatus: OrderStatus.DELIVERED,
  }));
});


test('Low-balance warning remains disabled until an amount is explicitly configured', () => {
  const res = calculateDeliveryFinancials({
    foodAmountF: '100.00',
    deliveryFeeD: '10.00',
    deliveryFeePaidBy: 'CUSTOMER',
    commissionRatePercent: null,
    walletBalanceBeforeP: '0.00',
  });

  assert.equal(res.lowBalanceWarningConfigured, false);
  assert.equal(res.lowBalanceWarning, false);
  assert.equal(res.driverAutoBanned, false);
});

test('Configured low-balance warning does not ban or block the driver', () => {
  const res = calculateDeliveryFinancials({
    foodAmountF: '100.00',
    deliveryFeeD: '10.00',
    deliveryFeePaidBy: 'CUSTOMER',
    commissionRatePercent: null,
    walletBalanceBeforeP: '0.00',
    lowBalanceThreshold: '100.00',
  });

  assert.equal(res.lowBalanceWarningConfigured, true);
  assert.equal(res.lowBalanceWarning, true);
  assert.equal(res.driverAutoBanned, false);
});


test('Product option price DTO accepts valid non-negative SYP decimal values and rejects malformed values', () => {
  const controllerSource = readFileSync(
    new URL('../backend/src/modules/restaurants/restaurants.controller.ts', import.meta.url),
    'utf8',
  );
  const match = controllerSource.match(/@Matches\((\/.*\/)\) extraPrice!: string;/);
  assert.ok(match, 'CreateProductOptionDto must declare a Matches regex on extraPrice');

  const literal = match[1];
  const lastSlash = literal.lastIndexOf('/');
  const validator = new RegExp(literal.slice(1, lastSlash), literal.slice(lastSlash + 1));

  for (const value of ['0', '0.50', '12', '12.75']) {
    assert.equal(validator.test(value), true, `expected ${value} to be accepted`);
  }
  for (const value of ['', '-1', '.50', '1.', '1.234', 'abc', '1.2.3']) {
    assert.equal(validator.test(value), false, `expected ${value} to be rejected`);
  }
});


test('Ledger reversal is serialized, locks the original row, rejects reversal chains, and checks prior reversals', () => {
  const financeSource = readFileSync(
    new URL('../backend/src/modules/finance/financial-engine.service.ts', import.meta.url),
    'utf8',
  );
  const methodStart = financeSource.indexOf('async postLedgerReversal(');
  assert.notEqual(methodStart, -1, 'postLedgerReversal method must exist');
  const method = financeSource.slice(methodStart);

  assert.match(method, /withSerializableTx/);
  assert.match(method, /FROM financial_ledger\s+WHERE id = \$1\s+FOR UPDATE/i);
  assert.match(method, /orig\.status === 'REVERSAL'/);
  assert.match(method, /orig\.reversal_of_ledger_id !== null/);
  assert.match(method, /WHERE reversal_of_ledger_id = \$1/);
  assert.match(method, /تم عكس هذا القيد مسبقاً/);
  assert.doesNotMatch(method, /UPDATE\s+driver_wallets/i);
  assert.doesNotMatch(method, /UPDATE\s+wallet_transactions/i);
});

test('Migration 006 fails closed on legacy reversal anomalies and adds a unique reversal guard', () => {
  const migration = readFileSync(
    new URL('../database/migrations/006_financial_ledger_reversal_guard.sql', import.meta.url),
    'utf8',
  );

  assert.match(migration, /GROUP BY reversal_of_ledger_id\s+HAVING COUNT\(\*\) > 1/i);
  assert.match(migration, /RAISE EXCEPTION/i);
  assert.match(migration, /original\.status = 'REVERSAL'/);
  assert.match(
    migration,
    /CREATE UNIQUE INDEX uq_financial_ledger_one_reversal_per_original\s+ON financial_ledger \(reversal_of_ledger_id\)\s+WHERE reversal_of_ledger_id IS NOT NULL/i,
  );
});


test('Restaurant working hours support same-day and overnight schedules in Damascus local time', () => {
  assert.equal(hasValidWorkingHours({ open: '09:00', close: '17:00' }), true);
  assert.equal(isWithinWorkingHours('09:00', '09:00', '17:00'), true);
  assert.equal(isWithinWorkingHours('16:59', '09:00', '17:00'), true);
  assert.equal(isWithinWorkingHours('17:00', '09:00', '17:00'), false);
  assert.equal(isWithinWorkingHours('08:59', '09:00', '17:00'), false);

  assert.equal(isWithinWorkingHours('18:00', '18:00', '02:00'), true);
  assert.equal(isWithinWorkingHours('23:59', '18:00', '02:00'), true);
  assert.equal(isWithinWorkingHours('00:01', '18:00', '02:00'), true);
  assert.equal(isWithinWorkingHours('01:59', '18:00', '02:00'), true);
  assert.equal(isWithinWorkingHours('02:00', '18:00', '02:00'), false);
  assert.equal(isWithinWorkingHours('17:59', '18:00', '02:00'), false);

  assert.equal(isWithinWorkingHours('12:00', '12:00', '12:00'), false);
  assert.equal(hasValidWorkingHours({ open: '25:00', close: '02:00' }), false);
});

test('Order creation delegates its opening-hours gate to the tested overnight-hours helper', () => {
  const orderSource = readFileSync(
    new URL('../backend/src/modules/orders/orders.service.ts', import.meta.url),
    'utf8',
  );
  assert.match(orderSource, /restaurantHours\.hasValidWorkingHours\(hours\)/);
  assert.match(orderSource, /restaurantHours\.isWithinWorkingHours\(now, opensAt, closesAt\)/);
});


test('JWT guard treats missing server configuration as 500, not an invalid user session', () => {
  const guardSource = readFileSync(
    new URL('../backend/src/common/guards/jwt-rbac.guard.ts', import.meta.url),
    'utf8',
  );
  assert.match(guardSource, /if \(!secret\)\s*\{\s*throw new InternalServerErrorException/);
  assert.doesNotMatch(
    guardSource,
    /if \(!secret\)\s*\{\s*throw new UnauthorizedException/,
  );
});


test('expired driver-offer cleanup is limited to the polling driver, not customer or restaurant polling', () => {
  const orderSource = readFileSync(
    new URL('../backend/src/modules/orders/orders.service.ts', import.meta.url),
    'utf8',
  );
  const methodStart = orderSource.indexOf('async listOrdersForPrincipal(');
  const methodEnd = orderSource.indexOf('async transitionStatus(', methodStart);
  assert.notEqual(methodStart, -1);
  assert.notEqual(methodEnd, -1);
  const method = orderSource.slice(methodStart, methodEnd);
  assert.match(method, /if \(principal\.roles\.includes\('DRIVER'\)\)/);
  assert.match(method, /AND o\.driver_id = \$1/);
  assert.match(method, /\[principal\.userId\]/);
  assert.doesNotMatch(method, /WHERE o\.status = 'DRIVER_ASSIGNED'\s+AND d\.accepted_at/);
});


test('login limiter resets expired lockouts and prunes stale in-memory buckets', () => {
  const authSource = readFileSync(
    new URL('../backend/src/modules/auth/auth.service.ts', import.meta.url),
    'utf8',
  );
  assert.match(authSource, /entry\.lockedUntilMs > 0 && entry\.lockedUntilMs <= now/);
  assert.match(authSource, /now - entry\.lastFailureAtMs > 15 \* 60 \* 1000/);
  assert.match(authSource, /if \(this\.loginLimiter\.size > 5000\)/);
  assert.match(authSource, /this\.loginLimiter\.delete\(address\)/);
});


test('Serializable transaction helper retries PostgreSQL serialization failures and returns the committed result', async () => {
  let attempts = 0;
  const result = await withRetryableTransaction(async () => {
    attempts += 1;
    if (attempts === 1) throw Object.assign(new Error('serialization failure'), { code: '40001' });
    return 'committed';
  }, { maxAttempts: 3, baseDelayMs: 0, random: () => 0, sleep: async () => {} });

  assert.equal(result, 'committed');
  assert.equal(attempts, 2);
});

test('Serializable transaction helper retries deadlocks but never retries unrelated database errors', async () => {
  assert.equal(isRetryableTransactionError({ code: '40P01' }), true);
  assert.equal(isRetryableTransactionError({ code: '23505' }), false);

  let attempts = 0;
  await assert.rejects(() => withRetryableTransaction(async () => {
    attempts += 1;
    throw Object.assign(new Error('unique violation'), { code: '23505' });
  }, { maxAttempts: 4, baseDelayMs: 0, sleep: async () => {} }), /unique violation/);
  assert.equal(attempts, 1);
});

test('Serializable transaction helper stops after the configured bounded attempt count', async () => {
  let attempts = 0;
  await assert.rejects(() => withRetryableTransaction(async () => {
    attempts += 1;
    throw Object.assign(new Error('deadlock'), { code: '40P01' });
  }, { maxAttempts: 2, baseDelayMs: 0, sleep: async () => {} }), /deadlock/);
  assert.equal(attempts, 2);
});
