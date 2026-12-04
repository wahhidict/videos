import { BadRequestException, Body, Controller, Get, Headers, NotFoundException, Param, Patch, Post, Req } from '@nestjs/common';
import {
  IsArray,
  IsBoolean,
  IsInt,
  IsNotEmpty,
  IsOptional,
  IsString,
  IsIn,
  IsNumber,
  Matches,
  IsUUID,
  Max,
  Min,
} from 'class-validator';
import { DatabaseService } from '../../common/database.service';
import { AuthenticatedPrincipal, Roles } from '../../common/guards/jwt-rbac.guard';
import { FinancialEngineService } from '../finance/financial-engine.service';
import * as argon2 from 'argon2';

class UpdateCommissionDto {
  @IsOptional() @IsString() commissionRatePercent!: string | null;
  @IsString() @IsNotEmpty() reason!: string;
}

class ReviewTopupDto {
  @IsBoolean() approve!: boolean;
  @IsString() @IsNotEmpty() reason!: string;
}

class ReviewDriverVerificationDto {
  @IsBoolean() isVerified!: boolean;
  @IsOptional() @IsUUID() zoneId?: string;
  @IsString() @IsNotEmpty() reason!: string;
}

class ReviewRestaurantApplicationDto {
  @IsIn(['ACTIVE', 'SUSPENDED']) status!: 'ACTIVE' | 'SUSPENDED';
  @IsString() @IsNotEmpty() reason!: string;
}

class CreateServiceZoneDto {
  @IsOptional() @IsString() cityName?: string;
  @IsString() @IsNotEmpty() nameAr!: string;
  @IsNumber() @Min(-90) @Max(90) centerLat!: number;
  @IsNumber() @Min(-180) @Max(180) centerLng!: number;
  @IsString() @Matches(/^\d+(\.\d{1,2})?$/) baseDeliveryFee!: string;
  @IsString() @IsNotEmpty() coveragePolygonGeoJson!: string;
}

class DeleteRestaurantDto {
  @IsString() @IsNotEmpty() password!: string;
  @IsString() @IsNotEmpty() reason!: string;
}

class UpdateRestaurantLocationDto {
  @IsNumber() @Min(-90) @Max(90) lat!: number;
  @IsNumber() @Min(-180) @Max(180) lng!: number;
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
  @IsOptional() @IsString() @Matches(/^\d+(\.\d{1,2})?$/) lowBalanceWarningThreshold?: string | null;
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

  @Patch('restaurants/:id/location')
  async updateRestaurantLocation(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') restaurantId: string,
    @Body() body: UpdateRestaurantLocationDto,
  ) {
    return this.db.withSerializableTx(async (client) => {
      const current = await client.query(
        `SELECT r.id, r.zone_id,
                ST_Y(r.location::geometry) AS lat,
                ST_X(r.location::geometry) AS lng,
                z.city_name, z.name_ar
           FROM restaurants r
           JOIN service_zones z ON z.id = r.zone_id
          WHERE r.id = $1
          FOR UPDATE OF r`,
        [restaurantId],
      );
      const restaurant = current.rows[0];
      if (!restaurant) throw new NotFoundException('المطعم غير موجود.');
      const covered = await client.query(
        `SELECT id FROM service_zones
          WHERE id = $1 AND is_active = TRUE
            AND coverage_polygon IS NOT NULL
            AND ST_Covers(coverage_polygon::geometry,
              ST_SetSRID(ST_MakePoint($2, $3), 4326))`,
        [restaurant.zone_id, body.lng, body.lat],
      );
      if (!covered.rows[0]) {
        throw new BadRequestException('الموقع الجديد خارج حدود منطقة خدمة المطعم النشطة.');
      }
      await client.query(
        `UPDATE restaurants
            SET location = ST_SetSRID(ST_MakePoint($1, $2), 4326)::geography,
                updated_at = NOW()
          WHERE id = $3`,
        [body.lng, body.lat, restaurantId],
      );
      await client.query(
        `INSERT INTO audit_logs
          (actor_user_id, action_type, entity_type, entity_id, previous_value,
           new_value, reason, request_reference)
         VALUES ($1, 'RESTAURANT_LOCATION_UPDATED', 'RESTAURANT', $2, $3, $4, $5, $6)`,
        [
          req.user.userId, restaurantId,
          JSON.stringify({ lat: Number(restaurant.lat), lng: Number(restaurant.lng) }),
          JSON.stringify({ lat: body.lat, lng: body.lng }),
          body.reason.trim(),
          `restaurant-location-${Date.now()}`,
        ],
      );
      return { id: restaurantId, lat: body.lat, lng: body.lng, message: 'تم تحديث موقع المطعم وتسجيل التغيير.' };
    });
  }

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

  @Get('receivables')
  async listDriverReceivables() {
    const res = await this.db.query(
      `SELECT r.id, r.order_id, r.driver_id, r.restaurant_id, r.amount_d,
              r.status, r.created_at, r.settlement_id, r.settled_at,
              u.full_name AS driver_name, u.phone AS driver_phone,
              s.name_ar AS restaurant_name, o.order_number
         FROM driver_receivables r
         JOIN users u ON u.id = r.driver_id
         JOIN restaurants s ON s.id = r.restaurant_id
         JOIN orders o ON o.id = r.order_id
        WHERE r.status = 'UNPAID'
        ORDER BY r.created_at ASC
        LIMIT 500`,
    );
    return res.rows;
  }

