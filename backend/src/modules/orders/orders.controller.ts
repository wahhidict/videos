import { BadRequestException, Body, Controller, Get, Headers, Param, Patch, Post, Req } from '@nestjs/common';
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
  constructor(private readonly ordersService: OrdersService) {}

  @Get()
  list(@Req() req: { user: AuthenticatedPrincipal }) {
    return this.ordersService.listOrdersForPrincipal(req.user);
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
