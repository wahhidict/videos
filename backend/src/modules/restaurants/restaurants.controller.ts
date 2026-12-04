import {
  BadRequestException,
  Body,
  Controller,
  Get,
  NotFoundException,
  Param,
  Patch,
  Post,
  Req,
} from '@nestjs/common';
import { IsBoolean, IsIn, IsNotEmpty, IsNumber, IsOptional, IsString, IsUUID, Matches, Max, Min, IsInt, IsObject } from 'class-validator';
import { DatabaseService } from '../../common/database.service';
import {
  assertRestaurantIsolation,
  AuthenticatedPrincipal,
  Permissions,
  Public,
  Roles,
} from '../../common/guards/jwt-rbac.guard';

class ToggleAvailabilityDto {
  @IsBoolean() isAvailable!: boolean;
}

class UpdateRestaurantAvailabilityDto {
  @IsOptional() @IsBoolean() isTemporarilyClosed?: boolean;
  @IsOptional() @IsObject() workingHoursJson?: Record<string, unknown>;
}

class CreatePromotionDraftDto {
  @IsString() @IsNotEmpty() titleAr!: string;
  @IsString() @IsNotEmpty() detailsAr!: string;
  @IsString() @IsNotEmpty() discountLabel!: string;
  @IsString() @IsNotEmpty() startsAt!: string;
  @IsString() @IsNotEmpty() endsAt!: string;
}

class CreateProductDto {
  @IsUUID() categoryId!: string;
  @IsString() @IsNotEmpty() nameAr!: string;
  @IsOptional() @IsString() descriptionAr?: string;
  @IsNumber() @Min(0.01) price!: number;
}

class CreateProductOptionDto {
  @IsString() @IsNotEmpty() optionNameAr!: string;
  @IsString() @Matches(/^\\d+(\\.\\d{1,2})?$/) extraPrice!: string;
}

class CreateRestaurantApplicationDto {
  @IsUUID() zoneId!: string;
  @IsString() @IsNotEmpty() nameAr!: string;
  @IsOptional() @IsString() descriptionAr?: string;
  @IsString() @IsNotEmpty() addressText!: string;
  @IsNumber() @Min(-90) @Max(90) lat!: number;
  @IsNumber() @Min(-180) @Max(180) lng!: number;
  @IsString() @Matches(/^\d+(\.\d{1,2})?$/) minOrderAmount!: string;
  @IsString() @Matches(/^\d+(\.\d{1,2})?$/) deliveryFee!: string;
  @IsIn(['CUSTOMER', 'RESTAURANT']) deliveryFeePaidBy!: 'CUSTOMER' | 'RESTAURANT';
}

class CreateCategoryDto {
  @IsString() @IsNotEmpty() nameAr!: string;
  @IsOptional() @IsInt() @Min(0) sortOrder?: number;
}

@Controller('restaurants')
export class RestaurantsController {
  constructor(private readonly db: DatabaseService) {}

  @Roles('RESTAURANT_OWNER', 'RESTAURANT_STAFF')
  @Get('mine')
  async getMyRestaurant(@Req() req: { user: AuthenticatedPrincipal }) {
    const res = await this.db.query(
      `SELECT r.*, z.name_ar AS zone_name_ar
         FROM restaurants r
         LEFT JOIN service_zones z ON z.id = r.zone_id
        WHERE r.owner_user_id = $1 OR r.id = $2
        ORDER BY r.created_at DESC
        LIMIT 1`,
      [req.user.userId, req.user.restaurantId],
    );
    return res.rows[0] || null;
  }

