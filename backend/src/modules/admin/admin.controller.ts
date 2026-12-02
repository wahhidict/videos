import { Body, Controller, Get, Headers, Param, Patch, Post, Req } from '@nestjs/common';
import {
  IsArray,
  IsBoolean,
  IsInt,
  IsNotEmpty,
  IsOptional,
  IsString,
  IsUUID,
  Max,
  Min,
} from 'class-validator';
import { DatabaseService } from '../../common/database.service';
import { AuthenticatedPrincipal, Roles } from '../../common/guards/jwt-rbac.guard';
import { FinancialEngineService } from '../finance/financial-engine.service';

class UpdateCommissionDto {
  @IsOptional() @IsString() commissionRatePercent!: string | null;
  @IsString() @IsNotEmpty() reason!: string;
}

class ReviewTopupDto {
  @IsBoolean() approve!: boolean;
  @IsString() @IsNotEmpty() reason!: string;
}

class RecordSettlementDto {
  @IsUUID() restaurantId!: string;
  @IsUUID() driverId!: string;
  @IsArray() @IsUUID('4', { each: true }) receivableIds!: string[];
  @IsString() @IsNotEmpty() referenceNumber!: string;
  @IsString() @IsNotEmpty() notes!: string;
}

class ReversalDto {
  @IsString() @IsNotEmpty() reason!: string;
}

class UpdatePlatformSettingsDto {
  @IsOptional() @IsString() officialCurrencyLabel?: string | null;
  @IsOptional() @IsString() lowBalanceWarningThreshold?: string;
  @IsOptional() @IsInt() @Min(10) @Max(300) driverOfferTimeoutSeconds?: number;
  @IsOptional() @IsString() settlementSchedulePolicy?: string | null;
  @IsOptional() @IsString() cancellationPolicy?: string | null;
}

@Roles('ADMIN', 'SUPER_ADMIN')
@Controller('admin')
export class AdminController {
  constructor(
    private readonly db: DatabaseService,
    private readonly financialEngine: FinancialEngineService,
  ) {}

  @Get('kpis')
  async getKpis() {
    const res = await this.db.query(
      `SELECT
         COUNT(*)::int AS total_orders,
         COUNT(*) FILTER (WHERE status = 'DELIVERED')::int AS delivered_orders,
         COALESCE(SUM(food_amount_f) FILTER (WHERE status = 'DELIVERED'), 0.00)::text AS food_gmv,
         COALESCE(SUM(delivery_fee_d) FILTER (WHERE status = 'DELIVERED'), 0.00)::text AS total_delivery_fees,
         COALESCE(SUM(commission_amount_c) FILTER (WHERE status = 'DELIVERED'), 0.00)::text AS platform_commission_revenue
       FROM orders`,
    );
    const comm = await this.db.query('SELECT commission_rate_percent FROM commission_settings WHERE id = 1');
    return {
      ...res.rows[0],
      commissionRatePercent: comm.rows[0]?.commission_rate_percent ?? null,
    };
  }

  @Patch('commission')
  updateCommission(
    @Req() req: { user: AuthenticatedPrincipal },
    @Headers('x-request-id') reqId: string | undefined,
    @Body() body: UpdateCommissionDto,
  ) {
    return this.financialEngine.updateCommissionRate({
      newRatePercent: body.commissionRatePercent,
      reason: body.reason,
      actorUserId: req.user.userId,
      requestReference: reqId || `adm-${Date.now()}`,
    });
  }

  @Patch('topups/:id/review')
  reviewTopup(
    @Req() req: { user: AuthenticatedPrincipal },
    @Headers('x-request-id') reqId: string | undefined,
    @Param('id') id: string,
    @Body() body: ReviewTopupDto,
  ) {
    return this.financialEngine.reviewTopupRequest({
      topupRequestId: id,
      approve: body.approve,
      reason: body.reason,
      adminUserId: req.user.userId,
      requestReference: reqId || `topup-${Date.now()}`,
    });
  }

  @Post('settlements')
  recordSettlement(
    @Req() req: { user: AuthenticatedPrincipal },
    @Headers('x-request-id') reqId: string | undefined,
    @Body() body: RecordSettlementDto,
  ) {
    return this.financialEngine.recordRestaurantSettlement({
      ...body,
      adminUserId: req.user.userId,
      requestReference: reqId || `settle-${Date.now()}`,
    });
  }

  @Post('ledger/:id/reverse')
  reverseLedger(
    @Req() req: { user: AuthenticatedPrincipal },
    @Headers('x-request-id') reqId: string | undefined,
    @Param('id') ledgerId: string,
    @Body() body: ReversalDto,
  ) {
    return this.financialEngine.postLedgerReversal({
      originalLedgerId: ledgerId,
      reason: body.reason,
      adminUserId: req.user.userId,
      requestReference: reqId || `rev-${Date.now()}`,
    });
  }

  @Get('settings')
  async getSettings() {
    const res = await this.db.query('SELECT * FROM platform_settings WHERE id = 1');
    return res.rows[0];
  }

  @Patch('settings')
  async updateSettings(
    @Req() req: { user: AuthenticatedPrincipal },
    @Body() body: UpdatePlatformSettingsDto,
  ) {
    return this.db.withSerializableTx(async (client) => {
      const res = await client.query(
        `UPDATE platform_settings
            SET official_currency_label = COALESCE($1, official_currency_label),
                low_balance_warning_threshold = COALESCE($2::numeric, low_balance_warning_threshold),
                driver_offer_timeout_seconds = COALESCE($3, driver_offer_timeout_seconds),
                settlement_schedule_policy = COALESCE($4, settlement_schedule_policy),
                cancellation_policy = COALESCE($5, cancellation_policy),
                updated_at = NOW()
          WHERE id = 1
          RETURNING *`,
        [
          body.officialCurrencyLabel ?? null,
          body.lowBalanceWarningThreshold ?? null,
          body.driverOfferTimeoutSeconds ?? null,
          body.settlementSchedulePolicy ?? null,
          body.cancellationPolicy ?? null,
        ],
      );
      await client.query(
        `INSERT INTO audit_logs (actor_user_id, action_type, entity_type, entity_id, previous_value, new_value, reason, request_reference)
         VALUES ($1, 'PLATFORM_SETTINGS_UPDATED', 'platform_settings', '1', NULL, $2, 'تحديث إعدادات المنصة', $3)`,
        [req.user.userId, JSON.stringify(body), `settings-${Date.now()}`],
      );
      return res.rows[0];
    });
  }

  @Get('audit-logs')
  async getAuditLogs() {
    const res = await this.db.query('SELECT * FROM audit_logs ORDER BY created_at DESC LIMIT 100');
    return res.rows;
  }
}
