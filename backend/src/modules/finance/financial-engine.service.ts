import { BadRequestException, ForbiddenException, Injectable } from '@nestjs/common';
import { PoolClient } from 'pg';
import { DatabaseService } from '../../common/database.service';

// eslint-disable-next-line @typescript-eslint/no-var-requires
const sharedEngine = require('../../../../shared/financial-engine.mjs');

export interface CommissionUpdateInput {
  newRatePercent: string | null;
  reason: string;
  actorUserId: string;
  requestReference: string;
}

@Injectable()
export class FinancialEngineService {
  constructor(private readonly db: DatabaseService) {}

  calculateDelivery(params: {
    foodAmountF: string;
    deliveryFeeD: string;
    deliveryFeePaidBy: 'CUSTOMER' | 'RESTAURANT';
    commissionRatePercent: string | null;
    walletBalanceBeforeP: string;
    lowBalanceThreshold: string | null;
  }) {
    return sharedEngine.calculateDeliveryFinancials(params);
  }

  assertOrderTransition(fromStatus: string, toStatus: string): void {
    try {
      sharedEngine.assertValidTransition(fromStatus, toStatus);
    } catch (e: any) {
      throw new BadRequestException(e.message);
    }
  }

  assertActorOrderTransition(roles: string[], fromStatus: string, toStatus: string): void {
    try {
      sharedEngine.assertActorCanTransition({ roles, fromStatus, toStatus });
    } catch (e: any) {
      throw new ForbiddenException(e.message);
    }
  }

  async updateCommissionRate(input: CommissionUpdateInput) {
    if (!input.reason || input.reason.trim().length < 4) {
      throw new BadRequestException('سبب تعديل نسبة العمولة إلزامي.');
    }
    if (input.newRatePercent !== null) {
      const num = Number(input.newRatePercent);
      if (Number.isNaN(num) || num < 0 || num > 100) {
        throw new BadRequestException('نسبة العمولة يجب أن تكون بين 0 و 100.');
      }
    }

    return this.db.withSerializableTx(async (client: PoolClient) => {
      const currentRes = await client.query<{ commission_rate_percent: string | null }>(
        'SELECT commission_rate_percent FROM commission_settings WHERE id = 1 FOR UPDATE',
      );
      const prevRate = currentRes.rows[0]?.commission_rate_percent ?? null;

      await client.query(
        `UPDATE commission_settings
            SET commission_rate_percent = $1,
                updated_by_user_id = $2,
                updated_at = NOW()
          WHERE id = 1`,
        [input.newRatePercent, input.actorUserId],
      );

      await client.query(
        `INSERT INTO commission_history (previous_rate_percent, new_rate_percent, changed_by_user_id, reason)
         VALUES ($1, $2, $3, $4)`,
        [prevRate, input.newRatePercent, input.actorUserId, input.reason.trim()],
      );

      await client.query(
        `INSERT INTO audit_logs (actor_user_id, action_type, entity_type, entity_id, previous_value, new_value, reason, request_reference)
         VALUES ($1, 'COMMISSION_RATE_UPDATED', 'commission_settings', '1', $2, $3, $4, $5)`,
        [
          input.actorUserId,
          prevRate === null ? 'NULL' : String(prevRate),
          input.newRatePercent === null ? 'NULL' : String(input.newRatePercent),
          input.reason.trim(),
          input.requestReference,
        ],
      );

      return {
        previousRatePercent: prevRate,
        newRatePercent: input.newRatePercent,
      };
    });
  }

