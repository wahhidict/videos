import {
  BadRequestException,
  Body,
  Controller,
  NotFoundException,
  Param,
  Post,
  Req,
} from '@nestjs/common';
import { IsInt, IsString, IsIn, Min, Max, Matches } from 'class-validator';
import { DatabaseService } from '../../common/database.service';
import {
  assertRestaurantIsolation,
  AuthenticatedPrincipal,
  Permissions,
  Roles,
} from '../../common/guards/jwt-rbac.guard';
import { CloudinaryMediaService } from './cloudinary-media.service';

class CreateProductImageUploadDto {
  @IsString()
  @IsIn(['image/jpeg', 'image/png', 'image/webp'])
  contentType!: string;

  @IsInt()
  @Min(1)
  @Max(8 * 1024 * 1024)
  size!: number;
}

class ConfirmProductImageUploadDto {
  @IsString()
  @Matches(/^wasel_[0-9a-f-]{36}_[0-9a-f-]{36}_[0-9a-f-]{36}$/i)
  publicId!: string;

  @IsInt()
  @Min(1)
  version!: number;

  @IsString()
  @Matches(/^[0-9a-f]{40}$/i)
  signature!: string;
}

@Controller('restaurants')
export class MediaController {
  constructor(
    private readonly db: DatabaseService,
    private readonly media: CloudinaryMediaService,
  ) {}

  @Roles('RESTAURANT_OWNER', 'RESTAURANT_STAFF')
  @Permissions('MENU_MANAGE')
  @Post(':id/products/:productId/image-upload')
  async createProductImageUpload(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') restaurantId: string,
    @Param('productId') productId: string,
    @Body() body: CreateProductImageUploadDto,
  ) {
    assertRestaurantIsolation(req.user, restaurantId);
    const product = await this.db.query(
      'SELECT id FROM products WHERE id = $1 AND restaurant_id = $2 AND is_deleted = FALSE',
      [productId, restaurantId],
    );
    if (!product.rows[0]) throw new NotFoundException('الصنف غير موجود ضمن هذا المطعم.');
    return this.media.createProductUpload(
      restaurantId,
      productId,
      body.contentType,
      body.size,
    );
  }

  @Roles('RESTAURANT_OWNER', 'RESTAURANT_STAFF')
  @Permissions('MENU_MANAGE')
  @Post(':id/products/:productId/image-complete')
  async completeProductImageUpload(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') restaurantId: string,
    @Param('productId') productId: string,
    @Body() body: ConfirmProductImageUploadDto,
  ) {
    assertRestaurantIsolation(req.user, restaurantId);
    const product = await this.db.query(
      'SELECT id FROM products WHERE id = $1 AND restaurant_id = $2 AND is_deleted = FALSE',
      [productId, restaurantId],
    );
    if (!product.rows[0]) throw new NotFoundException('الصنف غير موجود ضمن هذا المطعم.');

    const confirmed = await this.media.confirmProductUpload(
      body.publicId,
      body.version,
      body.signature,
      restaurantId,
      productId,
    );
    const inserted = await this.db.query(
      `INSERT INTO product_images (product_id, image_url, sort_order)
       VALUES (
         $1,
         $2,
         COALESCE((SELECT MAX(sort_order) + 1 FROM product_images WHERE product_id = $1), 0)
       )
       RETURNING id, image_url, sort_order`,
      [productId, confirmed.imageUrl],
    );
    if (!inserted.rows[0]) throw new BadRequestException('تعذر حفظ رابط الصورة.');
    return inserted.rows[0];
  }
}
