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
import { IsBoolean, IsIn, IsNotEmpty, IsNumber, IsOptional, IsString, IsUUID, Matches, Max, Min, IsInt } from 'class-validator';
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
  @IsOptional() @IsNumber() @Min(-90) @Max(90) lat?: number;
  @IsOptional() @IsNumber() @Min(-180) @Max(180) lng?: number;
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

      const hasLat = body.lat !== undefined && body.lat !== null;
      const hasLng = body.lng !== undefined && body.lng !== null;
      if (hasLat !== hasLng) {
        throw new BadRequestException('أدخل خط العرض والطول معاً أو اتركهما فارغين.');
      }

      const zone = await client.query(
        `SELECT id
           FROM service_zones
          WHERE id = $1
            AND is_active = TRUE
            AND coverage_polygon IS NOT NULL
            AND (
              ($2::double precision IS NULL AND $3::double precision IS NULL)
              OR ST_Covers(
                coverage_polygon::geometry,
                ST_SetSRID(ST_MakePoint($3, $2), 4326)
              )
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
           COALESCE(
             CASE
               WHEN $6::double precision IS NOT NULL AND $7::double precision IS NOT NULL
               THEN ST_SetSRID(ST_MakePoint($6, $7), 4326)::geography
               ELSE NULL
             END,
             (SELECT center_point FROM service_zones WHERE id = $2)
           ),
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
      `SELECT id, city_name, name_ar, base_delivery_fee
         FROM service_zones
        WHERE is_active = TRUE AND coverage_polygon IS NOT NULL
        ORDER BY city_name, name_ar`,
    );
    return res.rows;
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
      `SELECT id, zone_id, name_ar, description_ar, address_text, logo_url, cover_image_url,
              status, is_temporarily_closed, working_hours_json, min_order_amount,
              delivery_fee, delivery_fee_paid_by
         FROM restaurants
        WHERE status = 'ACTIVE'
        ORDER BY created_at DESC`,
    );
    return res.rows;
  }

  @Public()
  @Get(':id/menu')
  async getMenu(@Param('id') restaurantId: string) {
    const restRes = await this.db.query(
      'SELECT id, name_ar, status FROM restaurants WHERE id = $1 AND status = $2',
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