  @Roles('RESTAURANT_OWNER')
  @Post('applications')
  async submitRestaurantApplication(
    @Req() req: { user: AuthenticatedPrincipal },
    @Body() body: CreateRestaurantApplicationDto,
  ) {
    return this.db.withSerializableTx(async (client) => {
      const existing = await client.query(
        'SELECT id FROM restaurants WHERE owner_user_id = $1 LIMIT 1 FOR UPDATE',
        [req.user.userId],
      );
      if (existing.rows[0]) {
        throw new BadRequestException('لديك طلب مطعم مسجل مسبقاً. راجع الإدارة لتحديث حالته.');
      }

      const zone = await client.query(
        `SELECT id
           FROM service_zones
          WHERE id = $1
            AND is_active = TRUE
            AND coverage_polygon IS NOT NULL
            AND ST_Covers(
              coverage_polygon::geometry,
              ST_SetSRID(ST_MakePoint($3, $2), 4326)
            )
          FOR SHARE`,
        [body.zoneId, body.lat ?? null, body.lng ?? null],
      );
      if (!zone.rows[0]) {
        throw new BadRequestException('منطقة الخدمة غير نشطة أو أن الموقع خارج حدودها.');
      }

      const result = await client.query(
        `INSERT INTO restaurants (
           owner_user_id, zone_id, name_ar, description_ar, address_text, location,
           status, is_temporarily_closed, min_order_amount, delivery_fee, delivery_fee_paid_by
         ) VALUES (
           $1, $2, $3, $4, $5,
           ST_SetSRID(ST_MakePoint($6, $7), 4326)::geography,
           'PENDING_REVIEW', TRUE, $8, $9, $10
         )
         RETURNING id, zone_id, name_ar, description_ar, address_text, status,
                   min_order_amount, delivery_fee, delivery_fee_paid_by, created_at`,
        [
          req.user.userId,
          body.zoneId,
          body.nameAr.trim(),
          body.descriptionAr?.trim() || '',
          body.addressText.trim(),
          body.lng ?? null,
          body.lat ?? null,
          body.minOrderAmount,
          body.deliveryFee,
          body.deliveryFeePaidBy,
        ],
      );
      return result.rows[0];
    });
  }

  @Public()
  @Get('service-zones')
  async listActiveServiceZones() {
    const res = await this.db.query(
      `SELECT id, city_name, name_ar, base_delivery_fee,
              ST_Y(center_point::geometry) AS center_lat,
              ST_X(center_point::geometry) AS center_lng,
              ST_AsGeoJSON(coverage_polygon::geometry) AS coverage_geojson
         FROM service_zones
        WHERE is_active = TRUE AND coverage_polygon IS NOT NULL
        ORDER BY city_name, name_ar`,
    );
    return res.rows;
  }

  @Roles('RESTAURANT_OWNER')
  @Patch(':id/availability')
  async updateAvailability(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') restaurantId: string,
    @Body() body: UpdateRestaurantAvailabilityDto,
  ) {
    assertRestaurantIsolation(req.user, restaurantId);
    if (body.isTemporarilyClosed === undefined && body.workingHoursJson === undefined) {
      throw new BadRequestException('لم يتم إرسال أي تعديل على حالة المطعم أو ساعات العمل.');
    }
    const result = await this.db.query(
      `UPDATE restaurants
          SET is_temporarily_closed = COALESCE($1, is_temporarily_closed),
              working_hours_json = COALESCE($2::jsonb, working_hours_json)
        WHERE id = $3 AND deleted_at IS NULL
        RETURNING id, is_temporarily_closed, working_hours_json`,
      [body.isTemporarilyClosed ?? null,
       body.workingHoursJson === undefined ? null : JSON.stringify(body.workingHoursJson),
       restaurantId],
    );
    if (!result.rows[0]) throw new NotFoundException('المطعم غير موجود أو غير متاح.');
    return result.rows[0];
  }

