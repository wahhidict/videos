import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import * as crypto from 'crypto';
import { DatabaseService } from '../../common/database.service';
import {
  assertRestaurantIsolation,
  AuthenticatedPrincipal,
} from '../../common/guards/jwt-rbac.guard';
import { FinancialEngineService } from '../finance/financial-engine.service';

// eslint-disable-next-line @typescript-eslint/no-var-requires
const sharedEngine = require('../../../../shared/financial-engine.mjs');
const restaurantHours = require('../../../../shared/restaurant-hours.mjs');

export interface CreateOrderInput {
  restaurantId: string;
  zoneId: string;
  addressText: string;
  lat: number;
  lng: number;
  phone: string;
  deliveryNotes?: string;
  items: Array<{
    productId: string;
    quantity: number;
    selectedOptionIds?: string[];
    itemNotes?: string;
  }>;
}

@Injectable()
export class OrdersService {
  constructor(
    private readonly db: DatabaseService,
    private readonly financialEngine: FinancialEngineService,
  ) {}

  async createOrder(customerId: string, input: CreateOrderInput, idempotencyKey: string) {
    if (!input.items || input.items.length === 0) {
      throw new BadRequestException('سلة الطلب فارغة.');
    }

    const requestFingerprint = crypto.createHash('sha256').update(JSON.stringify({
      restaurantId: input.restaurantId,
      zoneId: input.zoneId,
      addressText: input.addressText.trim(),
      lat: input.lat,
      lng: input.lng,
      phone: input.phone.trim(),
      deliveryNotes: input.deliveryNotes?.trim() || null,
      items: input.items.map((item) => ({
        productId: item.productId,
        quantity: item.quantity,
        selectedOptionIds: [...(item.selectedOptionIds ?? [])].sort(),
        itemNotes: item.itemNotes?.trim() || '',
      })),
    })).digest('hex');

    return this.db.withSerializableTx(async (client) => {
      const reservation = await client.query<{ idempotency_key: string }>(
        `INSERT INTO order_idempotency_keys (customer_id, idempotency_key, request_hash)
         VALUES ($1, $2, $3)
         ON CONFLICT (customer_id, idempotency_key) DO NOTHING
         RETURNING idempotency_key`,
        [customerId, idempotencyKey, requestFingerprint],
      );

      if (reservation.rows.length === 0) {
        const existingRes = await client.query<{
          request_hash: string;
          order_id: string | null;
          response_json: Record<string, unknown> | null;
        }>(
          `SELECT request_hash, order_id, response_json
             FROM order_idempotency_keys
            WHERE customer_id = $1 AND idempotency_key = $2
            FOR UPDATE`,
          [customerId, idempotencyKey],
        );
        const existing = existingRes.rows[0];
        if (!existing) {
          throw new ConflictException('تعذر التحقق من طلبك السابق. أعد المحاولة بالمفتاح نفسه.');
        }
        if (existing.request_hash !== requestFingerprint) {
          throw new ConflictException({
            code: 'IDEMPOTENCY_KEY_REUSED',
            message: 'استُخدم مفتاح الطلب نفسه مع بيانات مختلفة. أنشئ محاولة طلب جديدة.',
          });
        }
        if (existing.order_id && existing.response_json) {
          return existing.response_json;
        }
        throw new ConflictException('طلبك قيد المعالجة. أعد المحاولة بالمفتاح نفسه بعد لحظات.');
      }
      const restRes = await client.query<{
        id: string;
        status: string;
        is_temporarily_closed: boolean;
        working_hours_json: { open?: string; close?: string } | null;
        min_order_amount: string;
        delivery_fee: string;
        delivery_fee_paid_by: 'CUSTOMER' | 'RESTAURANT';
        zone_id: string;
      }>(
        `SELECT id, status, is_temporarily_closed, working_hours_json, min_order_amount, delivery_fee, delivery_fee_paid_by, zone_id
           FROM restaurants
          WHERE id = $1 FOR SHARE`,
        [input.restaurantId],
      );
      const restaurant = restRes.rows[0];
      if (!restaurant) throw new NotFoundException('المطعم غير موجود.');
      if (restaurant.status !== 'ACTIVE' || restaurant.is_temporarily_closed) {
        throw new BadRequestException('المطعم غير متاح لاستقبال الطلبات حالياً.');
      }
      const hours = restaurant.working_hours_json;
      if (hours && restaurantHours.hasValidWorkingHours(hours)) {
        const opensAt = String(hours.open);
        const closesAt = String(hours.close);
        const localTime = await client.query<{ local_time: string }>(
          `SELECT TO_CHAR(NOW() AT TIME ZONE 'Asia/Damascus', 'HH24:MI') AS local_time`,
        );
        const now = localTime.rows[0].local_time;
        if (!restaurantHours.isWithinWorkingHours(now, opensAt, closesAt)) {
          throw new BadRequestException(`المطعم مغلق حالياً. ساعات العمل من ${opensAt} إلى ${closesAt}.`);
        }
      }
      if (restaurant.zone_id !== input.zoneId) {
        throw new BadRequestException('منطقة الطلب لا تطابق منطقة خدمة المطعم.');
      }

      const zoneRes = await client.query<{ id: string }>(
        `SELECT id
           FROM service_zones
          WHERE id = $1
            AND is_active = TRUE
            AND coverage_polygon IS NOT NULL
            AND ST_Covers(
              coverage_polygon::geometry,
              ST_SetSRID(ST_MakePoint($2, $3), 4326)
            )
          FOR SHARE`,
        [input.zoneId, input.lng, input.lat],
      );
      if (!zoneRes.rows[0]) {
        throw new BadRequestException('عنوان التسليم خارج منطقة الخدمة أو أن المنطقة غير نشطة.');
      }

      let foodCents = 0n;
      const snapshotItems: Array<{
        productId: string;
        name: string;
        unitPrice: string;
        optionsJson: string;
        quantity: number;
        notes: string;
        lineTotal: string;
      }> = [];

      for (const item of input.items) {
        if (item.quantity <= 0) throw new BadRequestException('الكمية يجب أن تكون أكبر من صفر.');
        const prodRes = await client.query<{
          id: string;
          name_ar: string;
          price: string;
          is_available: boolean;
          is_deleted: boolean;
        }>(
          `SELECT id, name_ar, price, is_available, is_deleted
             FROM products
            WHERE id = $1 AND restaurant_id = $2`,
          [item.productId, input.restaurantId],
        );
        const prod = prodRes.rows[0];
        if (!prod || prod.is_deleted || !prod.is_available) {
          throw new BadRequestException('أحد الأصناف المختارة غير متاح حالياً.');
        }

        let extrasCents = 0n;
        const selectedOptions: Array<{ id: string; name: string; extraPrice: string }> = [];
        if (item.selectedOptionIds && item.selectedOptionIds.length > 0) {
          const requestedOptionIds = [...new Set(item.selectedOptionIds)];
          const optRes = await client.query<{
            id: string;
            option_name_ar: string;
            extra_price: string;
          }>(
            'SELECT id, option_name_ar, extra_price FROM product_options WHERE product_id = $1 AND id = ANY($2::uuid[])',
            [prod.id, requestedOptionIds],
          );
          if (optRes.rows.length !== requestedOptionIds.length) {
            throw new BadRequestException('أحد الخيارات المحددة لا ينتمي إلى الصنف المختار.');
          }
          for (const o of optRes.rows) {
            extrasCents += sharedEngine.toMinorUnits(o.extra_price);
            selectedOptions.push({
              id: o.id,
              name: o.option_name_ar,
              extraPrice: o.extra_price,
            });
          }
        }

        const unitCents = sharedEngine.toMinorUnits(prod.price) + extrasCents;
        const lineCents = unitCents * BigInt(item.quantity);
        foodCents += lineCents;

        snapshotItems.push({
          productId: prod.id,
          name: prod.name_ar,
          unitPrice: sharedEngine.fromMinorUnits(unitCents),
          optionsJson: JSON.stringify(selectedOptions),
          quantity: item.quantity,
          notes: item.itemNotes?.trim() || '',
          lineTotal: sharedEngine.fromMinorUnits(lineCents),
        });
      }

      const minOrderCents = sharedEngine.toMinorUnits(restaurant.min_order_amount);
      if (foodCents < minOrderCents) {
        throw new BadRequestException(`الحد الأدنى للطلب هو ${restaurant.min_order_amount}.`);
      }

      const foodF = sharedEngine.fromMinorUnits(foodCents);
      const deliveryD = restaurant.delivery_fee;
      const totalDue =
        restaurant.delivery_fee_paid_by === 'CUSTOMER'
          ? sharedEngine.fromMinorUnits(foodCents + sharedEngine.toMinorUnits(deliveryD))
          : foodF;

      const orderNumber = `WSL-${Date.now().toString().slice(-6)}-${crypto.randomInt(100, 999)}`;
      const orderRes = await client.query<{ id: string }>(
        `INSERT INTO orders (
           order_number, customer_id, restaurant_id, zone_id,
           delivery_address_text, delivery_location, customer_phone, delivery_notes,
           status, food_amount_f, delivery_fee_d, delivery_fee_paid_by, total_customer_due
         ) VALUES (
           $1, $2, $3, $4,
           $5, ST_SetSRID(ST_MakePoint($6, $7), 4326)::geography, $8, $9,
           'PENDING', $10, $11, $12, $13
         ) RETURNING id`,
        [
          orderNumber,
          customerId,
          input.restaurantId,
          input.zoneId,
          input.addressText.trim(),
          input.lng,
          input.lat,
          input.phone.trim(),
          input.deliveryNotes?.trim() || null,
          foodF,
          deliveryD,
          restaurant.delivery_fee_paid_by,
          totalDue,
        ],
      );
      const orderId = orderRes.rows[0].id;

      for (const s of snapshotItems) {
        await client.query(
          `INSERT INTO order_items (
             order_id, product_id, product_name_snapshot, unit_price_snapshot,
             selected_options_snapshot, quantity, item_notes, line_total
           ) VALUES ($1, $2, $3, $4, $5::jsonb, $6, $7, $8)`,
          [orderId, s.productId, s.name, s.unitPrice, s.optionsJson, s.quantity, s.notes, s.lineTotal],
        );
      }

      await client.query(
        `INSERT INTO order_status_history (order_id, from_status, to_status, changed_by_user_id, note)
         VALUES ($1, NULL, 'PENDING', $2, 'تم إنشاء الطلب من الزبون')`,
        [orderId, customerId],
      );

      const response = {
        id: orderId,
        orderNumber,
        status: 'PENDING',
        foodAmountF: foodF,
        deliveryFeeD: deliveryD,
        totalCustomerDue: totalDue,
      };
      await client.query(
        'UPDATE order_idempotency_keys SET order_id = $1, response_json = $2::jsonb WHERE customer_id = $3 AND idempotency_key = $4',
        [orderId, JSON.stringify(response), customerId, idempotencyKey],
      );
      return response;
    });
  }