  async reviewTopupRequest(params: {
    topupRequestId: string;
    approve: boolean;
    reason: string;
    adminUserId: string;
    requestReference: string;
  }) {
    if (!params.reason || params.reason.trim().length < 3) {
      throw new BadRequestException('يجب إدخال سبب واضح لقرار الشحن.');
    }

    return this.db.withSerializableTx(async (client) => {
      const reqRes = await client.query<{
        id: string;
        driver_id: string;
        amount: string;
        status: string;
      }>('SELECT id, driver_id, amount, status FROM topup_requests WHERE id = $1 FOR UPDATE', [
        params.topupRequestId,
      ]);
      const topup = reqRes.rows[0];
      if (!topup) throw new BadRequestException('طلب الشحن غير موجود.');
      if (topup.status !== 'PENDING') throw new BadRequestException('تمت مراجعة طلب الشحن مسبقاً.');

      const nextStatus = params.approve ? 'APPROVED' : 'REJECTED';
      await client.query(
        `UPDATE topup_requests
            SET status = $1, reviewed_by_user_id = $2, review_reason = $3, reviewed_at = NOW()
          WHERE id = $4`,
        [nextStatus, params.adminUserId, params.reason.trim(), topup.id],
      );

      let balanceAfter: string | null = null;
      if (params.approve) {
        const walletRes = await client.query<{ prepaid_balance_p: string }>(
          'SELECT prepaid_balance_p FROM driver_wallets WHERE driver_id = $1 FOR UPDATE',
          [topup.driver_id],
        );
        const before = walletRes.rows[0]?.prepaid_balance_p ?? '0.00';
        const after = sharedEngine.fromMinorUnits(
          sharedEngine.toMinorUnits(before) + sharedEngine.toMinorUnits(topup.amount),
        );
        balanceAfter = after;

        await client.query(
          `UPDATE driver_wallets
              SET prepaid_balance_p = $1, updated_at = NOW()
            WHERE driver_id = $2`,
          [after, topup.driver_id],
        );

        await client.query(
          `INSERT INTO wallet_transactions (driver_id, order_id, tx_type, amount, balance_before, balance_after, reason)
           VALUES ($1, NULL, 'TOPUP_CREDIT', $2, $3, $4, $5)`,
          [topup.driver_id, topup.amount, before, after, params.reason.trim()],
        );

        await client.query(
          `INSERT INTO financial_ledger (driver_id, entry_type, amount, balance_before, balance_after, actor_user_id, reason, status)
           VALUES ($1, 'TOPUP_APPROVED', $2, $3, $4, $5, $6, 'POSTED')`,
          [topup.driver_id, topup.amount, before, after, params.adminUserId, params.reason.trim()],
        );
      }

      await client.query(
        `INSERT INTO audit_logs (actor_user_id, action_type, entity_type, entity_id, previous_value, new_value, reason, request_reference)
         VALUES ($1, $2, 'topup_requests', $3, 'PENDING', $4, $5, $6)`,
        [
          params.adminUserId,
          params.approve ? 'TOPUP_APPROVED' : 'TOPUP_REJECTED',
          topup.id,
          nextStatus,
          params.reason.trim(),
          params.requestReference,
        ],
      );

      return { id: topup.id, status: nextStatus, balanceAfter };
    });
  }

  async recordRestaurantSettlement(params: {
    restaurantId: string;
    driverId: string;
    receivableIds: string[];
    referenceNumber: string;
    notes: string;
    adminUserId: string;
    requestReference: string;
  }) {
    if (!params.referenceNumber?.trim() || !params.notes?.trim()) {
      throw new BadRequestException('رقم المرجع والملاحظات إلزاميان لتوثيق التسوية.');
    }
    if (!params.receivableIds || params.receivableIds.length === 0) {
      throw new BadRequestException('يجب اختيار ذمة مالية واحدة على الأقل.');
    }

    return this.db.withSerializableTx(async (client) => {
      const recRes = await client.query<{
        id: string;
        amount_d: string;
        status: string;
        restaurant_id: string;
        driver_id: string;
      }>(
        `SELECT id, amount_d, status, restaurant_id, driver_id
           FROM driver_receivables
          WHERE id = ANY($1::uuid[]) FOR UPDATE`,
        [params.receivableIds],
      );

      if (recRes.rows.length !== params.receivableIds.length) {
        throw new BadRequestException('بعض سجلات الذمم غير موجودة.');
      }

      let totalCents = 0n;
      for (const r of recRes.rows) {
        if (r.status !== 'UNPAID') {
          throw new BadRequestException(`الذمة ${r.id} مسددة مسبقاً.`);
        }
        if (r.restaurant_id !== params.restaurantId || r.driver_id !== params.driverId) {
          throw new BadRequestException('عدم تطابق المطعم أو السائق في الذمم المحددة.');
        }
        totalCents += sharedEngine.toMinorUnits(r.amount_d);
      }

      const totalPaid = sharedEngine.fromMinorUnits(totalCents);
      const settlementRes = await client.query<{ id: string }>(
        `INSERT INTO restaurant_settlements (restaurant_id, driver_id, amount_paid, reference_number, notes, recorded_by_user_id)
         VALUES ($1, $2, $3, $4, $5, $6) RETURNING id`,
        [
          params.restaurantId,
          params.driverId,
          totalPaid,
          params.referenceNumber.trim(),
          params.notes.trim(),
          params.adminUserId,
        ],
      );
      const settlementId = settlementRes.rows[0].id;

      await client.query(
        `UPDATE driver_receivables
            SET status = 'PAID', settlement_id = $1, settled_at = NOW()
          WHERE id = ANY($2::uuid[])`,
        [settlementId, params.receivableIds],
      );

      await client.query(
        `INSERT INTO financial_ledger (driver_id, restaurant_id, entry_type, amount, actor_user_id, reason, status)
         VALUES ($1, $2, 'RESTAURANT_SETTLEMENT', $3, $4, $5, 'POSTED')`,
        [
          params.driverId,
          params.restaurantId,
          totalPaid,
          params.adminUserId,
          `تسوية موثقة (${params.referenceNumber}): ${params.notes}`,
        ],
      );

      await client.query(
        `INSERT INTO audit_logs (actor_user_id, action_type, entity_type, entity_id, previous_value, new_value, reason, request_reference)
         VALUES ($1, 'RESTAURANT_SETTLEMENT_RECORDED', 'restaurant_settlements', $2, 'UNPAID', 'PAID', $3, $4)`,
        [params.adminUserId, settlementId, params.notes.trim(), params.requestReference],
      );

      return { settlementId, amountPaid: totalPaid, settledCount: recRes.rows.length };
    });
  }