  @Get('topups')
  async listTopupRequests() {
    const res = await this.db.query(
      `SELECT t.id, t.driver_id, t.amount, t.method, t.status,
              t.reviewed_by_user_id, t.review_reason, t.created_at, t.reviewed_at,
              u.full_name AS driver_name, u.phone AS driver_phone, u.email AS driver_email,
              p.proof_reference, p.proof_file_url, p.uploaded_at AS proof_uploaded_at
         FROM topup_requests t
         JOIN users u ON u.id = t.driver_id
         LEFT JOIN LATERAL (
           SELECT proof_reference, proof_file_url, uploaded_at
             FROM topup_proofs
            WHERE topup_request_id = t.id
            ORDER BY uploaded_at DESC
            LIMIT 1
         ) p ON TRUE
        ORDER BY CASE WHEN t.status = 'PENDING' THEN 0 ELSE 1 END,
                 t.created_at DESC
        LIMIT 200`,
    );
    return res.rows;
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

  @Get('service-zones')
  async listServiceZones() {
    const res = await this.db.query(
      `SELECT id, city_name, name_ar, base_delivery_fee, is_active, created_at,
              ST_Y(center_point::geometry) AS center_lat,
              ST_X(center_point::geometry) AS center_lng,
              (coverage_polygon IS NOT NULL) AS has_coverage_polygon
         FROM service_zones
        ORDER BY city_name, name_ar`,
    );
    return res.rows;
  }

  @Post('service-zones')
  async createServiceZone(
    @Req() req: { user: AuthenticatedPrincipal },
    @Headers('x-request-id') reqId: string | undefined,
    @Body() body: CreateServiceZoneDto,
  ) {
    let polygon: { type?: string; coordinates?: unknown };
    try {
      polygon = JSON.parse(body.coveragePolygonGeoJson);
    } catch {
      throw new BadRequestException('حدود منطقة الخدمة يجب أن تكون GeoJSON صالحاً.');
    }
    if (polygon.type !== 'Polygon' || !Array.isArray(polygon.coordinates)) {
      throw new BadRequestException('حدود منطقة الخدمة يجب أن تكون GeoJSON من نوع Polygon.');
    }

    return this.db.withSerializableTx(async (client) => {
      const validation = await client.query<{ is_valid: boolean; contains_center: boolean }>(
        `SELECT
           ST_IsValid(ST_SetSRID(ST_GeomFromGeoJSON($1), 4326)) AS is_valid,
           ST_Covers(
             ST_SetSRID(ST_GeomFromGeoJSON($1), 4326),
             ST_SetSRID(ST_MakePoint($2, $3), 4326)
           ) AS contains_center`,
        [body.coveragePolygonGeoJson, body.centerLng, body.centerLat],
      );
      if (!validation.rows[0]?.is_valid) {
        throw new BadRequestException('حدود منطقة الخدمة غير صالحة هندسياً.');
      }
      if (!validation.rows[0]?.contains_center) {
        throw new BadRequestException('يجب أن تقع نقطة مركز المنطقة داخل حدودها.');
      }

      const zoneRes = await client.query<{ id: string }>(
        `INSERT INTO service_zones (
           city_name, name_ar, coverage_polygon, center_point, base_delivery_fee, is_active
         ) VALUES (
           $1, $2,
           ST_SetSRID(ST_GeomFromGeoJSON($3), 4326)::geography,
           ST_SetSRID(ST_MakePoint($4, $5), 4326)::geography,
           $6, TRUE
         ) RETURNING id, city_name, name_ar, base_delivery_fee, is_active`,
        [
          body.cityName?.trim() || 'النبك',
          body.nameAr.trim(),
          body.coveragePolygonGeoJson,
          body.centerLng,
          body.centerLat,
          body.baseDeliveryFee,
        ],
      );
      const zone = zoneRes.rows[0];
      await client.query(
        `INSERT INTO audit_logs (actor_user_id, action_type, entity_type, entity_id, previous_value, new_value, reason, request_reference)
         VALUES ($1, 'SERVICE_ZONE_CREATED', 'service_zones', $2, NULL, $3, $4, $5)`,
        [
          req.user.userId,
          zone.id,
          JSON.stringify({ ...zone, centerLat: body.centerLat, centerLng: body.centerLng }),
          'إنشاء منطقة خدمة بحدود جغرافية',
          reqId || `zone-create-${Date.now()}`,
        ],
      );
      return { ...zone, centerLat: body.centerLat, centerLng: body.centerLng };
    });
  }

  @Get('restaurants')
  async listRestaurantsForReview() {
    const res = await this.db.query(
      `SELECT r.id, r.name_ar, r.description_ar, r.address_text, r.status,
              r.min_order_amount, r.delivery_fee, r.delivery_fee_paid_by,
              r.zone_id, z.name_ar AS zone_name_ar,
              r.logo_url, r.cover_image_url, r.is_temporarily_closed,
              r.working_hours_json, r.deleted_at,
              CASE
                WHEN r.is_temporarily_closed OR r.deleted_at IS NOT NULL OR r.status <> 'ACTIVE' THEN FALSE
                WHEN r.working_hours_json->>'open' ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
                 AND r.working_hours_json->>'close' ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
                THEN (NOW() AT TIME ZONE 'Asia/Damascus')::time >= (r.working_hours_json->>'open')::time
                 AND (NOW() AT TIME ZONE 'Asia/Damascus')::time < (r.working_hours_json->>'close')::time
                ELSE TRUE
              END AS is_open_now,
              ST_Y(r.location::geometry) AS location_lat,
              ST_X(r.location::geometry) AS location_lng,
              u.id AS owner_user_id, u.full_name AS owner_name,
              u.phone AS owner_phone, u.email AS owner_email,
              r.created_at
         FROM restaurants r
         JOIN users u ON u.id = r.owner_user_id
         LEFT JOIN service_zones z ON z.id = r.zone_id
        ORDER BY CASE WHEN r.status = 'PENDING_REVIEW' THEN 0 ELSE 1 END, r.created_at DESC`,
    );
    return res.rows;
  }

  @Get('restaurants/:restaurantId/details')
  async getRestaurantDetails(@Param('restaurantId') restaurantId: string) {
    const restaurant = await this.db.query(
      `SELECT r.*, z.name_ar AS zone_name_ar, z.city_name,
              ST_Y(r.location::geometry) AS location_lat,
              ST_X(r.location::geometry) AS location_lng,
              u.full_name AS owner_name, u.phone AS owner_phone, u.email AS owner_email
         FROM restaurants r
         JOIN users u ON u.id = r.owner_user_id
         LEFT JOIN service_zones z ON z.id = r.zone_id
        WHERE r.id = $1`,
      [restaurantId],
    );
    if (!restaurant.rows[0]) throw new NotFoundException('المطعم غير موجود.');
    const categories = await this.db.query(
      'SELECT id, name_ar, sort_order FROM categories WHERE restaurant_id = $1 ORDER BY sort_order, name_ar',
      [restaurantId],
    );
    const products = await this.db.query(
      `SELECT p.id, p.category_id, p.name_ar, p.description_ar, p.price,
              p.is_available, p.is_deleted,
              COALESCE(json_agg(json_build_object('id', pi.id, 'image_url', pi.image_url, 'sort_order', pi.sort_order))
                FILTER (WHERE pi.id IS NOT NULL), '[]'::json) AS images
         FROM products p
         LEFT JOIN product_images pi ON pi.product_id = p.id
        WHERE p.restaurant_id = $1
        GROUP BY p.id
        ORDER BY p.created_at DESC`,
      [restaurantId],
    );
    const orders = await this.db.query(
      `SELECT COUNT(*)::int AS total_orders,
              COUNT(*) FILTER (WHERE status NOT IN ('DELIVERED','CANCELLED','REJECTED'))::int AS active_orders
         FROM orders WHERE restaurant_id = $1`,
      [restaurantId],
    );
    return { restaurant: restaurant.rows[0], categories: categories.rows, products: products.rows, orders: orders.rows[0] };
  }

  @Post('restaurants/:restaurantId/delete')
  async deleteRestaurant(
    @Req() req: { user: AuthenticatedPrincipal },
    @Headers('x-request-id') reqId: string | undefined,
    @Param('restaurantId') restaurantId: string,
    @Body() body: DeleteRestaurantDto,
  ) {
    const user = await this.db.query<{ password_hash: string }>(
      'SELECT password_hash FROM users WHERE id = $1 AND is_active = TRUE',
      [req.user.userId],
    );
    if (!user.rows[0] || !(await argon2.verify(user.rows[0].password_hash, body.password))) {
      throw new BadRequestException('كلمة مرور المدير غير صحيحة.');
    }
    return this.db.withSerializableTx(async (client) => {
      const current = await client.query(
        'SELECT id, name_ar, status, deleted_at FROM restaurants WHERE id = $1 FOR UPDATE',
        [restaurantId],
      );
      const restaurant = current.rows[0];
      if (!restaurant) throw new NotFoundException('المطعم غير موجود.');
      if (restaurant.deleted_at) throw new BadRequestException('المطعم محذوف مسبقاً.');
      await client.query(
        `UPDATE restaurants SET deleted_at = NOW(), deleted_by_user_id = $1,
                status = 'SUSPENDED', is_temporarily_closed = TRUE
          WHERE id = $2`,
        [req.user.userId, restaurantId],
      );
      await client.query(
        `INSERT INTO audit_logs
          (actor_user_id, action_type, entity_type, entity_id, previous_value, new_value, reason, request_reference)
         VALUES ($1, 'RESTAURANT_SOFT_DELETED', 'RESTAURANT', $2, $3, $4, $5, $6)`,
        [req.user.userId, restaurantId, JSON.stringify({ status: restaurant.status }),
         JSON.stringify({ deleted: true }), body.reason.trim(), reqId || `restaurant-delete-${Date.now()}`],
      );
      return { id: restaurantId, deleted: true, message: 'تم حذف المطعم من العرض مع الاحتفاظ بسجل الطلبات والعمليات المالية.' };
    });
  }

  @Patch('restaurants/:restaurantId/review')
  async reviewRestaurantApplication(
    @Req() req: { user: AuthenticatedPrincipal },
    @Headers('x-request-id') reqId: string | undefined,
    @Param('restaurantId') restaurantId: string,
    @Body() body: ReviewRestaurantApplicationDto,
  ) {
    return this.db.withSerializableTx(async (client) => {
      const current = await client.query<{
        id: string;
        status: string;
        zone_id: string;
      }>(
        'SELECT id, status, zone_id FROM restaurants WHERE id = $1 FOR UPDATE',
        [restaurantId],
      );
      const restaurant = current.rows[0];
      if (!restaurant) throw new NotFoundException('طلب المطعم غير موجود.');

      if (body.status === 'ACTIVE') {
        const zone = await client.query(
          'SELECT id FROM service_zones WHERE id = $1 AND is_active = TRUE AND coverage_polygon IS NOT NULL FOR SHARE',
          [restaurant.zone_id],
        );
        if (!zone.rows[0]) {
          throw new BadRequestException('لا يمكن تفعيل المطعم قبل ضبط منطقة خدمة نشطة بحدود جغرافية.');
        }
      }

      const updated = await client.query(
        `UPDATE restaurants
            SET status = $1,
                is_temporarily_closed = $3
          WHERE id = $2
          RETURNING id, name_ar, status, is_temporarily_closed`,
        [body.status, restaurantId, body.status !== 'ACTIVE'],
      );

      await client.query(
        `INSERT INTO audit_logs (actor_user_id, action_type, entity_type, entity_id, previous_value, new_value, reason, request_reference)
         VALUES ($1, 'RESTAURANT_APPLICATION_REVIEWED', 'restaurants', $2, $3, $4, $5, $6)`,
        [
          req.user.userId,
          restaurantId,
          restaurant.status,
          body.status,
          body.reason.trim(),
          reqId || `restaurant-review-${Date.now()}`,
        ],
      );
      return updated.rows[0];
    });
  }

  @Get('drivers')
  async listDrivers() {
    const res = await this.db.query(
      `SELECT u.id, u.full_name, u.phone, u.email, u.is_active, u.is_verified,
              d.zone_id, z.name_ar AS zone_name_ar, d.is_online,
              d.is_available_for_dispatch, w.prepaid_balance_p
         FROM driver_profiles d
         JOIN users u ON u.id = d.user_id
         LEFT JOIN service_zones z ON z.id = d.zone_id
         LEFT JOIN driver_wallets w ON w.driver_id = d.user_id
        ORDER BY u.created_at DESC`,
    );
    return res.rows;
  }

  @Patch('drivers/:driverId/verification')
  async reviewDriverVerification(
    @Req() req: { user: AuthenticatedPrincipal },
    @Headers('x-request-id') reqId: string | undefined,
    @Param('driverId') driverId: string,
    @Body() body: ReviewDriverVerificationDto,
  ) {
    if (body.isVerified && !body.zoneId) {
      throw new BadRequestException('يجب تعيين منطقة خدمة نشطة قبل اعتماد السائق.');
    }

    return this.db.withSerializableTx(async (client) => {
      const driverRes = await client.query<{
        user_id: string;
        is_verified: boolean;
        zone_id: string | null;
      }>(
        `SELECT d.user_id, d.zone_id, u.is_verified
           FROM driver_profiles d
           JOIN users u ON u.id = d.user_id
          WHERE d.user_id = $1
          FOR UPDATE OF d, u`,
        [driverId],
      );
      const driver = driverRes.rows[0];
      if (!driver) throw new NotFoundException('ملف السائق غير موجود.');

      if (body.isVerified) {
        const zoneRes = await client.query<{ id: string }>(
          'SELECT id FROM service_zones WHERE id = $1 AND is_active = TRUE FOR SHARE',
          [body.zoneId],
        );
        if (!zoneRes.rows[0]) {
          throw new BadRequestException('منطقة الخدمة غير موجودة أو غير مفعّلة.');
        }
      }

      await client.query('UPDATE users SET is_verified = $1 WHERE id = $2', [body.isVerified, driverId]);
      await client.query(
        `UPDATE driver_profiles
            SET zone_id = COALESCE($1::uuid, zone_id),
                is_online = FALSE,
                is_available_for_dispatch = FALSE
          WHERE user_id = $2`,
        [body.isVerified ? body.zoneId : null, driverId],
      );

      await client.query(
        `INSERT INTO audit_logs (actor_user_id, action_type, entity_type, entity_id, previous_value, new_value, reason, request_reference)
         VALUES ($1, 'DRIVER_VERIFICATION_REVIEWED', 'driver_profiles', $2, $3, $4, $5, $6)`,
        [
          req.user.userId,
          driverId,
          JSON.stringify({ isVerified: driver.is_verified, zoneId: driver.zone_id }),
          JSON.stringify({ isVerified: body.isVerified, zoneId: body.isVerified ? body.zoneId : driver.zone_id }),
          body.reason.trim(),
          reqId || `driver-review-${Date.now()}`,
        ],
      );

      return {
        driverId,
        isVerified: body.isVerified,
        zoneId: body.isVerified ? body.zoneId : driver.zone_id,
        isOnline: false,
        isAvailableForDispatch: false,
      };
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
                low_balance_warning_threshold = CASE
                  WHEN $2::boolean THEN $3::numeric
                  ELSE low_balance_warning_threshold
                END,
                driver_offer_timeout_seconds = COALESCE($4, driver_offer_timeout_seconds),
                settlement_schedule_policy = COALESCE($5, settlement_schedule_policy),
                cancellation_policy = COALESCE($6, cancellation_policy),
                updated_at = NOW()
          WHERE id = 1
          RETURNING *`,
        [
          body.officialCurrencyLabel ?? null,
          Object.prototype.hasOwnProperty.call(body, 'lowBalanceWarningThreshold'),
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

                    AND r.working_hours_json->>'close' ~ '^([01][0-9]|2[0-3]):[0-5][0-9]
              ST_Y(r.location::geometry) AS location_lat,
              ST_X(r.location::geometry) AS location_lng,
              u.id AS owner_user_id, u.full_name AS owner_name,
              u.phone AS owner_phone, u.email AS owner_email,
              r.created_at
         FROM restaurants r
         JOIN users u ON u.id = r.owner_user_id
         LEFT JOIN service_zones z ON z.id = r.zone_id
        ORDER BY CASE WHEN r.status = 'PENDING_REVIEW' THEN 0 ELSE 1 END, r.created_at DESC`,
    );
    return res.rows;
  }

  @Get('restaurants/:restaurantId/details')
  async getRestaurantDetails(@Param('restaurantId') restaurantId: string) {
    const restaurant = await this.db.query(
      `SELECT r.*, z.name_ar AS zone_name_ar, z.city_name,
              ST_Y(r.location::geometry) AS location_lat,
              ST_X(r.location::geometry) AS location_lng,
              u.full_name AS owner_name, u.phone AS owner_phone, u.email AS owner_email
         FROM restaurants r
         JOIN users u ON u.id = r.owner_user_id
         LEFT JOIN service_zones z ON z.id = r.zone_id
        WHERE r.id = $1`,
      [restaurantId],
    );
    if (!restaurant.rows[0]) throw new NotFoundException('المطعم غير موجود.');
    const categories = await this.db.query(
      'SELECT id, name_ar, sort_order FROM categories WHERE restaurant_id = $1 ORDER BY sort_order, name_ar',
      [restaurantId],
    );
    const products = await this.db.query(
      `SELECT p.id, p.category_id, p.name_ar, p.description_ar, p.price,
              p.is_available, p.is_deleted,
              COALESCE(json_agg(json_build_object('id', pi.id, 'image_url', pi.image_url, 'sort_order', pi.sort_order))
                FILTER (WHERE pi.id IS NOT NULL), '[]'::json) AS images
         FROM products p
         LEFT JOIN product_images pi ON pi.product_id = p.id
        WHERE p.restaurant_id = $1
        GROUP BY p.id
        ORDER BY p.created_at DESC`,
      [restaurantId],
    );
    const orders = await this.db.query(
      `SELECT COUNT(*)::int AS total_orders,
              COUNT(*) FILTER (WHERE status NOT IN ('DELIVERED','CANCELLED','REJECTED'))::int AS active_orders
         FROM orders WHERE restaurant_id = $1`,
      [restaurantId],
    );
    return { restaurant: restaurant.rows[0], categories: categories.rows, products: products.rows, orders: orders.rows[0] };
  }

  @Post('restaurants/:restaurantId/delete')
  async deleteRestaurant(
    @Req() req: { user: AuthenticatedPrincipal },
    @Headers('x-request-id') reqId: string | undefined,
    @Param('restaurantId') restaurantId: string,
    @Body() body: DeleteRestaurantDto,
  ) {
    const user = await this.db.query<{ password_hash: string }>(
      'SELECT password_hash FROM users WHERE id = $1 AND is_active = TRUE',
      [req.user.userId],
    );
    if (!user.rows[0] || !(await argon2.verify(user.rows[0].password_hash, body.password))) {
      throw new BadRequestException('كلمة مرور المدير غير صحيحة.');
    }
    return this.db.withSerializableTx(async (client) => {
      const current = await client.query(
        'SELECT id, name_ar, status, deleted_at FROM restaurants WHERE id = $1 FOR UPDATE',
        [restaurantId],
      );
      const restaurant = current.rows[0];
      if (!restaurant) throw new NotFoundException('المطعم غير موجود.');
      if (restaurant.deleted_at) throw new BadRequestException('المطعم محذوف مسبقاً.');
      await client.query(
        `UPDATE restaurants SET deleted_at = NOW(), deleted_by_user_id = $1,
                status = 'SUSPENDED', is_temporarily_closed = TRUE
          WHERE id = $2`,
        [req.user.userId, restaurantId],
      );
      await client.query(
        `INSERT INTO audit_logs
          (actor_user_id, action_type, entity_type, entity_id, previous_value, new_value, reason, request_reference)
         VALUES ($1, 'RESTAURANT_SOFT_DELETED', 'RESTAURANT', $2, $3, $4, $5, $6)`,
        [req.user.userId, restaurantId, JSON.stringify({ status: restaurant.status }),
         JSON.stringify({ deleted: true }), body.reason.trim(), reqId || `restaurant-delete-${Date.now()}`],
      );
      return { id: restaurantId, deleted: true, message: 'تم حذف المطعم من العرض مع الاحتفاظ بسجل الطلبات والعمليات المالية.' };
    });
  }

  @Patch('restaurants/:restaurantId/review')
  async reviewRestaurantApplication(
    @Req() req: { user: AuthenticatedPrincipal },
    @Headers('x-request-id') reqId: string | undefined,
    @Param('restaurantId') restaurantId: string,
    @Body() body: ReviewRestaurantApplicationDto,
  ) {
    return this.db.withSerializableTx(async (client) => {
      const current = await client.query<{
        id: string;
        status: string;
        zone_id: string;
      }>(
        'SELECT id, status, zone_id FROM restaurants WHERE id = $1 FOR UPDATE',
        [restaurantId],
      );
      const restaurant = current.rows[0];
      if (!restaurant) throw new NotFoundException('طلب المطعم غير موجود.');

      if (body.status === 'ACTIVE') {
        const zone = await client.query(
          'SELECT id FROM service_zones WHERE id = $1 AND is_active = TRUE AND coverage_polygon IS NOT NULL FOR SHARE',
          [restaurant.zone_id],
        );
        if (!zone.rows[0]) {
          throw new BadRequestException('لا يمكن تفعيل المطعم قبل ضبط منطقة خدمة نشطة بحدود جغرافية.');
        }
      }

      const updated = await client.query(
        `UPDATE restaurants
            SET status = $1,
                is_temporarily_closed = $3
          WHERE id = $2
          RETURNING id, name_ar, status, is_temporarily_closed`,
        [body.status, restaurantId, body.status !== 'ACTIVE'],
      );

      await client.query(
        `INSERT INTO audit_logs (actor_user_id, action_type, entity_type, entity_id, previous_value, new_value, reason, request_reference)
         VALUES ($1, 'RESTAURANT_APPLICATION_REVIEWED', 'restaurants', $2, $3, $4, $5, $6)`,
        [
          req.user.userId,
          restaurantId,
          restaurant.status,
          body.status,
          body.reason.trim(),
          reqId || `restaurant-review-${Date.now()}`,
        ],
      );
      return updated.rows[0];
    });
  }

  @Get('drivers')
  async listDrivers() {
    const res = await this.db.query(
      `SELECT u.id, u.full_name, u.phone, u.email, u.is_active, u.is_verified,
              d.zone_id, z.name_ar AS zone_name_ar, d.is_online,
              d.is_available_for_dispatch, w.prepaid_balance_p
         FROM driver_profiles d
         JOIN users u ON u.id = d.user_id
         LEFT JOIN service_zones z ON z.id = d.zone_id
         LEFT JOIN driver_wallets w ON w.driver_id = d.user_id
        ORDER BY u.created_at DESC`,
    );
    return res.rows;
  }

  @Patch('drivers/:driverId/verification')
  async reviewDriverVerification(
    @Req() req: { user: AuthenticatedPrincipal },
    @Headers('x-request-id') reqId: string | undefined,
    @Param('driverId') driverId: string,
    @Body() body: ReviewDriverVerificationDto,
  ) {
    if (body.isVerified && !body.zoneId) {
      throw new BadRequestException('يجب تعيين منطقة خدمة نشطة قبل اعتماد السائق.');
    }

    return this.db.withSerializableTx(async (client) => {
      const driverRes = await client.query<{
        user_id: string;
        is_verified: boolean;
        zone_id: string | null;
      }>(
        `SELECT d.user_id, d.zone_id, u.is_verified
           FROM driver_profiles d
           JOIN users u ON u.id = d.user_id
          WHERE d.user_id = $1
          FOR UPDATE OF d, u`,
        [driverId],
      );
      const driver = driverRes.rows[0];
      if (!driver) throw new NotFoundException('ملف السائق غير موجود.');

      if (body.isVerified) {
        const zoneRes = await client.query<{ id: string }>(
          'SELECT id FROM service_zones WHERE id = $1 AND is_active = TRUE FOR SHARE',
          [body.zoneId],
        );
        if (!zoneRes.rows[0]) {
          throw new BadRequestException('منطقة الخدمة غير موجودة أو غير مفعّلة.');
        }
      }

      await client.query('UPDATE users SET is_verified = $1 WHERE id = $2', [body.isVerified, driverId]);
      await client.query(
        `UPDATE driver_profiles
            SET zone_id = COALESCE($1::uuid, zone_id),
                is_online = FALSE,
                is_available_for_dispatch = FALSE
          WHERE user_id = $2`,
        [body.isVerified ? body.zoneId : null, driverId],
      );

      await client.query(
        `INSERT INTO audit_logs (actor_user_id, action_type, entity_type, entity_id, previous_value, new_value, reason, request_reference)
         VALUES ($1, 'DRIVER_VERIFICATION_REVIEWED', 'driver_profiles', $2, $3, $4, $5, $6)`,
        [
          req.user.userId,
          driverId,
          JSON.stringify({ isVerified: driver.is_verified, zoneId: driver.zone_id }),
          JSON.stringify({ isVerified: body.isVerified, zoneId: body.isVerified ? body.zoneId : driver.zone_id }),
          body.reason.trim(),
          reqId || `driver-review-${Date.now()}`,
        ],
      );

      return {
        driverId,
        isVerified: body.isVerified,
        zoneId: body.isVerified ? body.zoneId : driver.zone_id,
        isOnline: false,
        isAvailableForDispatch: false,
      };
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
                low_balance_warning_threshold = CASE
                  WHEN $2::boolean THEN $3::numeric
                  ELSE low_balance_warning_threshold
                END,
                driver_offer_timeout_seconds = COALESCE($4, driver_offer_timeout_seconds),
                settlement_schedule_policy = COALESCE($5, settlement_schedule_policy),
                cancellation_policy = COALESCE($6, cancellation_policy),
                updated_at = NOW()
          WHERE id = 1
          RETURNING *`,
        [
          body.officialCurrencyLabel ?? null,
          Object.prototype.hasOwnProperty.call(body, 'lowBalanceWarningThreshold'),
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

                   THEN (NOW() AT TIME ZONE 'Asia/Damascus')::time >= (r.working_hours_json->>'open')::time
                    AND (NOW() AT TIME ZONE 'Asia/Damascus')::time < (r.working_hours_json->>'close')::time
                   ELSE TRUE END AS is_open_now,
              ST_Y(r.location::geometry) AS location_lat,
              ST_X(r.location::geometry) AS location_lng,
              u.id AS owner_user_id, u.full_name AS owner_name,
              u.phone AS owner_phone, u.email AS owner_email,
              r.created_at
         FROM restaurants r
         JOIN users u ON u.id = r.owner_user_id
         LEFT JOIN service_zones z ON z.id = r.zone_id
        ORDER BY CASE WHEN r.status = 'PENDING_REVIEW' THEN 0 ELSE 1 END, r.created_at DESC`,
    );
    return res.rows;
  }

  @Get('restaurants/:restaurantId/details')
  async getRestaurantDetails(@Param('restaurantId') restaurantId: string) {
    const restaurant = await this.db.query(
      `SELECT r.*, z.name_ar AS zone_name_ar, z.city_name,
              ST_Y(r.location::geometry) AS location_lat,
              ST_X(r.location::geometry) AS location_lng,
              u.full_name AS owner_name, u.phone AS owner_phone, u.email AS owner_email
         FROM restaurants r
         JOIN users u ON u.id = r.owner_user_id
         LEFT JOIN service_zones z ON z.id = r.zone_id
        WHERE r.id = $1`,
      [restaurantId],
    );
    if (!restaurant.rows[0]) throw new NotFoundException('المطعم غير موجود.');
    const categories = await this.db.query(
      'SELECT id, name_ar, sort_order FROM categories WHERE restaurant_id = $1 ORDER BY sort_order, name_ar',
      [restaurantId],
    );
    const products = await this.db.query(
      `SELECT p.id, p.category_id, p.name_ar, p.description_ar, p.price,
              p.is_available, p.is_deleted,
              COALESCE(json_agg(json_build_object('id', pi.id, 'image_url', pi.image_url, 'sort_order', pi.sort_order))
                FILTER (WHERE pi.id IS NOT NULL), '[]'::json) AS images
         FROM products p
         LEFT JOIN product_images pi ON pi.product_id = p.id
        WHERE p.restaurant_id = $1
        GROUP BY p.id
        ORDER BY p.created_at DESC`,
      [restaurantId],
    );
    const orders = await this.db.query(
      `SELECT COUNT(*)::int AS total_orders,
              COUNT(*) FILTER (WHERE status NOT IN ('DELIVERED','CANCELLED','REJECTED'))::int AS active_orders
         FROM orders WHERE restaurant_id = $1`,
      [restaurantId],
    );
    return { restaurant: restaurant.rows[0], categories: categories.rows, products: products.rows, orders: orders.rows[0] };
  }

  @Post('restaurants/:restaurantId/delete')
  async deleteRestaurant(
    @Req() req: { user: AuthenticatedPrincipal },
    @Headers('x-request-id') reqId: string | undefined,
    @Param('restaurantId') restaurantId: string,
    @Body() body: DeleteRestaurantDto,
  ) {
    const user = await this.db.query<{ password_hash: string }>(
      'SELECT password_hash FROM users WHERE id = $1 AND is_active = TRUE',
      [req.user.userId],
    );
    if (!user.rows[0] || !(await argon2.verify(user.rows[0].password_hash, body.password))) {
      throw new BadRequestException('كلمة مرور المدير غير صحيحة.');
    }
    return this.db.withSerializableTx(async (client) => {
      const current = await client.query(
        'SELECT id, name_ar, status, deleted_at FROM restaurants WHERE id = $1 FOR UPDATE',
        [restaurantId],
      );
      const restaurant = current.rows[0];
      if (!restaurant) throw new NotFoundException('المطعم غير موجود.');
      if (restaurant.deleted_at) throw new BadRequestException('المطعم محذوف مسبقاً.');
      await client.query(
        `UPDATE restaurants SET deleted_at = NOW(), deleted_by_user_id = $1,
                status = 'SUSPENDED', is_temporarily_closed = TRUE
          WHERE id = $2`,
        [req.user.userId, restaurantId],
      );
      await client.query(
        `INSERT INTO audit_logs
          (actor_user_id, action_type, entity_type, entity_id, previous_value, new_value, reason, request_reference)
         VALUES ($1, 'RESTAURANT_SOFT_DELETED', 'RESTAURANT', $2, $3, $4, $5, $6)`,
        [req.user.userId, restaurantId, JSON.stringify({ status: restaurant.status }),
         JSON.stringify({ deleted: true }), body.reason.trim(), reqId || `restaurant-delete-${Date.now()}`],
      );
      return { id: restaurantId, deleted: true, message: 'تم حذف المطعم من العرض مع الاحتفاظ بسجل الطلبات والعمليات المالية.' };
    });
  }

  @Patch('restaurants/:restaurantId/review')
  async reviewRestaurantApplication(
    @Req() req: { user: AuthenticatedPrincipal },
    @Headers('x-request-id') reqId: string | undefined,
    @Param('restaurantId') restaurantId: string,
    @Body() body: ReviewRestaurantApplicationDto,
  ) {
    return this.db.withSerializableTx(async (client) => {
      const current = await client.query<{
        id: string;
        status: string;
        zone_id: string;
      }>(
        'SELECT id, status, zone_id FROM restaurants WHERE id = $1 FOR UPDATE',
        [restaurantId],
      );
      const restaurant = current.rows[0];
      if (!restaurant) throw new NotFoundException('طلب المطعم غير موجود.');

      if (body.status === 'ACTIVE') {
        const zone = await client.query(
          'SELECT id FROM service_zones WHERE id = $1 AND is_active = TRUE AND coverage_polygon IS NOT NULL FOR SHARE',
          [restaurant.zone_id],
        );
        if (!zone.rows[0]) {
          throw new BadRequestException('لا يمكن تفعيل المطعم قبل ضبط منطقة خدمة نشطة بحدود جغرافية.');
        }
      }

      const updated = await client.query(
        `UPDATE restaurants
            SET status = $1,
                is_temporarily_closed = $3
          WHERE id = $2
          RETURNING id, name_ar, status, is_temporarily_closed`,
        [body.status, restaurantId, body.status !== 'ACTIVE'],
      );

      await client.query(
        `INSERT INTO audit_logs (actor_user_id, action_type, entity_type, entity_id, previous_value, new_value, reason, request_reference)
         VALUES ($1, 'RESTAURANT_APPLICATION_REVIEWED', 'restaurants', $2, $3, $4, $5, $6)`,
        [
          req.user.userId,
          restaurantId,
          restaurant.status,
          body.status,
          body.reason.trim(),
          reqId || `restaurant-review-${Date.now()}`,
        ],
      );
      return updated.rows[0];
    });
  }

  @Get('drivers')
  async listDrivers() {
    const res = await this.db.query(
      `SELECT u.id, u.full_name, u.phone, u.email, u.is_active, u.is_verified,
              d.zone_id, z.name_ar AS zone_name_ar, d.is_online,
              d.is_available_for_dispatch, w.prepaid_balance_p
         FROM driver_profiles d
         JOIN users u ON u.id = d.user_id
         LEFT JOIN service_zones z ON z.id = d.zone_id
         LEFT JOIN driver_wallets w ON w.driver_id = d.user_id
        ORDER BY u.created_at DESC`,
    );
    return res.rows;
  }

  @Patch('drivers/:driverId/verification')
  async reviewDriverVerification(
    @Req() req: { user: AuthenticatedPrincipal },
    @Headers('x-request-id') reqId: string | undefined,
    @Param('driverId') driverId: string,
    @Body() body: ReviewDriverVerificationDto,
  ) {
    if (body.isVerified && !body.zoneId) {
      throw new BadRequestException('يجب تعيين منطقة خدمة نشطة قبل اعتماد السائق.');
    }

    return this.db.withSerializableTx(async (client) => {
      const driverRes = await client.query<{
        user_id: string;
        is_verified: boolean;
        zone_id: string | null;
      }>(
        `SELECT d.user_id, d.zone_id, u.is_verified
           FROM driver_profiles d
           JOIN users u ON u.id = d.user_id
          WHERE d.user_id = $1
          FOR UPDATE OF d, u`,
        [driverId],
      );
      const driver = driverRes.rows[0];
      if (!driver) throw new NotFoundException('ملف السائق غير موجود.');

      if (body.isVerified) {
        const zoneRes = await client.query<{ id: string }>(
          'SELECT id FROM service_zones WHERE id = $1 AND is_active = TRUE FOR SHARE',
          [body.zoneId],
        );
        if (!zoneRes.rows[0]) {
          throw new BadRequestException('منطقة الخدمة غير موجودة أو غير مفعّلة.');
        }
      }

      await client.query('UPDATE users SET is_verified = $1 WHERE id = $2', [body.isVerified, driverId]);
      await client.query(
        `UPDATE driver_profiles
            SET zone_id = COALESCE($1::uuid, zone_id),
                is_online = FALSE,
                is_available_for_dispatch = FALSE
          WHERE user_id = $2`,
        [body.isVerified ? body.zoneId : null, driverId],
      );

      await client.query(
        `INSERT INTO audit_logs (actor_user_id, action_type, entity_type, entity_id, previous_value, new_value, reason, request_reference)
         VALUES ($1, 'DRIVER_VERIFICATION_REVIEWED', 'driver_profiles', $2, $3, $4, $5, $6)`,
        [
          req.user.userId,
          driverId,
          JSON.stringify({ isVerified: driver.is_verified, zoneId: driver.zone_id }),
          JSON.stringify({ isVerified: body.isVerified, zoneId: body.isVerified ? body.zoneId : driver.zone_id }),
          body.reason.trim(),
          reqId || `driver-review-${Date.now()}`,
        ],
      );

      return {
        driverId,
        isVerified: body.isVerified,
        zoneId: body.isVerified ? body.zoneId : driver.zone_id,
        isOnline: false,
        isAvailableForDispatch: false,
      };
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
                low_balance_warning_threshold = CASE
                  WHEN $2::boolean THEN $3::numeric
                  ELSE low_balance_warning_threshold
                END,
                driver_offer_timeout_seconds = COALESCE($4, driver_offer_timeout_seconds),
                settlement_schedule_policy = COALESCE($5, settlement_schedule_policy),
                cancellation_policy = COALESCE($6, cancellation_policy),
                updated_at = NOW()
          WHERE id = 1
          RETURNING *`,
        [
          body.officialCurrencyLabel ?? null,
          Object.prototype.hasOwnProperty.call(body, 'lowBalanceWarningThreshold'),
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
