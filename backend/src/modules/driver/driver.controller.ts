import { BadRequestException, Body, Controller, ForbiddenException, Get, NotFoundException, Post, Patch, Req } from '@nestjs/common';
import { IsBoolean, IsIn, IsNotEmpty, IsNumber, IsOptional, IsString, Max, Min } from 'class-validator';
import { DatabaseService } from '../../common/database.service';
import { AuthenticatedPrincipal, Roles } from '../../common/guards/jwt-rbac.guard';

class DriverOnlineDto {
  @IsBoolean() isOnline!: boolean;
}

class DriverLocationDto {
  @IsNumber() @Min(-90) @Max(90) lat!: number;
  @IsNumber() @Min(-180) @Max(180) lng!: number;
  @IsNumber() @Min(0) @Max(100) accuracyMeters!: number;
}

class SubmitTopupDto {
  @IsNumber() @Min(0.01) amount!: number;
  @IsIn(['CASH_AT_OFFICE', 'BANK_OR_TRANSFER']) method!: 'CASH_AT_OFFICE' | 'BANK_OR_TRANSFER';
  @IsString() @IsNotEmpty() proofReference!: string;
  @IsOptional() @IsString() proofFileUrl?: string;
}

@Roles('DRIVER')
@Controller('driver')
export class DriverController {
  constructor(private readonly db: DatabaseService) {}

  @Get('wallet')
  async getWallet(@Req() req: { user: AuthenticatedPrincipal }) {
    const walletRes = await this.db.query(
      'SELECT * FROM driver_wallets WHERE driver_id = $1',
      [req.user.userId],
    );
    const txRes = await this.db.query(
      'SELECT * FROM wallet_transactions WHERE driver_id = $1 ORDER BY created_at DESC LIMIT 50',
      [req.user.userId],
    );
    const recRes = await this.db.query(
      'SELECT * FROM driver_receivables WHERE driver_id = $1 ORDER BY created_at DESC LIMIT 50',
      [req.user.userId],
    );
    const topupRes = await this.db.query(
      'SELECT id, amount, method, status, review_reason, created_at, reviewed_at FROM topup_requests WHERE driver_id = $1 ORDER BY created_at DESC LIMIT 50',
      [req.user.userId],
    );
    const profileRes = await this.db.query(
      `SELECT d.is_online, d.is_available_for_dispatch, d.zone_id,
              z.name_ar AS zone_name_ar, u.is_verified, u.is_active
         FROM driver_profiles d
         JOIN users u ON u.id = d.user_id
         LEFT JOIN service_zones z ON z.id = d.zone_id
        WHERE d.user_id = $1`,
      [req.user.userId],
    );
    return {
      wallet: walletRes.rows[0] || null,
      profile: profileRes.rows[0] || null,
      transactions: txRes.rows,
      receivables: recRes.rows,
      topupRequests: topupRes.rows,
    };
  }

  @Patch('online-status')
  async setOnlineStatus(@Req() req: { user: AuthenticatedPrincipal }, @Body() body: DriverOnlineDto) {
    // Low wallet balance NEVER auto-bans or blocks driver online toggle.
    // Going online requires a verified active account and an active assigned service zone.
    if (body.isOnline) {
      const eligibility = await this.db.query<{
        is_active: boolean;
        is_verified: boolean;
        zone_id: string | null;
        zone_is_active: boolean | null;
      }>(
        `SELECT u.is_active, u.is_verified, d.zone_id, z.is_active AS zone_is_active
           FROM driver_profiles d
           JOIN users u ON u.id = d.user_id
           LEFT JOIN service_zones z ON z.id = d.zone_id
          WHERE d.user_id = $1`,
        [req.user.userId],
      );
      const driver = eligibility.rows[0];
      if (!driver) throw new NotFoundException('ملف السائق غير موجود.');
      if (!driver.is_active || !driver.is_verified) {
        throw new ForbiddenException('لا يمكن الاتصال قبل تفعيل الحساب واعتماد بيانات السائق من الإدارة.');
      }
      if (!driver.zone_id || driver.zone_is_active !== true) {
        throw new ForbiddenException('لا يمكن الاتصال قبل تعيين منطقة خدمة نشطة للسائق.');
      }
    }

    const res = await this.db.query(
      `UPDATE driver_profiles
          SET is_online = $1,
              is_available_for_dispatch = CASE
                WHEN $1 THEN NOT EXISTS (
                  SELECT 1
                    FROM orders o
                   WHERE o.driver_id = driver_profiles.user_id
                     AND o.status IN ('DRIVER_ASSIGNED', 'DRIVER_ACCEPTED', 'PICKED_UP', 'ON_THE_WAY')
                )
                ELSE FALSE
              END
        WHERE user_id = $2
        RETURNING user_id, is_online, is_available_for_dispatch`,
      [body.isOnline, req.user.userId],
    );
    if (!res.rows[0]) throw new NotFoundException('ملف السائق غير موجود.');
    return res.rows[0];
  }

  @Post('location')
  async updateLocation(
    @Req() req: { user: AuthenticatedPrincipal },
    @Body() body: DriverLocationDto,
  ) {
    const profile = await this.db.query<{ is_online: boolean }>(
      'SELECT is_online FROM driver_profiles WHERE user_id = $1',
      [req.user.userId],
    );
    if (!profile.rows[0]?.is_online) {
      throw new ForbiddenException('فعّل حالة الاتصال قبل إرسال موقعك.');
    }
    const activeOrder = await this.db.query<{ active: boolean }>(
      `SELECT EXISTS (
         SELECT 1 FROM orders
          WHERE driver_id = $1
            AND status IN ('DRIVER_ASSIGNED', 'DRIVER_ACCEPTED', 'PICKED_UP', 'ON_THE_WAY')
       ) AS active`,
      [req.user.userId],
    );
    if (!activeOrder.rows[0]?.active) return { accepted: false, tracking: false };
    const result = await this.db.query(
      `INSERT INTO driver_locations (driver_id, location, recorded_at)
       SELECT $1, ST_SetSRID(ST_MakePoint($2, $3), 4326)::geography, NOW()
        WHERE NOT EXISTS (
          SELECT 1 FROM driver_locations
           WHERE driver_id = $1 AND recorded_at > NOW() - INTERVAL '5 seconds'
        )
       RETURNING id, recorded_at`,
      [req.user.userId, body.lng, body.lat],
    );
    if (!result.rows[0]) return { accepted: false, throttled: true };
    return { accepted: true, recordedAt: result.rows[0].recorded_at };
  }

  @Post('topup-requests')
  async submitTopup(@Req() req: { user: AuthenticatedPrincipal }, @Body() body: SubmitTopupDto) {
    if (!body.proofReference.trim()) {
      throw new BadRequestException('رقم المرجع أو إثبات التحويل إلزامي.');
    }
    return this.db.withSerializableTx(async (client) => {
      const topupRes = await client.query<{ id: string }>(
        `INSERT INTO topup_requests (driver_id, amount, method, status)
         VALUES ($1, $2, $3, 'PENDING') RETURNING *`,
        [req.user.userId, body.amount.toFixed(2), body.method],
      );
      const topup = topupRes.rows[0];
      await client.query(
        `INSERT INTO topup_proofs (topup_request_id, proof_reference, proof_file_url)
         VALUES ($1, $2, $3)`,
        [topup.id, body.proofReference.trim(), body.proofFileUrl?.trim() || null],
      );
      return topup;
    });
  }
}