  async postLedgerReversal(params: {
    originalLedgerId: string;
    reason: string;
    adminUserId: string;
    requestReference: string;
  }) {
    if (!params.reason || params.reason.trim().length < 4) {
      throw new BadRequestException('سبب القيد العكسي إلزامي.');
    }

    return this.db.withSerializableTx(async (client) => {
      const origRes = await client.query<{
        id: string;
        order_id: string | null;
        driver_id: string | null;
        restaurant_id: string | null;
        entry_type: string;
        amount: string;
        status: string;
        reversal_of_ledger_id: string | null;
      }>(
        `SELECT id, order_id, driver_id, restaurant_id, entry_type, amount,
                status, reversal_of_ledger_id
           FROM financial_ledger
          WHERE id = $1
          FOR UPDATE`,
        [params.originalLedgerId],
      );
      const orig = origRes.rows[0];
      if (!orig) throw new BadRequestException('سجل الدفتر الأصلي غير موجود.');
      if (orig.status === 'REVERSAL' || orig.reversal_of_ledger_id !== null) {
        throw new BadRequestException('لا يمكن إنشاء قيد عكسي لقيد عكسي.');
      }

      const existingReversal = await client.query<{ id: string }>(
        `SELECT id
           FROM financial_ledger
          WHERE reversal_of_ledger_id = $1
          LIMIT 1`,
        [orig.id],
      );
      if (existingReversal.rows[0]) {
        throw new BadRequestException('تم عكس هذا القيد مسبقاً.');
      }

      const negated = sharedEngine.fromMinorUnits(-sharedEngine.toMinorUnits(orig.amount));
      const revRes = await client.query<{ id: string }>(
        `INSERT INTO financial_ledger (order_id, driver_id, restaurant_id, entry_type, amount, actor_user_id, reason, status, reversal_of_ledger_id)
         VALUES ($1, $2, $3, $4, $5, $6, $7, 'REVERSAL', $8) RETURNING id`,
        [
          orig.order_id,
          orig.driver_id,
          orig.restaurant_id,
          `REVERSAL_${orig.entry_type}`,
          negated,
          params.adminUserId,
          params.reason.trim(),
          orig.id,
        ],
      );

      await client.query(
        `INSERT INTO audit_logs (actor_user_id, action_type, entity_type, entity_id, previous_value, new_value, reason, request_reference)
         VALUES ($1, 'LEDGER_REVERSAL_POSTED', 'financial_ledger', $2, $3, $4, $5, $6)`,
        [params.adminUserId, revRes.rows[0].id, orig.id, negated, params.reason.trim(), params.requestReference],
      );

      return { reversalId: revRes.rows[0].id, reversedLedgerId: orig.id, amount: negated };
    });
  }
}
