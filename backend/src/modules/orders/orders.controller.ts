import { BadRequestException, Body, Controller, ForbiddenException, Get, Headers, NotFoundException, Param, Patch, Post, Req } from '@nestjs/common';
import { Type } from 'class-transformer';
import {
  IsArray,
  IsInt,
  IsNotEmpty,
  IsNumber,
  IsOptional,
  IsString,
  IsUUID,
  Min,
  Max,
  ValidateNested,
} from 'class-validator';
import { AuthenticatedPrincipal, Permissions, Roles } from '../../common/guards/jwt-rbac.guard';
import { OrdersService } from './orders.service';
import { DatabaseService } from '../../common/database.service';
import { EnvDrivenMapsAdapter } from '../integrations/adapters';

class OrderItemInputDto {
  @IsUUID() productId!: string;
  @IsInt() @Min(1) quantity!: number;
  @IsOptional() @IsArray() @IsUUID('4', { each: true }) selectedOptionIds?: string[];
  @IsOptional() @IsString() itemNotes?: string;
}

class CreateOrderDto {
  @IsUUID() restaurantId!: string;
  @IsUUID() zoneId!: string;
  @IsString() @IsNotEmpty() addressText!: string;
  @IsNumber() @Min(-90) @Max(90) lat!: number;
  @IsNumber() @Min(-180) @Max(180) lng!: number;
  @IsString() @IsNotEmpty() phone!: string;
  @IsOptional() @IsString() deliveryNotes?: string;
  @IsArray() @ValidateNested({ each: true }) @Type(() => OrderItemInputDto)
  items!: OrderItemInputDto[];
}

class TransitionOrderDto {
  @IsString() @IsNotEmpty() targetStatus!: string;
  @IsOptional() @IsString() reason?: string;
  @IsOptional() @IsInt() @Min(1) prepMinutes?: number;
}

class AssignDriverDto {
  @IsUUID() driverId!: string;
}

class CompleteDeliveryDto {
  @IsString() @IsNotEmpty() cashCollected!: string;
}

class DeclineDriverOfferDto {
  @IsString() @IsNotEmpty() reason!: string;
}

@Controller('orders')
export class OrdersController {
  constructor(
    private readonly ordersService: OrdersService,
    private readonly db: DatabaseService,
    private readonly maps: EnvDrivenMapsAdapter,
  ) {}

  @Get()
  list(@Req() req: { user: AuthenticatedPrincipal }) {
    return this.ordersService.listOrdersForPrincipal(req.user);
  }

  @Get(':id/driver-location')
  async getDriverLocation(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') orderId: string,
  ) {
    const result = await this.db.query<{
      customer_id: string;
      restaurant_id: string;
      driver_id: string | null;
      status: string;
      destination_lat: number;
      destination_lng: number;
    }>(
      `SELECT customer_id, restaurant_id, driver_id, status,
              ST_Y(delivery_location::geometry) AS destination_lat,
              ST_X(delivery_location::geometry) AS destination_lng
         FROM orders WHERE id = $1`,
      [orderId],
    );
    const order = result.rows[0];
    if (!order) throw new NotFoundException('الطلب غير موجود.');
    const isAdmin = req.user.roles.some((role) => role === 'ADMIN' || role === 'SUPER_ADMIN');
    const isCustomer = req.user.roles.includes('CUSTOMER') && order.customer_id === req.user.userId;
    const isDriver = req.user.roles.includes('DRIVER') && order.driver_id === req.user.userId;
    const isRestaurant = (req.user.roles.includes('RESTAURANT_OWNER') ||
      req.user.roles.includes('RESTAURANT_STAFF')) && req.user.restaurantId === order.restaurant_id;
    if (!isAdmin && !isCustomer && !isDriver && !isRestaurant) {
      throw new ForbiddenException('لا تملك صلاحية الاطلاع على موقع هذا الطلب.');
    }
    if (!order.driver_id || !['DRIVER_ASSIGNED', 'DRIVER_ACCEPTED', 'PICKED_UP', 'ON_THE_WAY'].includes(order.status)) {
      return { available: false, reason: 'DRIVER_NOT_TRACKABLE' };
    }
    const locationResult = await this.db.query<{
      lat: number;
      lng: number;
      recorded_at: Date;
    }>(
      `SELECT ST_Y(location::geometry) AS lat,
              ST_X(location::geometry) AS lng, recorded_at
         FROM driver_locations
        WHERE driver_id = $1
        ORDER BY recorded_at DESC
        LIMIT 1`,
      [order.driver_id],
    );
    const latest = locationResult.rows[0];
    if (!latest) return { available: false, reason: 'NO_LOCATION_YET' };
    const ageSeconds = Math.max(0, Math.floor((Date.now() - new Date(latest.recorded_at).getTime()) / 1000));
    const isFresh = ageSeconds <= 90;
    let route: { distanceMeters: number; durationSeconds: number; coordinates: number[][] } | null = null;
    if (isFresh) {
      try {
        route = await this.maps.getDrivingRoute(
          { lat: Number(latest.lat), lng: Number(latest.lng) },
          { lat: Number(order.destination_lat), lng: Number(order.destination_lng) },
        );
      } catch {
        // Keep GPS available even while the optional routing provider is offline.
      }
    }
    return {
      available: isFresh,
      stale: !isFresh,
      ageSeconds,
      driver: { lat: Number(latest.lat), lng: Number(latest.lng) },
      destination: {
        lat: Number(order.destination_lat),
        lng: Number(order.destination_lng),
      },
      route,
    };
  }

  @Roles('CUSTOMER')
  @Post()
  create(
    @Req() req: { user: AuthenticatedPrincipal },
    @Body() body: CreateOrderDto,
    @Headers('idempotency-key') idempotencyKey?: string,
  ) {
    if (!idempotencyKey || !/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(idempotencyKey)) {
      throw new BadRequestException('مفتاح منع تكرار الطلب مطلوب ويجب أن يكون UUID v4 صالحاً.');
    }
    return this.ordersService.createOrder(req.user.userId, body, idempotencyKey.toLowerCase());
  }

  @Roles('CUSTOMER', 'RESTAURANT_OWNER', 'RESTAURANT_STAFF', 'DRIVER', 'ADMIN', 'SUPER_ADMIN')
  @Permissions('ORDER_MANAGE')
  @Patch(':id/status')
  transition(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') id: string,
    @Body() body: TransitionOrderDto,
  ) {
    return this.ordersService.transitionStatus(
      req.user,
      id,
      body.targetStatus,
      body.reason,
      body.prepMinutes,
    );
  }

  @Roles('ADMIN', 'SUPER_ADMIN')
  @Post(':id/assign-driver')
  assignDriver(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') id: string,
    @Body() body: AssignDriverDto,
  ) {
    return this.ordersService.assignDriver(req.user, id, body.driverId);
  }

  @Roles('DRIVER')
  @Post(':id/decline-driver-offer')
  declineDriverOffer(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') id: string,
    @Body() body: DeclineDriverOfferDto,
  ) {
    return this.ordersService.declineDriverOffer(req.user, id, body.reason);
  }

  @Roles('DRIVER')
  @Post(':id/complete-delivery')
  completeDelivery(
    @Req() req: { user: AuthenticatedPrincipal },
    @Param('id') id: string,
    @Body() body: CompleteDeliveryDto,
  ) {
    return this.ordersService.completeDelivery(req.user, id, body.cashCollected);
  }
}
