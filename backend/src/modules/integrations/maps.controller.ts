import { Controller, Get, Query } from '@nestjs/common';
import { Type } from 'class-transformer';
import { IsNumber, Max, Min } from 'class-validator';
import { EnvDrivenMapsAdapter } from '../integrations/adapters';

class RouteQueryDto {
  @Type(() => Number) @IsNumber() @Min(-90) @Max(90)
  fromLat!: number;

  @Type(() => Number) @IsNumber() @Min(-180) @Max(180)
  fromLng!: number;

  @Type(() => Number) @IsNumber() @Min(-90) @Max(90)
  toLat!: number;

  @Type(() => Number) @IsNumber() @Min(-180) @Max(180)
  toLng!: number;
}

@Controller('maps')
export class MapsController {
  constructor(private readonly maps: EnvDrivenMapsAdapter) {}

  @Get('route')
  async getRoute(@Query() query: RouteQueryDto) {
    const route = await this.maps.getDrivingRoute(
      { lat: query.fromLat, lng: query.fromLng },
      { lat: query.toLat, lng: query.toLng },
    );
    return {
      provider: 'OSRM-compatible',
      profile: 'driving',
      ...route,
    };
  }
}