  @Roles('RESTAURANT_OWNER', 'RESTAURANT_STAFF')
  @Get(':id/manage-menu')
  async getManageMenu(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') restaurantId: string,
  ) {
    assertRestaurantIsolation(req.user, restaurantId);
    const categories = await this.db.query(
      'SELECT * FROM categories WHERE restaurant_id = $1 ORDER BY sort_order ASC',
      [restaurantId],
    );
    const products = await this.db.query(
      'SELECT * FROM products WHERE restaurant_id = $1 AND is_deleted = FALSE ORDER BY created_at DESC',
      [restaurantId],
    );
    const options = await this.db.query(
      `SELECT po.*
         FROM product_options po
         JOIN products p ON p.id = po.product_id
        WHERE p.restaurant_id = $1 AND p.is_deleted = FALSE
        ORDER BY po.option_name_ar ASC`,
      [restaurantId],
    );
    const optionsByProduct = new Map<string, any[]>();
    for (const option of options.rows) {
      const currentOptions = optionsByProduct.get(option.product_id) ?? [];
      currentOptions.push(option);
      optionsByProduct.set(option.product_id, currentOptions);
    }
    return {
      categories: categories.rows,
      products: products.rows.map((product) => ({
        ...product,
        options: optionsByProduct.get(product.id) ?? [],
      })),
    };
  }

  @Roles('RESTAURANT_OWNER', 'RESTAURANT_STAFF')
  @Permissions('MENU_MANAGE')
  @Post(':id/categories')
  async addCategory(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') restaurantId: string,
    @Body() body: CreateCategoryDto,
  ) {
    assertRestaurantIsolation(req.user, restaurantId);
    const res = await this.db.query(
      `INSERT INTO categories (restaurant_id, name_ar, sort_order)
       VALUES ($1, $2, $3) RETURNING *`,
      [restaurantId, body.nameAr.trim(), body.sortOrder ?? 0],
    );
    return res.rows[0];
  }

  @Public()
  @Get()
  async listActiveRestaurants() {
    const res = await this.db.query(
      `SELECT r.id, r.zone_id, z.city_name, z.name_ar AS zone_name_ar,
              ST_Y(z.center_point::geometry) AS zone_center_lat,
              ST_X(z.center_point::geometry) AS zone_center_lng,
              ST_AsGeoJSON(z.coverage_polygon::geometry) AS zone_coverage_geojson,
              r.name_ar, r.description_ar, r.address_text, r.logo_url, r.cover_image_url,
              r.status, r.is_temporarily_closed, r.working_hours_json,
              CASE
                WHEN r.is_temporarily_closed THEN FALSE
                WHEN r.working_hours_json->>'open' ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
                 AND r.working_hours_json->>'close' ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
                THEN (NOW() AT TIME ZONE 'Asia/Damascus')::time >= (r.working_hours_json->>'open')::time
                 AND (NOW() AT TIME ZONE 'Asia/Damascus')::time < (r.working_hours_json->>'close')::time
                ELSE TRUE
              END AS is_open_now,
              r.min_order_amount, r.delivery_fee, r.delivery_fee_paid_by
         FROM restaurants r
         JOIN service_zones z ON z.id = r.zone_id
        WHERE r.status = 'ACTIVE' AND r.deleted_at IS NULL
        ORDER BY z.city_name, r.created_at DESC`,
    );
    return res.rows;
  }

  @Public()
  @Get(':id/menu')
  async getMenu(@Param('id') restaurantId: string) {
    const restRes = await this.db.query(
      'SELECT id, name_ar, status, is_temporarily_closed, working_hours_json FROM restaurants WHERE id = $1 AND status = $2 AND deleted_at IS NULL',
      [restaurantId, 'ACTIVE'],
    );
    if (!restRes.rows[0]) throw new NotFoundException('المطعم غير موجود أو غير متاح للعرض العام.');

    const categories = await this.db.query(
      'SELECT * FROM categories WHERE restaurant_id = $1 ORDER BY sort_order ASC',
      [restaurantId],
    );
    const products = await this.db.query(
      'SELECT * FROM products WHERE restaurant_id = $1 AND is_deleted = FALSE ORDER BY created_at ASC',
      [restaurantId],
    );
    const options = await this.db.query(
      `SELECT po.*
         FROM product_options po
         JOIN products p ON p.id = po.product_id
        WHERE p.restaurant_id = $1 AND p.is_deleted = FALSE
        ORDER BY po.option_name_ar ASC`,
      [restaurantId],
    );
    const optionsByProduct = new Map<string, any[]>();
    for (const option of options.rows) {
      const currentOptions = optionsByProduct.get(option.product_id) ?? [];
      currentOptions.push(option);
      optionsByProduct.set(option.product_id, currentOptions);
    }
    return {
      restaurant: restRes.rows[0],
      categories: categories.rows,
      products: products.rows.map((product) => ({
        ...product,
        options: optionsByProduct.get(product.id) ?? [],
      })),
    };
  }

