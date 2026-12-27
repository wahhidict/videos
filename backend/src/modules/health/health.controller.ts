import { Controller, Get } from '@nestjs/common';
import { DatabaseService } from '../../common/database.service';
import { Public } from '../../common/guards/jwt-rbac.guard';

@Controller('health')
export class HealthController {
  constructor(private readonly db: DatabaseService) {}

  @Public()
  @Get()
  async check() {
    await this.db.query('SELECT 1 AS ok');
    return {
      status: 'ok',
      service: 'wasel-api',
      database: 'connected',
      timestamp: new Date().toISOString(),
    };
  }
}
