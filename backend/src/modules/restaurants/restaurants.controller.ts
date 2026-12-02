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
import { IsBoolean, IsNotEmpty, IsNumber, IsOptional, IsString, IsUUID, Min } from 'class-validator';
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

@Controller('restaurants')
export class RestaurantsController {
  constructor(private readonly db: DatabaseService) {}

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
    const restRes = await this.db.query('SELECT id, name_ar, status FROM restaurants WHERE id = $1', [
      restaurantId,
    ]);
    if (!restRes.rows[0]) throw new NotFoundException('المطعم غير موجود.');

    const categories = await this.db.query(
      'SELECT * FROM categories WHERE restaurant_id = $1 ORDER BY sort_order ASC',
      [restaurantId],
    );
    const products = await this.db.query(
      'SELECT * FROM products WHERE restaurant_id = $1 AND is_deleted = FALSE ORDER BY created_at ASC',
      [restaurantId],
    );
    return {
      restaurant: restRes.rows[0],
      categories: categories.rows,
      products: products.rows,
    };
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
