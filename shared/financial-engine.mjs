/**
 * WASEL (واصل) — Authoritative Shared Financial & State-Machine Engine
 * Uses integer minor units (piastres/halalas = 100x) to guarantee exact Decimal arithmetic with zero floating-point drift.
 */

export const OrderStatus = Object.freeze({
  PENDING: 'PENDING',
  ACCEPTED: 'ACCEPTED',
  REJECTED: 'REJECTED',
  PREPARING: 'PREPARING',
  READY: 'READY',
  DRIVER_ASSIGNED: 'DRIVER_ASSIGNED',
  DRIVER_ACCEPTED: 'DRIVER_ACCEPTED',
  PICKED_UP: 'PICKED_UP',
  ON_THE_WAY: 'ON_THE_WAY',
  DELIVERED: 'DELIVERED',
  CANCELLED: 'CANCELLED',
});

const ALLOWED_TRANSITIONS = Object.freeze({
  [OrderStatus.PENDING]: [OrderStatus.ACCEPTED, OrderStatus.REJECTED, OrderStatus.CANCELLED],
  [OrderStatus.ACCEPTED]: [OrderStatus.PREPARING, OrderStatus.CANCELLED],
  [OrderStatus.PREPARING]: [OrderStatus.READY, OrderStatus.CANCELLED],
  [OrderStatus.READY]: [OrderStatus.DRIVER_ASSIGNED, OrderStatus.CANCELLED],
  [OrderStatus.DRIVER_ASSIGNED]: [OrderStatus.DRIVER_ACCEPTED, OrderStatus.READY, OrderStatus.CANCELLED],
  [OrderStatus.DRIVER_ACCEPTED]: [OrderStatus.PICKED_UP, OrderStatus.READY, OrderStatus.CANCELLED],
  [OrderStatus.PICKED_UP]: [OrderStatus.ON_THE_WAY],
  [OrderStatus.ON_THE_WAY]: [OrderStatus.DELIVERED],
  [OrderStatus.REJECTED]: [],
  [OrderStatus.DELIVERED]: [],
  [OrderStatus.CANCELLED]: [],
});

export function assertValidTransition(fromStatus, toStatus) {
  const allowed = ALLOWED_TRANSITIONS[fromStatus] || [];
  if (!allowed.includes(toStatus)) {
    throw new Error(`Invalid order status transition from ${fromStatus} to ${toStatus}`);
  }
}

/**
 * Enforces which actor may request a status transition.
 * DELIVERED and DRIVER_ASSIGNED are intentionally excluded from the generic
 * path: delivery completion must pass through financial settlement, and
 * driver assignment must pass through the dedicated assignment operation.
 */
export function assertActorCanTransition({ roles, fromStatus, toStatus }) {
  const actorRoles = Array.isArray(roles) ? roles : [];
  let allowed = [];

  if (actorRoles.includes('SUPER_ADMIN') || actorRoles.includes('ADMIN')) {
    const driverControlledStates = [
      OrderStatus.DRIVER_ASSIGNED,
      OrderStatus.DRIVER_ACCEPTED,
      OrderStatus.PICKED_UP,
      OrderStatus.ON_THE_WAY,
    ];
    allowed = driverControlledStates.includes(fromStatus)
      ? [OrderStatus.CANCELLED]
      : (ALLOWED_TRANSITIONS[fromStatus] || []).filter(
          (status) =>
            status !== OrderStatus.DELIVERED &&
            status !== OrderStatus.DRIVER_ASSIGNED &&
            status !== OrderStatus.DRIVER_ACCEPTED,
        );
  } else if (actorRoles.includes('CUSTOMER')) {
    allowed = ['PENDING', 'ACCEPTED'].includes(fromStatus) ? [OrderStatus.CANCELLED] : [];
  } else if (actorRoles.includes('RESTAURANT_OWNER') || actorRoles.includes('RESTAURANT_STAFF')) {
    const restaurantTransitions = {
      PENDING: [OrderStatus.ACCEPTED, OrderStatus.REJECTED],
      ACCEPTED: [OrderStatus.PREPARING],
      PREPARING: [OrderStatus.READY],
    };
    allowed = restaurantTransitions[fromStatus] || [];
  } else if (actorRoles.includes('DRIVER')) {
    const driverTransitions = {
      DRIVER_ASSIGNED: [OrderStatus.DRIVER_ACCEPTED],
      DRIVER_ACCEPTED: [OrderStatus.PICKED_UP],
      PICKED_UP: [OrderStatus.ON_THE_WAY],
    };
    allowed = driverTransitions[fromStatus] || [];
  }

  if (!allowed.includes(toStatus)) {
    throw new Error('هذا الدور غير مخوّل لتنفيذ انتقال حالة الطلب المطلوب.');
  }
  return true;
}