  @Roles('RESTAURANT_OWNER', 'RESTAURANT_STAFF')
  @Permissions('MENU_MANAGE')
  @Post(':id/products/:productId/options')
  async addProductOption(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') restaurantId: string,
    @Param('productId') productId: string,
    @Body() body: CreateProductOptionDto,
  ) {
    assertRestaurantIsolation(req.user, restaurantId);
    const product = await this.db.query(
      'SELECT id FROM products WHERE id = $1 AND restaurant_id = $2 AND is_deleted = FALSE',
      [productId, restaurantId],
    );
    if (!product.rows[0]) {
      throw new NotFoundException('الصنف غير موجود ضمن هذا المطعم.');
    }
    const option = await this.db.query(
      `INSERT INTO product_options (product_id, option_name_ar, extra_price)
       VALUES ($1, $2, $3)
       RETURNING *`,
      [productId, body.optionNameAr.trim(), body.extraPrice],
    );
    return option.rows[0];
  }

  @Roles('RESTAURANT_OWNER', 'RESTAURANT_STAFF')
  @Permissions('MENU_MANAGE')
  @Post(':id/products')
  async addProduct(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') restaurantId: string,
    @Body() body: CreateProductDto,
  ) {
    assertRestaurantIsolation(req.user, restaurantId);
    const res = await this.db.query(
      `INSERT INTO products (restaurant_id, category_id, name_ar, description_ar, price)
       VALUES ($1, $2, $3, $4, $5) RETURNING *`,
      [restaurantId, body.categoryId, body.nameAr.trim(), body.descriptionAr?.trim() || '', body.price.toFixed(2)],
    );
    return res.rows[0];
  }

  @Roles('RESTAURANT_OWNER', 'RESTAURANT_STAFF')
  @Permissions('MENU_MANAGE')
  @Patch(':id/products/:productId/availability')
  async toggleProductAvailability(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') restaurantId: string,
    @Param('productId') productId: string,
    @Body() body: ToggleAvailabilityDto,
  ) {
    assertRestaurantIsolation(req.user, restaurantId);
    const res = await this.db.query(
      `UPDATE products SET is_available = $1 WHERE id = $2 AND restaurant_id = $3 RETURNING *`,
      [body.isAvailable, productId, restaurantId],
    );
    if (!res.rows[0]) throw new NotFoundException('الصنف غير موجود ضمن هذا المطعم.');
    return res.rows[0];
  }