  private async withStatusHistory(orders: Array<Record<string, any>>) {
    if (orders.length === 0) return orders;
    const historyRes = await this.db.query(
      `SELECT order_id, from_status, to_status, note, created_at
         FROM order_status_history
        WHERE order_id = ANY($1::uuid[])
        ORDER BY created_at ASC`,
      [orders.map((order) => order.id)],
    );
    const historyByOrder = new Map<string, Array<Record<string, unknown>>>();
    for (const event of historyRes.rows) {
      const events = historyByOrder.get(event.order_id) ?? [];
      events.push({
        from_status: event.from_status,
        to_status: event.to_status,
        note: event.note,
        created_at: event.created_at,
      });
      historyByOrder.set(event.order_id, events);
    }
    return orders.map((order) => ({
      ...order,
      status_history: historyByOrder.get(order.id) ?? [],
    }));
  }

  async listOrdersForPrincipal(principal: AuthenticatedPrincipal) {
    // Expired-offer cleanup is scoped to the polling driver. Customer and restaurant
    // polling must never trigger a global dispatch/cleanup transaction.
    if (principal.roles.includes('DRIVER')) {
      await this.db.withSerializableTx(async (client) => {
        const expired = await client.query<{
          id: string;
          driver_id: string;
          status: string;
        }>(
          `SELECT o.id, o.driver_id, o.status
             FROM orders o
             JOIN deliveries d ON d.order_id = o.id
            WHERE o.status = 'DRIVER_ASSIGNED'
              AND o.driver_id = $1
              AND d.accepted_at IS NULL
              AND d.offer_expires_at <= NOW()
            ORDER BY o.created_at ASC
            FOR UPDATE OF o, d`,
          [principal.userId],
        );

        for (const order of expired.rows) {
          if (!order.driver_id) continue;

          await client.query(
            `UPDATE orders
                SET driver_id = NULL, status = 'READY', updated_at = NOW()
              WHERE id = $1`,
            [order.id],
          );
          await client.query('DELETE FROM deliveries WHERE order_id = $1', [order.id]);
          await client.query(
            `UPDATE driver_profiles dp
                SET is_available_for_dispatch = dp.is_online AND NOT EXISTS (
                  SELECT 1
                    FROM orders active_order
                   WHERE active_order.driver_id = dp.user_id
                     AND active_order.status IN ('DRIVER_ASSIGNED', 'DRIVER_ACCEPTED', 'PICKED_UP', 'ON_THE_WAY')
                )
              WHERE dp.user_id = $1`,
            [order.driver_id],
          );
          await client.query(
            `INSERT INTO order_status_history (
               order_id, from_status, to_status, changed_by_user_id, note
             ) VALUES ($1, $2, 'READY', NULL, $3)`,
            [
              order.id,
              order.status,
              'انتهت مهلة قبول عرض التوصيل تلقائياً، وأعيد الطلب إلى قائمة الإسناد.',
            ],
          );
        }
      });
    }

    if (principal.roles.includes('ADMIN') || principal.roles.includes('SUPER_ADMIN')) {
      const res = await this.db.query('SELECT * FROM orders ORDER BY created_at DESC LIMIT 100');
      return this.withStatusHistory(res.rows);
    }
    if (principal.roles.includes('RESTAURANT_OWNER') || principal.roles.includes('RESTAURANT_STAFF')) {
      if (!principal.restaurantId) return [];
      const res = await this.db.query(
        'SELECT * FROM orders WHERE restaurant_id = $1 ORDER BY created_at DESC LIMIT 100',
        [principal.restaurantId],
      );
      return this.withStatusHistory(res.rows);
    }
    if (principal.roles.includes('DRIVER')) {
      const res = await this.db.query(
        'SELECT * FROM orders WHERE driver_id = $1 ORDER BY created_at DESC LIMIT 100',
        [principal.userId],
      );
      return this.withStatusHistory(res.rows);
    }
    const res = await this.db.query(
      'SELECT * FROM orders WHERE customer_id = $1 ORDER BY created_at DESC LIMIT 100',
      [principal.userId],
    );
    return this.withStatusHistory(res.rows);
  }

