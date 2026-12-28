import { SupabaseWaselApiClient } from './supabase-client';

export type UserRole =
  | 'CUSTOMER'
  | 'DRIVER'
  | 'RESTAURANT_OWNER'
  | 'RESTAURANT_STAFF'
  | 'ADMIN'
  | 'SUPER_ADMIN';

export interface AuthSession {
  accessToken: string;
  refreshToken: string;
  userId: string;
  email: string;
  roles: UserRole[];
}

// Supabase is the only live data source. No REST/NestJS or EthioDeploy
// fallback exists in the browser client.
export const waselApi = new SupabaseWaselApiClient();
