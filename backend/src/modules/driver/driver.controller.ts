import { BadRequestException, Body, Controller, Get, Post, Patch, Req } from '@nestjs/common';
import { IsBoolean, IsIn, IsNotEmpty, IsNumber, IsOptional, IsString, Min } from 'class-validator';
import { DatabaseService } from '../../common/database.service';
import { AuthenticatedPrincipal, Roles } from '../../common/guards/jwt-rbac.guard';

class DriverOnlineDto {
  @IsBoolean() isOnline!: boolean;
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
    return {
      wallet: walletRes.rows[0] || null,
      transactions: txRes.rows,
      receivables: recRes.rows,
    };
  }

  @Patch('online-status')
  async setOnlineStatus(@Req() req: { user: AuthenticatedPrincipal }, @Body() body: DriverOnlineDto) {
    // Low wallet balance NEVER auto-bans or blocks driver online toggle.
    const res = await this.db.query(
      'UPDATE driver_profiles SET is_online = $1 WHERE user_id = $2 RETURNING user_id, is_online',
      [body.isOnline, req.user.userId],
    );
    return res.rows[0];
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