  async transitionStatus(
    principal: AuthenticatedPrincipal,
    orderId: string,
    targetStatus: string,
    reason?: string,
    prepMinutes?: number,
  ) {
    return this.db.withSerializableTx(async (client) => {
      const ordRes = await client.query<{
        id: string;
        customer_id: string;
        restaurant_id: string;
        driver_id: string | null;
        status: string;
      }>('SELECT id, customer_id, restaurant_id, driver_id, status FROM orders WHERE id = $1 FOR UPDATE', [
        orderId,
      ]);
      const order = ordRes.rows[0];
      if (!order) throw new NotFoundException('الطلب غير موجود.');

      // Enforce both record ownership and role-specific state transitions.
      if (principal.roles.includes('ADMIN') || principal.roles.includes('SUPER_ADMIN')) {
        // Admin cannot impersonate a driver. Administrative cancellations require an audited reason.
        if (targetStatus === 'CANCELLED' && (!reason || reason.trim().length < 3)) {
          throw new BadRequestException('سبب الإلغاء الإداري إلزامي.');
        }
      } else if (principal.roles.includes('CUSTOMER')) {
        if (order.customer_id !== principal.userId) {
          throw new ForbiddenException('لا يمكنك تعديل طلب لا يخص حسابك.');
        }
      } else if (
        principal.roles.includes('RESTAURANT_OWNER') ||
        principal.roles.includes('RESTAURANT_STAFF')
      ) {
        assertRestaurantIsolation(principal, order.restaurant_id);
        if (targetStatus === 'REJECTED' && (!reason || reason.trim().length < 3)) {
          throw new BadRequestException('سبب رفض الطلب إلزامي.');
        }
      } else if (principal.roles.includes('DRIVER')) {
        if (order.driver_id !== principal.userId) {
          throw new ForbiddenException('هذا الطلب غير مسند لك.');
        }
      } else {
        throw new ForbiddenException('لا يوجد دور مخوّل لتعديل حالة الطلب.');
      }

      if (principal.roles.includes('DRIVER') && targetStatus === 'DRIVER_ACCEPTED') {
        const offerRes = await client.query<{ offer_expires_at: Date }>(
          `SELECT offer_expires_at
             FROM deliveries
            WHERE order_id = $1 AND driver_id = $2
            FOR UPDATE`,
          [orderId, principal.userId],
        );
        const offer = offerRes.rows[0];
        if (!offer) {
          throw new ForbiddenException('عرض التوصيل لم يعد مسنداً إلى حسابك.');
        }
        if (new Date(offer.offer_expires_at).getTime() <= Date.now()) {
          await client.query(
            `UPDATE orders
                SET driver_id = NULL, status = 'READY', updated_at = NOW()
              WHERE id = $1`,
            [orderId],
          );
          await client.query('DELETE FROM deliveries WHERE order_id = $1', [orderId]);
          await client.query(
            `UPDATE driver_profiles
                SET is_available_for_dispatch = is_online
              WHERE user_id = $1`,
            [principal.userId],
          );
          await client.query(
            `INSERT INTO order_status_history (order_id, from_status, to_status, changed_by_user_id, note)
             VALUES ($1, $2, 'READY', $3, 'انتهت مهلة قبول عرض التوصيل وأعيد الطلب إلى قائمة الإسناد')`,
            [orderId, order.status, principal.userId],
          );
          return { id: orderId, status: 'READY', offerExpired: true };
        }
        await client.query(
          'UPDATE deliveries SET accepted_at = NOW() WHERE order_id = $1 AND driver_id = $2',
          [orderId, principal.userId],
        );
      }

      this.financialEngine.assertActorOrderTransition(principal.roles, order.status, targetStatus);
      this.financialEngine.assertOrderTransition(order.status, targetStatus);

      await client.query(
        `UPDATE orders
            SET status = $1,
                prep_minutes_estimate = COALESCE($2, prep_minutes_estimate),
                rejection_or_cancel_reason = COALESCE($3, rejection_or_cancel_reason),
                updated_at = NOW()
          WHERE id = $4`,
        [targetStatus, prepMinutes ?? null, reason?.trim() || null, orderId],
      );

      if (targetStatus === 'PICKED_UP') {
        await client.query(
          'UPDATE deliveries SET picked_up_at = NOW() WHERE order_id = $1 AND driver_id = $2',
          [orderId, principal.userId],
        );
      }

      if (targetStatus === 'CANCELLED' && order.driver_id) {
        await client.query(
          'UPDATE driver_profiles SET is_available_for_dispatch = is_online WHERE user_id = $1',
          [order.driver_id],
        );
        await client.query('DELETE FROM deliveries WHERE order_id = $1', [orderId]);
      }

      await client.query(
        `INSERT INTO order_status_history (order_id, from_status, to_status, changed_by_user_id, note)
         VALUES ($1, $2, $3, $4, $5)`,
        [orderId, order.status, targetStatus, principal.userId, reason?.trim() || null],
      );

      return { id: orderId, status: targetStatus };
    });
  }

