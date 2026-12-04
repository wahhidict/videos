import {
  BadRequestException,
  ForbiddenException,
  HttpException,
  HttpStatus,
  Injectable,
  InternalServerErrorException,
  Logger,
  UnauthorizedException,
} from '@nestjs/common';
import * as argon2 from 'argon2';
import * as crypto from 'crypto';
import * as jwt from 'jsonwebtoken';
import { DatabaseService } from '../../common/database.service';
import { UserRole } from '../../common/guards/jwt-rbac.guard';
import { EnvDrivenOtpAdapter } from '../integrations/adapters';

interface RateBucket {
  failures: number;
  lockedUntilMs: number;
  lastFailureAtMs: number;
}

@Injectable()
export class AuthService {
  private readonly logger = new Logger(AuthService.name);
  private readonly loginLimiter = new Map<string, RateBucket>();

  constructor(
    private readonly db: DatabaseService,
    private readonly otpAdapter: EnvDrivenOtpAdapter,
  ) {}

  private checkRateLimit(key: string): void {
    const now = Date.now();
    const entry = this.loginLimiter.get(key);
    if (!entry) return;

    if (entry.lockedUntilMs > now) {
      throw new HttpException(
        'تم تجاوز عدد محاولات الدخول المسموحة. حاول لاحقاً.',
        HttpStatus.TOO_MANY_REQUESTS,
      );
    }

    // Expired lockouts start a fresh window instead of immediately relocking
    // the account on its next failed attempt.
    if (
      (entry.lockedUntilMs > 0 && entry.lockedUntilMs <= now) ||
      now - entry.lastFailureAtMs > 15 * 60 * 1000
    ) {
      this.loginLimiter.delete(key);
    }
  }

  private recordFailure(key: string): void {
    const now = Date.now();
    const existing = this.loginLimiter.get(key);
    const activeWindow =
      existing && now - existing.lastFailureAtMs <= 15 * 60 * 1000
        ? existing
        : { failures: 0, lockedUntilMs: 0, lastFailureAtMs: now };
    const nextFailures = activeWindow.failures + 1;
    const lockedUntilMs = nextFailures >= 5 ? now + 5 * 60 * 1000 : 0;
    this.loginLimiter.set(key, {
      failures: nextFailures,
      lockedUntilMs,
      lastFailureAtMs: now,
    });

    // Bound the in-memory limiter when many unique addresses are attempted.
    if (this.loginLimiter.size > 5000) {
      for (const [address, bucket] of this.loginLimiter.entries()) {
        if (now - bucket.lastFailureAtMs > 15 * 60 * 1000) {
          this.loginLimiter.delete(address);
        }
      }
    }
  }

  private clearFailure(key: string): void {
    this.loginLimiter.delete(key);
  }

  private getSecrets() {
    const accessSecret = process.env.JWT_ACCESS_SECRET;
    const refreshSecret = process.env.JWT_REFRESH_SECRET;
    if (!accessSecret || !refreshSecret) {
      throw new InternalServerErrorException('إعدادات المصادقة غير مكتملة على الخادم.');
    }
    return { accessSecret, refreshSecret };
  }