export function toMinorUnits(decimalString) {
  const str = String(decimalString ?? '0').trim();
  if (!/^-?\d+(\.\d{1,2})?$/.test(str)) {
    throw new Error(`Invalid monetary format: ${str}`);
  }
  const neg = str.startsWith('-');
  const unsigned = neg ? str.slice(1) : str;
  const [whole, frac = ''] = unsigned.split('.');
  const cents = BigInt(whole) * 100n + BigInt(frac.padEnd(2, '0'));
  return neg ? -cents : cents;
}

export function fromMinorUnits(cents) {
  const neg = cents < 0n;
  const abs = neg ? -cents : cents;
  const whole = abs / 100n;
  const frac = (abs % 100n).toString().padStart(2, '0');
  return `${neg ? '-' : ''}${whole}.${frac}`;
}

/**
 * Exact WASEL Commission & Delivery Completion Calculator
 * - Zero commission on Food (F).
 * - Commission C = round_half_up(D * rate / 100), deducted strictly from prepaid wallet P.
 * - Case A (CUSTOMER pays D): cash_collected_from_customer = F + D; driver_receivable = 0.00.
 * - Case B (RESTAURANT pays D): cash_collected_from_customer = F; driver_receivable = D.
 * - If commissionRatePercent is null/undefined, C = 0.00 (no invented default rate).
 */
export function calculateDeliveryFinancials({
  foodAmountF,
  deliveryFeeD,
  deliveryFeePaidBy,
  commissionRatePercent,
  walletBalanceBeforeP,
  lowBalanceThreshold = null,
}) {
  const fCents = toMinorUnits(foodAmountF);
  const dCents = toMinorUnits(deliveryFeeD);
  const pBeforeCents = toMinorUnits(walletBalanceBeforeP);
  const thresholdCents = lowBalanceThreshold === null || lowBalanceThreshold === undefined || String(lowBalanceThreshold).trim() === ''
    ? null
    : toMinorUnits(lowBalanceThreshold);

  if (fCents < 0n || dCents < 0n) {
    throw new Error('Food amount and delivery fee cannot be negative');
  }

  const commissionConfigured =
    commissionRatePercent !== null &&
    commissionRatePercent !== undefined &&
    String(commissionRatePercent).trim() !== '';

  let cCents = 0n;
  if (commissionConfigured) {
    const rateBps = toMinorUnits(commissionRatePercent); // e.g. 15.00% -> 1500
    if (rateBps < 0n || rateBps > 10000n) {
      throw new Error('Commission rate must be between 0 and 100');
    }
    // (dCents * rateBps) / 10000 with half-up rounding
    const numerator = dCents * rateBps;
    cCents = (numerator + 5000n) / 10000n;
  }

  const pAfterCents = pBeforeCents - cCents;
  const cashCollectedCents = deliveryFeePaidBy === 'CUSTOMER' ? fCents + dCents : fCents;
  const receivableCents = deliveryFeePaidBy === 'RESTAURANT' ? dCents : 0n;

  return {
    foodAmountF: fromMinorUnits(fCents),
    deliveryFeeD: fromMinorUnits(dCents),
    commissionConfigured,
    commissionAmountC: fromMinorUnits(cCents),
    walletBalanceBeforeP: fromMinorUnits(pBeforeCents),
    walletBalanceAfterP: fromMinorUnits(pAfterCents),
    cashCollectedFromCustomer: fromMinorUnits(cashCollectedCents),
    driverReceivableFromRestaurant: fromMinorUnits(receivableCents),
    lowBalanceWarningConfigured: thresholdCents !== null,
    lowBalanceWarning: thresholdCents !== null && pAfterCents <= thresholdCents,
    driverAutoBanned: false, // Low balance NEVER auto-bans driver
  };
}