  async assignDriver(principal: AuthenticatedPrincipal, orderId: string, driverId: string) {
    return this.db.withSerializableTx(async (client) => {
      const ordRes = await client.query<{
        id: string;
        status: string;
        zone_id: string;
        driver_id: string | null;
      }>(
        'SELECT id, status, zone_id, driver_id FROM orders WHERE id = $1 FOR UPDATE',
        [orderId],
      );
      const order = ordRes.rows[0];
      if (!order) throw new NotFoundException('الطلب غير موجود.');
      let fromStatus = order.status;

      // A new driver may be assigned only after the previous offer expires.
      if (fromStatus === 'DRIVER_ASSIGNED' && order.driver_id) {
        const previousOffer = await client.query<{ offer_expires_at: Date }>(
          'SELECT offer_expires_at FROM deliveries WHERE order_id = $1 FOR UPDATE',
          [orderId],
        );
        const expiresAt = previousOffer.rows[0]?.offer_expires_at;
        if (expiresAt && new Date(expiresAt).getTime() > Date.now()) {
          throw new BadRequestException('عرض الإسناد الحالي ما زال ضمن مهلة القبول.');
        }
        await client.query(
          'UPDATE driver_profiles SET is_available_for_dispatch = is_online WHERE user_id = $1',
          [order.driver_id],
        );
        await client.query('DELETE FROM deliveries WHERE order_id = $1', [orderId]);
        await client.query(
          `UPDATE orders SET driver_id = NULL, status = 'READY', updated_at = NOW() WHERE id = $1`,
          [orderId],
        );
        fromStatus = 'READY';
      }

      const driverRes = await client.query<{
        is_active: boolean;
        is_verified: boolean;
        is_online: boolean;
        is_available_for_dispatch: boolean;
        zone_id: string | null;
        zone_is_active: boolean | null;
      }>(
        `SELECT u.is_active, u.is_verified, d.is_online, d.is_available_for_dispatch,
                d.zone_id, z.is_active AS zone_is_active
           FROM driver_profiles d
           JOIN users u ON u.id = d.user_id
           LEFT JOIN service_zones z ON z.id = d.zone_id
          WHERE d.user_id = $1
          FOR UPDATE OF d, u`,
        [driverId],
      );
      const driver = driverRes.rows[0];
      if (!driver) throw new BadRequestException('ملف السائق غير موجود.');
      if (!driver.is_active || !driver.is_verified) {
        throw new BadRequestException('لا يمكن تعيين سائق غير مفعّل أو غير معتمد.');
      }
      if (!driver.is_online || !driver.is_available_for_dispatch) {
        throw new BadRequestException('يجب أن يكون السائق متصلاً ومتاحاً لاستلام الطلب.');
      }
      if (!driver.zone_id || driver.zone_id !== order.zone_id || driver.zone_is_active !== true) {
        throw new BadRequestException('منطقة خدمة السائق لا تطابق منطقة الطلب أو أنها غير نشطة.');
      }

      this.financialEngine.assertOrderTransition(fromStatus, 'DRIVER_ASSIGNED');

      const settingsRes = await client.query<{ driver_offer_timeout_seconds: number }>(
        'SELECT driver_offer_timeout_seconds FROM platform_settings WHERE id = 1',
      );
      const timeoutSec = settingsRes.rows[0]?.driver_offer_timeout_seconds ?? 30;

      await client.query(
        `UPDATE orders SET driver_id = $1, status = 'DRIVER_ASSIGNED', updated_at = NOW() WHERE id = $2`,
        [driverId, orderId],
      );
      await client.query(
        'UPDATE driver_profiles SET is_available_for_dispatch = FALSE WHERE user_id = $1',
        [driverId],
      );

      await client.query(
        `INSERT INTO deliveries (order_id, driver_id, offer_expires_at, accepted_at, picked_up_at, delivered_at)
         VALUES ($1, $2, NOW() + ($3 || ' seconds')::interval, NULL, NULL, NULL)
         ON CONFLICT (order_id) DO UPDATE
         SET driver_id = EXCLUDED.driver_id,
             assigned_at = NOW(),
             offer_expires_at = EXCLUDED.offer_expires_at,
             accepted_at = NULL,
             picked_up_at = NULL,
             delivered_at = NULL`,
        [orderId, driverId, String(timeoutSec)],
      );

      await client.query(
        `INSERT INTO order_status_history (order_id, from_status, to_status, changed_by_user_id, note)
         VALUES ($1, $2, 'DRIVER_ASSIGNED', $3, $4)`,
        [orderId, fromStatus, principal.userId, `تم تعيين السائق (مهلة القبول ${timeoutSec} ثانية)`],
      );

      return { orderId, driverId, status: 'DRIVER_ASSIGNED', offerTimeoutSeconds: timeoutSec };
    });
  }

