import {
  CanActivate,
  ExecutionContext,
  ForbiddenException,
  Injectable,
  InternalServerErrorException,
  SetMetadata,
  UnauthorizedException,
} from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import * as jwt from 'jsonwebtoken';
import { DatabaseService } from '../database.service';

export type UserRole =
  | 'CUSTOMER'
  | 'DRIVER'
  | 'RESTAURANT_OWNER'
  | 'RESTAURANT_STAFF'
  | 'ADMIN'
  | 'SUPER_ADMIN';

export interface AuthenticatedPrincipal {
  userId: string;
  email: string;
  roles: UserRole[];
  restaurantId: string | null;
  staffPermissions: string[];
}

export const ROLES_KEY = 'wasel_roles';
export const PERMISSIONS_KEY = 'wasel_permissions';
export const PUBLIC_ROUTE_KEY = 'wasel_public';

export const Roles = (...roles: UserRole[]) => SetMetadata(ROLES_KEY, roles);
export const Permissions = (...perms: string[]) => SetMetadata(PERMISSIONS_KEY, perms);
export const Public = () => SetMetadata(PUBLIC_ROUTE_KEY, true);

@Injectable()
export class JwtRbacGuard implements CanActivate {
  constructor(
    private readonly reflector: Reflector,
    private readonly db: DatabaseService,
  ) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const isPublic = this.reflector.getAllAndOverride<boolean>(PUBLIC_ROUTE_KEY, [
      context.getHandler(),
      context.getClass(),
    ]);
    if (isPublic) return true;

    const request = context.switchToHttp().getRequest();
    const authHeader: string | undefined = request.headers['authorization'];
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      throw new UnauthorizedException('رمز المصادقة (Bearer Token) مفقود.');
    }

    const token = authHeader.slice(7).trim();
    const secret = process.env.JWT_ACCESS_SECRET;
    if (!secret) {
      throw new InternalServerErrorException('إعدادات المصادقة غير مكتملة على الخادم.');
    }

    let payload: { sub: string; email: string };
    try {
      payload = jwt.verify(token, secret) as { sub: string; email: string };
    } catch {
      throw new UnauthorizedException('جلسة الدخول منتهية أو غير صالحة.');
    }

    const userRes = await this.db.query<{
      id: string;
      email: string;
      is_active: boolean;
      roles: UserRole[] | null;
    }>(
      `SELECT u.id, u.email, u.is_active,
              ARRAY_AGG(r.code) FILTER (WHERE r.code IS NOT NULL) AS roles
         FROM users u
         LEFT JOIN user_roles ur ON ur.user_id = u.id
         LEFT JOIN roles r ON r.id = ur.role_id
        WHERE u.id = $1
        GROUP BY u.id`,
      [payload.sub],
    );

    const user = userRes.rows[0];
    if (!user || !user.is_active) {
      throw new UnauthorizedException('الحساب غير موجود أو موقوف.');
    }

    const roles: UserRole[] = user.roles ?? [];
    let restaurantId: string | null = null;
    let staffPermissions: string[] = [];

    if (roles.includes('RESTAURANT_OWNER')) {
      const ownRes = await this.db.query<{ id: string }>(
        'SELECT id FROM restaurants WHERE owner_user_id = $1 LIMIT 1',
        [user.id],
      );
      restaurantId = ownRes.rows[0]?.id ?? null;
    } else if (roles.includes('RESTAURANT_STAFF')) {
      const staffRes = await this.db.query<{
        restaurant_id: string;
        permissions_json: string[];
        is_active: boolean;
      }>(
        'SELECT restaurant_id, permissions_json, is_active FROM restaurant_staff WHERE user_id = $1 LIMIT 1',
        [user.id],
      );
      const staff = staffRes.rows[0];
      if (!staff || !staff.is_active) {
        throw new ForbiddenException('صلاحية موظف المطعم معطلة.');
      }
      restaurantId = staff.restaurant_id;
      staffPermissions = Array.isArray(staff.permissions_json) ? staff.permissions_json : [];
    }

    const principal: AuthenticatedPrincipal = {
      userId: user.id,
      email: user.email,
      roles,
      restaurantId,
      staffPermissions,
    };
    request.user = principal;

    const requiredRoles = this.reflector.getAllAndOverride<UserRole[]>(ROLES_KEY, [
      context.getHandler(),
      context.getClass(),
    ]);
    if (requiredRoles && requiredRoles.length > 0) {
      const hasRole = requiredRoles.some((role) => roles.includes(role));
      if (!hasRole) {
        throw new ForbiddenException('لا تملك الصلاحية لتنفيذ هذا الإجراء.');
      }
    }

    const requiredPerms = this.reflector.getAllAndOverride<string[]>(PERMISSIONS_KEY, [
      context.getHandler(),
      context.getClass(),
    ]);
    if (requiredPerms && requiredPerms.length > 0 && roles.includes('RESTAURANT_STAFF') && !roles.includes('RESTAURANT_OWNER')) {
      const hasAllPerms = requiredPerms.every((p) => staffPermissions.includes(p));
      if (!hasAllPerms) {
        throw new ForbiddenException('حساب الموظف يفتقر للصلاحية المطلوبة لهذه العملية.');
      }
    }

    return true;
  }
}

export function assertRestaurantIsolation(
  principal: AuthenticatedPrincipal,
  targetRestaurantId: string,
): void {
  if (principal.roles.includes('ADMIN') || principal.roles.includes('SUPER_ADMIN')) {
    return;
  }
  if (!principal.restaurantId || principal.restaurantId !== targetRestaurantId) {
    throw new ForbiddenException('ممنوع الوصول إلى بيانات أو طلبات مطعم آخر.');
  }
}