  async bootstrapSuperAdmin(input: {
    fullName: string;
    email: string;
    phone: string;
    password: string;
    bootstrapSecret?: string;
  }) {
    const expectedSecret = process.env.BOOTSTRAP_ADMIN_SECRET ?? '';
    const suppliedSecret = input.bootstrapSecret ?? '';
    const expectedBytes = Buffer.from(expectedSecret, 'utf8');
    const suppliedBytes = Buffer.from(suppliedSecret, 'utf8');
    if (
      expectedBytes.length < 32 ||
      expectedBytes.length !== suppliedBytes.length ||
      !crypto.timingSafeEqual(expectedBytes, suppliedBytes)
    ) {
      throw new ForbiddenException('طلب التهيئة الأولية غير مصرح به.');
    }

    if (!input.password || input.password.length < 8) {
      throw new BadRequestException('كلمة المرور يجب أن تكون 8 أحرف على الأقل.');
    }
    return this.db.withSerializableTx(async (client) => {
      const countRes = await client.query<{ cnt: string }>('SELECT COUNT(*)::text AS cnt FROM users');
      if (Number(countRes.rows[0].cnt) > 0) {
        throw new ForbiddenException('تمت تهيئة النظام مسبقاً؛ إنشاء SUPER_ADMIN العام مغلق.');
      }

      const passwordHash = await argon2.hash(input.password, { type: argon2.argon2id });
      const userRes = await client.query<{ id: string }>(
        `INSERT INTO users (full_name, email, phone, password_hash, is_active, is_verified)
         VALUES ($1, LOWER($2), $3, $4, TRUE, TRUE) RETURNING id`,
        [input.fullName.trim(), input.email.trim(), input.phone.trim(), passwordHash],
      );
      const userId = userRes.rows[0].id;

      await client.query(
        `INSERT INTO user_roles (user_id, role_id)
         SELECT $1, id FROM roles WHERE code = 'SUPER_ADMIN'`,
        [userId],
      );

      await client.query(
        `INSERT INTO audit_logs (actor_user_id, action_type, entity_type, entity_id, previous_value, new_value, reason, request_reference)
         VALUES ($1, 'SUPER_ADMIN_BOOTSTRAPPED', 'users', $2, NULL, 'SUPER_ADMIN', 'Initial production bootstrap', 'bootstrap')`,
        [userId, userId],
      );

      return this.issueTokensTx(client, userId, input.email.toLowerCase(), ['SUPER_ADMIN']);
    });
  }

  async registerPublicUser(input: {
    fullName: string;
    email: string;
    phone: string;
    password: string;
    role: 'CUSTOMER' | 'DRIVER' | 'RESTAURANT_OWNER';
  }) {
    if (!['CUSTOMER', 'DRIVER', 'RESTAURANT_OWNER'].includes(input.role)) {
      throw new ForbiddenException('لا يُسمح بالتسجيل العام لأدوار الإدارة أو الموظفين.');
    }
    if (!input.password || input.password.length < 8) {
      throw new BadRequestException('كلمة المرور يجب أن تكون 8 أحرف على الأقل.');
    }

    const passwordHash = await argon2.hash(input.password, { type: argon2.argon2id });

    return this.db.withSerializableTx(async (client) => {
      const userRes = await client.query<{ id: string }>(
        `INSERT INTO users (full_name, email, phone, password_hash, is_active, is_verified)
         VALUES ($1, LOWER($2), $3, $4, TRUE, FALSE) RETURNING id`,
        [input.fullName.trim(), input.email.trim(), input.phone.trim(), passwordHash],
      );
      const userId = userRes.rows[0].id;

      await client.query(
        `INSERT INTO user_roles (user_id, role_id)
         SELECT $1, id FROM roles WHERE code = $2`,
        [userId, input.role],
      );

      if (input.role === 'CUSTOMER') {
        await client.query('INSERT INTO customer_profiles (user_id) VALUES ($1)', [userId]);
      } else if (input.role === 'DRIVER') {
        await client.query(
          `INSERT INTO driver_profiles (user_id, national_id_hash, is_online, is_available_for_dispatch)
           VALUES ($1, 'PENDING_VERIFICATION', FALSE, TRUE)`,
          [userId],
        );
        await client.query('INSERT INTO driver_wallets (driver_id, prepaid_balance_p) VALUES ($1, 0.00)', [
          userId,
        ]);
      }

      return this.issueTokensTx(client, userId, input.email.toLowerCase(), [input.role]);
    });
  }

  async login(input: { email: string; password: string }) {
    const key = input.email.trim().toLowerCase();
    this.checkRateLimit(key);

    const userRes = await this.db.query<{
      id: string;
      email: string;
      password_hash: string;
      is_active: boolean;
      roles: UserRole[] | null;
    }>(
      `SELECT u.id, u.email, u.password_hash, u.is_active,
              ARRAY_AGG(r.code) FILTER (WHERE r.code IS NOT NULL) AS roles
         FROM users u
         LEFT JOIN user_roles ur ON ur.user_id = u.id
         LEFT JOIN roles r ON r.id = ur.role_id
        WHERE LOWER(u.email) = LOWER($1)
        GROUP BY u.id`,
      [key],
    );

    const user = userRes.rows[0];
    if (!user || !(await argon2.verify(user.password_hash, input.password))) {
      this.recordFailure(key);
      throw new UnauthorizedException('بيانات الدخول غير صحيحة.');
    }
    if (!user.is_active) {
      throw new ForbiddenException('الحساب موقوف إدارياً.');
    }

    this.clearFailure(key);
    const roles: UserRole[] = user.roles ?? [];

    return this.db.withSerializableTx((client) =>
      this.issueTokensTx(client, user.id, user.email, roles),
    );
  }