  async declineDriverOffer(principal: AuthenticatedPrincipal, orderId: string, reason: string) {
    if (!principal.roles.includes('DRIVER')) {
      throw new ForbiddenException('هذه العملية مخصصة للسائق.');
    }
    if (!reason || reason.trim().length < 3) {
      throw new BadRequestException('سبب رفض عرض التوصيل إلزامي.');
    }

    return this.db.withSerializableTx(async (client) => {
      const orderRes = await client.query<{
        id: string;
        status: string;
        driver_id: string | null;
      }>(
        'SELECT id, status, driver_id FROM orders WHERE id = $1 FOR UPDATE',
        [orderId],
      );
      const order = orderRes.rows[0];
      if (!order) throw new NotFoundException('الطلب غير موجود.');
      if (order.driver_id !== principal.userId || order.status !== 'DRIVER_ASSIGNED') {
        throw new ForbiddenException('لا يمكنك رفض عرض غير مسند إليك أو تم قبوله مسبقاً.');
      }

      const offer = await client.query(
        'SELECT order_id FROM deliveries WHERE order_id = $1 AND driver_id = $2 AND accepted_at IS NULL FOR UPDATE',
        [orderId, principal.userId],
      );
      if (!offer.rows[0]) {
        throw new BadRequestException('عرض التوصيل لم يعد متاحاً للرفض.');
      }

      await client.query(
        `UPDATE orders
            SET driver_id = NULL, status = 'READY', updated_at = NOW()
          WHERE id = $1`,
        [orderId],
      );
      await client.query('DELETE FROM deliveries WHERE order_id = $1', [orderId]);
      await client.query(
        'UPDATE driver_profiles SET is_available_for_dispatch = is_online WHERE user_id = $1',
        [principal.userId],
      );
      await client.query(
        `INSERT INTO order_status_history (order_id, from_status, to_status, changed_by_user_id, note)
         VALUES ($1, 'DRIVER_ASSIGNED', 'READY', $2, $3)`,
        [orderId, principal.userId, 'رفض السائق عرض التوصيل: ' + reason.trim()],
      );

      return { id: orderId, status: 'READY', offerDeclined: true };
    });
  }