  @Roles('RESTAURANT_OWNER', 'RESTAURANT_STAFF')
  @Permissions('PROMO_MANAGE')
  @Post(':id/promotions')
  async createPromotionDraft(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') restaurantId: string,
    @Body() body: CreatePromotionDraftDto,
  ) {
    assertRestaurantIsolation(req.user, restaurantId);
    if (new Date(body.endsAt) <= new Date(body.startsAt)) {
      throw new BadRequestException('تاريخ نهاية العرض يجب أن يكون بعد بدايته.');
    }
    const res = await this.db.query(
      `INSERT INTO promotions (
         restaurant_id, title_ar, details_ar, discount_label, starts_at, ends_at, status, created_by_user_id
       ) VALUES ($1, $2, $3, $4, $5, $6, 'PENDING_APPROVAL', $7) RETURNING *`,
      [
        restaurantId,
        body.titleAr.trim(),
        body.detailsAr.trim(),
        body.discountLabel.trim(),
        body.startsAt,
        body.endsAt,
        req.user.userId,
      ],
    );
    return res.rows[0];
  }
}

                    AND r.working_hours_json->>'close' ~ '^([01][0-9]|2[0-3]):[0-5][0-9]
              r.delivery_fee, r.delivery_fee_paid_by
         FROM restaurants r
         JOIN service_zones z ON z.id = r.zone_id
        WHERE r.status = 'ACTIVE' AND r.deleted_at IS NULL
        ORDER BY z.city_name, r.created_at DESC`,
    );
    return res.rows;
  }

  @Public()
  @Get(':id/menu')
  async getMenu(@Param('id') restaurantId: string) {
    const restRes = await this.db.query(
      'SELECT id, name_ar, status, is_temporarily_closed, working_hours_json FROM restaurants WHERE id = $1 AND status = $2 AND deleted_at IS NULL',
      [restaurantId, 'ACTIVE'],
    );
    if (!restRes.rows[0]) throw new NotFoundException('المطعم غير موجود أو غير متاح للعرض العام.');

    const categories = await this.db.query(
      'SELECT * FROM categories WHERE restaurant_id = $1 ORDER BY sort_order ASC',
      [restaurantId],
    );
    const products = await this.db.query(
      'SELECT * FROM products WHERE restaurant_id = $1 AND is_deleted = FALSE ORDER BY created_at ASC',
      [restaurantId],
    );
    const options = await this.db.query(
      `SELECT po.*
         FROM product_options po
         JOIN products p ON p.id = po.product_id
        WHERE p.restaurant_id = $1 AND p.is_deleted = FALSE
        ORDER BY po.option_name_ar ASC`,
      [restaurantId],
    );
    const optionsByProduct = new Map<string, any[]>();
    for (const option of options.rows) {
      const currentOptions = optionsByProduct.get(option.product_id) ?? [];
      currentOptions.push(option);
      optionsByProduct.set(option.product_id, currentOptions);
    }
    return {
      restaurant: restRes.rows[0],
      categories: categories.rows,
      products: products.rows.map((product) => ({
        ...product,
        options: optionsByProduct.get(product.id) ?? [],
      })),
    };
  }

  @Roles('RESTAURANT_OWNER', 'RESTAURANT_STAFF')
  @Permissions('MENU_MANAGE')
  @Post(':id/products/:productId/options')
  async addProductOption(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') restaurantId: string,
    @Param('productId') productId: string,
    @Body() body: CreateProductOptionDto,
  ) {
    assertRestaurantIsolation(req.user, restaurantId);
    const product = await this.db.query(
      'SELECT id FROM products WHERE id = $1 AND restaurant_id = $2 AND is_deleted = FALSE',
      [productId, restaurantId],
    );
    if (!product.rows[0]) {
      throw new NotFoundException('الصنف غير موجود ضمن هذا المطعم.');
    }
    const option = await this.db.query(
      `INSERT INTO product_options (product_id, option_name_ar, extra_price)
       VALUES ($1, $2, $3)
       RETURNING *`,
      [productId, body.optionNameAr.trim(), body.extraPrice],
    );
    return option.rows[0];
  }

  @Roles('RESTAURANT_OWNER', 'RESTAURANT_STAFF')
  @Permissions('MENU_MANAGE')
  @Post(':id/products')
  async addProduct(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') restaurantId: string,
    @Body() body: CreateProductDto,
  ) {
    assertRestaurantIsolation(req.user, restaurantId);
    const res = await this.db.query(
      `INSERT INTO products (restaurant_id, category_id, name_ar, description_ar, price)
       VALUES ($1, $2, $3, $4, $5) RETURNING *`,
      [restaurantId, body.categoryId, body.nameAr.trim(), body.descriptionAr?.trim() || '', body.price.toFixed(2)],
    );
    return res.rows[0];
  }

  @Roles('RESTAURANT_OWNER', 'RESTAURANT_STAFF')
  @Permissions('MENU_MANAGE')
  @Patch(':id/products/:productId/availability')
  async toggleProductAvailability(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') restaurantId: string,
    @Param('productId') productId: string,
    @Body() body: ToggleAvailabilityDto,
  ) {
    assertRestaurantIsolation(req.user, restaurantId);
    const res = await this.db.query(
      `UPDATE products SET is_available = $1 WHERE id = $2 AND restaurant_id = $3 RETURNING *`,
      [body.isAvailable, productId, restaurantId],
    );
    if (!res.rows[0]) throw new NotFoundException('الصنف غير موجود ضمن هذا المطعم.');
    return res.rows[0];
  }

  @Roles('RESTAURANT_OWNER', 'RESTAURANT_STAFF')
  @Permissions('PROMO_MANAGE')
  @Post(':id/promotions')
  async createPromotionDraft(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') restaurantId: string,
    @Body() body: CreatePromotionDraftDto,
  ) {
    assertRestaurantIsolation(req.user, restaurantId);
    if (new Date(body.endsAt) <= new Date(body.startsAt)) {
      throw new BadRequestException('تاريخ نهاية العرض يجب أن يكون بعد بدايته.');
    }
    const res = await this.db.query(
      `INSERT INTO promotions (
         restaurant_id, title_ar, details_ar, discount_label, starts_at, ends_at, status, created_by_user_id
       ) VALUES ($1, $2, $3, $4, $5, $6, 'PENDING_APPROVAL', $7) RETURNING *`,
      [
        restaurantId,
        body.titleAr.trim(),
        body.detailsAr.trim(),
        body.discountLabel.trim(),
        body.startsAt,
        body.endsAt,
        req.user.userId,
      ],
    );
    return res.rows[0];
  }
}

                   THEN (NOW() AT TIME ZONE 'Asia/Damascus')::time >= (r.working_hours_json->>'open')::time
                    AND (NOW() AT TIME ZONE 'Asia/Damascus')::time < (r.working_hours_json->>'close')::time
                   ELSE NOT r.is_temporarily_closed END AS is_open_now,
              r.min_order_amount,
              r.delivery_fee, r.delivery_fee_paid_by
         FROM restaurants r
         JOIN service_zones z ON z.id = r.zone_id
        WHERE r.status = 'ACTIVE' AND r.deleted_at IS NULL
        ORDER BY z.city_name, r.created_at DESC`,
    );
    return res.rows;
  }

  @Public()
  @Get(':id/menu')
  async getMenu(@Param('id') restaurantId: string) {
    const restRes = await this.db.query(
      'SELECT id, name_ar, status, is_temporarily_closed, working_hours_json FROM restaurants WHERE id = $1 AND status = $2 AND deleted_at IS NULL',
      [restaurantId, 'ACTIVE'],
    );
    if (!restRes.rows[0]) throw new NotFoundException('المطعم غير موجود أو غير متاح للعرض العام.');

    const categories = await this.db.query(
      'SELECT * FROM categories WHERE restaurant_id = $1 ORDER BY sort_order ASC',
      [restaurantId],
    );
    const products = await this.db.query(
      'SELECT * FROM products WHERE restaurant_id = $1 AND is_deleted = FALSE ORDER BY created_at ASC',
      [restaurantId],
    );
    const options = await this.db.query(
      `SELECT po.*
         FROM product_options po
         JOIN products p ON p.id = po.product_id
        WHERE p.restaurant_id = $1 AND p.is_deleted = FALSE
        ORDER BY po.option_name_ar ASC`,
      [restaurantId],
    );
    const optionsByProduct = new Map<string, any[]>();
    for (const option of options.rows) {
      const currentOptions = optionsByProduct.get(option.product_id) ?? [];
      currentOptions.push(option);
      optionsByProduct.set(option.product_id, currentOptions);
    }
    return {
      restaurant: restRes.rows[0],
      categories: categories.rows,
      products: products.rows.map((product) => ({
        ...product,
        options: optionsByProduct.get(product.id) ?? [],
      })),
    };
  }

  @Roles('RESTAURANT_OWNER', 'RESTAURANT_STAFF')
  @Permissions('MENU_MANAGE')
  @Post(':id/products/:productId/options')
  async addProductOption(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') restaurantId: string,
    @Param('productId') productId: string,
    @Body() body: CreateProductOptionDto,
  ) {
    assertRestaurantIsolation(req.user, restaurantId);
    const product = await this.db.query(
      'SELECT id FROM products WHERE id = $1 AND restaurant_id = $2 AND is_deleted = FALSE',
      [productId, restaurantId],
    );
    if (!product.rows[0]) {
      throw new NotFoundException('الصنف غير موجود ضمن هذا المطعم.');
    }
    const option = await this.db.query(
      `INSERT INTO product_options (product_id, option_name_ar, extra_price)
       VALUES ($1, $2, $3)
       RETURNING *`,
      [productId, body.optionNameAr.trim(), body.extraPrice],
    );
    return option.rows[0];
  }

  @Roles('RESTAURANT_OWNER', 'RESTAURANT_STAFF')
  @Permissions('MENU_MANAGE')
  @Post(':id/products')
  async addProduct(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') restaurantId: string,
    @Body() body: CreateProductDto,
  ) {
    assertRestaurantIsolation(req.user, restaurantId);
    const res = await this.db.query(
      `INSERT INTO products (restaurant_id, category_id, name_ar, description_ar, price)
       VALUES ($1, $2, $3, $4, $5) RETURNING *`,
      [restaurantId, body.categoryId, body.nameAr.trim(), body.descriptionAr?.trim() || '', body.price.toFixed(2)],
    );
    return res.rows[0];
  }

  @Roles('RESTAURANT_OWNER', 'RESTAURANT_STAFF')
  @Permissions('MENU_MANAGE')
  @Patch(':id/products/:productId/availability')
  async toggleProductAvailability(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') restaurantId: string,
    @Param('productId') productId: string,
    @Body() body: ToggleAvailabilityDto,
  ) {
    assertRestaurantIsolation(req.user, restaurantId);
    const res = await this.db.query(
      `UPDATE products SET is_available = $1 WHERE id = $2 AND restaurant_id = $3 RETURNING *`,
      [body.isAvailable, productId, restaurantId],
    );
    if (!res.rows[0]) throw new NotFoundException('الصنف غير موجود ضمن هذا المطعم.');
    return res.rows[0];
  }

  @Roles('RESTAURANT_OWNER', 'RESTAURANT_STAFF')
  @Permissions('PROMO_MANAGE')
  @Post(':id/promotions')
  async createPromotionDraft(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') restaurantId: string,
    @Body() body: CreatePromotionDraftDto,
  ) {
    assertRestaurantIsolation(req.user, restaurantId);
    if (new Date(body.endsAt) <= new Date(body.startsAt)) {
      throw new BadRequestException('تاريخ نهاية العرض يجب أن يكون بعد بدايته.');
    }
    const res = await this.db.query(
      `INSERT INTO promotions (
         restaurant_id, title_ar, details_ar, discount_label, starts_at, ends_at, status, created_by_user_id
       ) VALUES ($1, $2, $3, $4, $5, $6, 'PENDING_APPROVAL', $7) RETURNING *`,
      [
        restaurantId,
        body.titleAr.trim(),
        body.detailsAr.trim(),
        body.discountLabel.trim(),
        body.startsAt,
        body.endsAt,
        req.user.userId,
      ],
    );
    return res.rows[0];
  }
}