  async refreshToken(refreshToken: string) {
    const { refreshSecret } = this.getSecrets();
    let payload: { sub: string; jti: string };
    try {
      payload = jwt.verify(refreshToken, refreshSecret) as { sub: string; jti: string };
    } catch {
      this.logger.warn('refresh_rejected reason=jwt_invalid_or_expired');
      throw new UnauthorizedException('رمز التحديث غير صالح أو منتهٍ.');
    }

    const tokenHash = crypto.createHash('sha256').update(refreshToken).digest('hex');

    return this.db.withSerializableTx(async (client) => {
      const sessRes = await client.query<{
        id: string;
        user_id: string;
        revoked_at: Date | null;
        expires_at: Date;
      }>(
        'SELECT id, user_id, revoked_at, expires_at FROM refresh_sessions WHERE token_hash = $1 FOR UPDATE',
        [tokenHash],
      );
      const sess = sessRes.rows[0];
      if (!sess) {
        this.logger.warn('refresh_rejected reason=session_not_found');
        throw new UnauthorizedException('جلسة التحديث غير موجودة.');
      }
      if (sess.expires_at.getTime() <= Date.now()) {
        this.logger.warn('refresh_rejected reason=session_expired');
        throw new UnauthorizedException('انتهت صلاحية جلسة التحديث.');
      }
      if (sess.revoked_at) {
        this.logger.warn('refresh_rejected reason=session_already_rotated_or_revoked');
        throw new UnauthorizedException('جلسة التحديث ملغاة أو استُخدمت سابقاً.');
      }

      await client.query('UPDATE refresh_sessions SET revoked_at = NOW() WHERE id = $1', [sess.id]);

      const userRes = await client.query<{ email: string; roles: UserRole[] }>(
        `SELECT u.email, ARRAY_AGG(r.code) AS roles
           FROM users u
           JOIN user_roles ur ON ur.user_id = u.id
           JOIN roles r ON r.id = ur.role_id
          WHERE u.id = $1 AND u.is_active = TRUE
          GROUP BY u.id`,
        [sess.user_id],
      );
      const user = userRes.rows[0];
      if (!user) {
        this.logger.warn('refresh_rejected reason=user_missing_or_inactive');
        throw new UnauthorizedException('المستخدم غير نشط.');
      }

      return this.issueTokensTx(client, sess.user_id, user.email, user.roles);
    });
  }

  async requestPasswordReset(phone: string) {
    const code = String(crypto.randomInt(100000, 999999));
    // Always fails explicitly with 503 INTEGRATION_NOT_CONFIGURED if OTP provider isn't configured
    return this.otpAdapter.sendVerificationCode(phone, code);
  }

  private async issueTokensTx(
    client: { query: (sql: string, params?: unknown[]) => Promise<any> },
    userId: string,
    email: string,
    roles: UserRole[],
  ) {
    const { accessSecret, refreshSecret } = this.getSecrets();
    const accessToken = jwt.sign({ sub: userId, email, roles }, accessSecret, { expiresIn: '15m' });
    const jti = crypto.randomUUID();
    const refreshToken = jwt.sign({ sub: userId, jti }, refreshSecret, { expiresIn: '14d' });
    const tokenHash = crypto.createHash('sha256').update(refreshToken).digest('hex');

    await client.query(
      `INSERT INTO refresh_sessions (user_id, token_hash, expires_at)
       VALUES ($1, $2, NOW() + INTERVAL '14 days')`,
      [userId, tokenHash],
    );

    return {
      accessToken,
      refreshToken,
      userId,
      email,
      roles,
    };
  }
}