  async completeDelivery(principal: AuthenticatedPrincipal, orderId: string, cashCollectedInput: string) {
    return this.db.withSerializableTx(async (client) => {
      const ordRes = await client.query<{
        id: string;
        driver_id: string | null;
        restaurant_id: string;
        status: string;
        food_amount_f: string;
        delivery_fee_d: string;
        delivery_fee_paid_by: 'CUSTOMER' | 'RESTAURANT';
        is_delivery_completed: boolean;
        is_commission_deducted: boolean;
      }>('SELECT * FROM orders WHERE id = $1 FOR UPDATE', [orderId]);

      const order = ordRes.rows[0];
      if (!order) throw new NotFoundException('الطلب غير موجود.');
      if (!principal.roles.includes('DRIVER') || order.driver_id !== principal.userId) {
        throw new ForbiddenException('إنهاء التوصيل والتحصيل متاح للسائق المسند إليه الطلب فقط.');
      }
      if (order.is_delivery_completed || order.is_commission_deducted) {
        throw new BadRequestException('تم إكمال التوصيل وخصم العمولة مسبقاً (منع التكرار).');
      }

      this.financialEngine.assertOrderTransition(order.status, 'DELIVERED');

      const commRes = await client.query<{ commission_rate_percent: string | null }>(
        'SELECT commission_rate_percent FROM commission_settings WHERE id = 1',
      );
      const settingsRes = await client.query<{ low_balance_warning_threshold: string | null }>(
        'SELECT low_balance_warning_threshold FROM platform_settings WHERE id = 1',
      );
      const walletRes = await client.query<{ prepaid_balance_p: string }>(
        'SELECT prepaid_balance_p FROM driver_wallets WHERE driver_id = $1 FOR UPDATE',
        [order.driver_id],
      );

      const walletBefore = walletRes.rows[0]?.prepaid_balance_p ?? '0.00';
      const commissionRate = commRes.rows[0]?.commission_rate_percent ?? null;
      const threshold = settingsRes.rows[0]?.low_balance_warning_threshold ?? null;

      const calc = this.financialEngine.calculateDelivery({
        foodAmountF: order.food_amount_f,
        deliveryFeeD: order.delivery_fee_d,
        deliveryFeePaidBy: order.delivery_fee_paid_by,
        commissionRatePercent: commissionRate,
        walletBalanceBeforeP: walletBefore,
        lowBalanceThreshold: threshold,
      });

      if (
        sharedEngine.toMinorUnits(cashCollectedInput) !==
        sharedEngine.toMinorUnits(calc.cashCollectedFromCustomer)
      ) {
        throw new BadRequestException(
          `المبلغ النقدي المحصل يجب أن يطابق المستحق من الزبون (${calc.cashCollectedFromCustomer}).`,
        );
      }

      await client.query(
        `UPDATE orders
            SET status = 'DELIVERED',
                cash_collected_from_customer = $1,
                commission_amount_c = $2,
                commission_rate_snapshot = $3,
                is_commission_deducted = $4,
                is_delivery_completed = TRUE,
                delivered_at = NOW(),
                updated_at = NOW()
          WHERE id = $5`,
        [calc.cashCollectedFromCustomer, calc.commissionAmountC, commissionRate, calc.commissionConfigured, order.id],
      );

      await client.query(
        `UPDATE driver_wallets
            SET prepaid_balance_p = CASE WHEN $1::boolean THEN $2::numeric ELSE prepaid_balance_p END,
                total_cash_collected = total_cash_collected + $3,
                total_commissions_deducted = total_commissions_deducted + CASE WHEN $1::boolean THEN $4::numeric ELSE 0 END,
                updated_at = NOW()
          WHERE driver_id = $5`,
        [calc.commissionConfigured, calc.walletBalanceAfterP, calc.cashCollectedFromCustomer, calc.commissionAmountC, order.driver_id],
      );

      // Never create a commission debit when the rate is unconfigured.
      if (calc.commissionConfigured && calc.commissionAmountC !== '0.00') {
        await client.query(
          `INSERT INTO wallet_transactions (driver_id, order_id, tx_type, amount, balance_before, balance_after, reason)
           VALUES ($1, $2, 'COMMISSION_DEBIT', $3, $4, $5, 'خصم عمولة التوصيل من المحفظة المسبقة فقط')`,
          [order.driver_id, order.id, '-'+calc.commissionAmountC, calc.walletBalanceBeforeP, calc.walletBalanceAfterP],
        );

        await client.query(
          `INSERT INTO financial_ledger (order_id, driver_id, restaurant_id, entry_type, amount, balance_before, balance_after, actor_user_id, reason, status)
           VALUES ($1, $2, $3, 'DELIVERY_COMMISSION_DEDUCTION', $4, $5, $6, $7, 'خصم عمولة على أجرة التوصيل D فقط (صفر عمولة على الطعام F)', 'POSTED')`,
          [order.id, order.driver_id, order.restaurant_id, calc.commissionAmountC, calc.walletBalanceBeforeP, calc.walletBalanceAfterP, principal.userId],
        );
      }
      if (order.delivery_fee_paid_by === 'RESTAURANT' && sharedEngine.toMinorUnits(order.delivery_fee_d) > 0n) {
        await client.query(
          `INSERT INTO driver_receivables (order_id, driver_id, restaurant_id, amount_d, status)
           VALUES ($1, $2, $3, $4, 'UNPAID')`,
          [order.id, order.driver_id, order.restaurant_id, order.delivery_fee_d],
        );
      }

      await client.query('UPDATE deliveries SET delivered_at = NOW() WHERE order_id = $1', [order.id]);
      await client.query(
        'UPDATE driver_profiles SET is_available_for_dispatch = is_online WHERE user_id = $1',
        [order.driver_id],
      );
      await client.query(
        `INSERT INTO order_status_history (order_id, from_status, to_status, changed_by_user_id, note)
         VALUES ($1, $2, 'DELIVERED', $3, 'تم تسليم الطلب وإغلاق الحسابات المالية')`,
        [order.id, order.status, principal.userId],
      );

      return {
        orderId: order.id,
        status: 'DELIVERED',
        commissionStatus: calc.commissionConfigured ? 'CALCULATED' : 'PENDING_CONFIGURATION',
        financialSummary: calc,
      };
    });
  }
}
