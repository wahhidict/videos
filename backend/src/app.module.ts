import { Module } from '@nestjs/common';
import { APP_GUARD } from '@nestjs/core';
import { DatabaseService } from './common/database.service';
import { JwtRbacGuard } from './common/guards/jwt-rbac.guard';
import { AdminController } from './modules/admin/admin.controller';
import { AuthController } from './modules/auth/auth.controller';
import { AuthService } from './modules/auth/auth.service';
import { DriverController } from './modules/driver/driver.controller';
import { FinancialEngineService } from './modules/finance/financial-engine.service';
import { HealthController } from './modules/health/health.controller';
import {
  EnvDrivenMapsAdapter,
  EnvDrivenOtpAdapter,
  EnvDrivenPushAdapter,
} from './modules/integrations/adapters';
import { OrdersController } from './modules/orders/orders.controller';
import { OrdersService } from './modules/orders/orders.service';
import { RestaurantsController } from './modules/restaurants/restaurants.controller';
import { MediaController } from './modules/media/media.controller';
import { MapsController } from './modules/integrations/maps.controller';
import { SupabaseMediaService } from './modules/media/supabase-media.service';

@Module({
  controllers: [
    HealthController,
    AuthController,
    OrdersController,
    RestaurantsController,
    MediaController,
    MapsController,
    DriverController,
    AdminController,
  ],
  providers: [
    DatabaseService,
    FinancialEngineService,
    AuthService,
    OrdersService,
    EnvDrivenMapsAdapter,
    EnvDrivenOtpAdapter,
    EnvDrivenPushAdapter,
    SupabaseMediaService,
    {
      provide: APP_GUARD,
      useClass: JwtRbacGuard,
    },
  ],
})
export class AppModule {}
