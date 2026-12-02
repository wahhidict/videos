import test from 'node:test';
import assert from 'node:assert/strict';
import {
  OrderStatus,
  assertValidTransition,
  calculateDeliveryFinancials,
} from '../shared/financial-engine.mjs';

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

  assert.equal(res.commissionAmountC, '0.00');
  assert.equal(res.walletBalanceAfterP, '10000.00');
});

test('Order state machine enforces valid transitions and rejects illegal jumps', () => {
  assertValidTransition(OrderStatus.PENDING, OrderStatus.ACCEPTED);
  assertValidTransition(OrderStatus.READY, OrderStatus.DRIVER_ASSIGNED);
  assert.throws(() => assertValidTransition(OrderStatus.PENDING, OrderStatus.DELIVERED));
  assert.throws(() => assertValidTransition(OrderStatus.DELIVERED, OrderStatus.CANCELLED));
});
