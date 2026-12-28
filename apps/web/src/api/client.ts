import { SupabaseWaselApiClient } from './supabase-client';
import { waselSupabaseDataSourceEnabled } from './supabase';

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

// Local development uses the Vite proxy; production defaults to the deployed WASEL API.
const API_ENV = (import.meta as any).env;
const API_BASE = API_ENV?.VITE_API_BASE_URL || (API_ENV?.PROD
  ? 'https://videos.ethiodeploy.app/api/v1'
  : '/api/v1');

class WaselApiClient {
  private static readonly SESSION_STORAGE_KEY = 'wasel.auth.session.v1';
  private session: AuthSession | null = this.readStoredSession();
  private refreshInFlight: Promise<AuthSession | null> | null = null;

  private readStoredSession(): AuthSession | null {
    if (typeof window === 'undefined') return null;
    try {
      const stored = window.localStorage.getItem(WaselApiClient.SESSION_STORAGE_KEY);
      if (!stored) return null;
      const parsed = JSON.parse(stored) as Partial<AuthSession>;
      if (
        typeof parsed.accessToken !== 'string' ||
        typeof parsed.refreshToken !== 'string' ||
        typeof parsed.userId !== 'string' ||
        typeof parsed.email !== 'string' ||
        !Array.isArray(parsed.roles)
      ) {
        window.localStorage.removeItem(WaselApiClient.SESSION_STORAGE_KEY);
        return null;
      }
      return parsed as AuthSession;
    } catch {
      return null;
    }
  }

  setSession(session: AuthSession | null) {
    this.session = session;
    if (typeof window === 'undefined') return;
    try {
      if (session) {
        window.localStorage.setItem(
          WaselApiClient.SESSION_STORAGE_KEY,
          JSON.stringify(session),
        );
      } else {
        window.localStorage.removeItem(WaselApiClient.SESSION_STORAGE_KEY);
      }
    } catch {
      // Continue in memory if browser storage is disabled or full.
    }
  }

  private notifySessionExpired() {
    if (typeof window !== 'undefined') {
      window.dispatchEvent(new Event('wasel:session-expired'));
    }
  }

  getSession(): AuthSession | null {
    return this.session;
  }

  async restoreSession(): Promise<AuthSession | null> {
    return this.session;
  }

  private refreshSession(): Promise<AuthSession | null> {
    if (this.refreshInFlight) return this.refreshInFlight;
    const currentSession = this.session;
    if (!currentSession?.refreshToken) return Promise.resolve(null);

    this.refreshInFlight = (async () => {
      try {
        const response = await fetch(`${API_BASE}/auth/refresh`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ refreshToken: currentSession.refreshToken }),
        });
        if (!response.ok) {
          if (
            (response.status === 401 || response.status === 403) &&
            this.session?.refreshToken === currentSession.refreshToken
          ) {
            this.setSession(null);
            this.notifySessionExpired();
          }
          return null;
        }
        const nextSession = (await response.json()) as AuthSession;
        // Do not overwrite a newer login/session established while refresh was in flight.
        if (this.session?.refreshToken === currentSession.refreshToken) {
          this.setSession(nextSession);
          return nextSession;
        }
        return this.session;
      } catch {
        // Network failures are temporary; retain the saved refresh token for the next request.
        return null;
      } finally {
        this.refreshInFlight = null;
      }
    })();
    return this.refreshInFlight;
  }

  private async request<T>(path: string, init: RequestInit = {}, retry = true): Promise<T> {
    const requestAccessToken = this.session?.accessToken;
    const headers: Record<string, string> = {
      'Content-Type': 'application/json',
      ...(init.headers as Record<string, string> | undefined),
    };
    if (requestAccessToken) {
      headers.Authorization = `Bearer ${requestAccessToken}`;
    }

    const res = await fetch(`${API_BASE}${path}`, { ...init, headers });
    if (res.status === 401 && retry && this.session?.refreshToken) {
      // Another parallel request may already have refreshed the access token.
      if (this.session.accessToken !== requestAccessToken) {
        return this.request<T>(path, init, false);
      }
      const refreshed = await this.refreshSession();
      if (refreshed?.accessToken) {
        return this.request<T>(path, init, false);
      }
    }

    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      const msg = Array.isArray(data.message) ? data.message.join('، ') : data.message;
      throw new Error(msg || `خطأ في الخادم (${res.status})`);
    }
    return data as T;
  }

  health() {
    return this.request<{ status: string; database: string }>('/health');
  }

  async requestPasswordReset(_email: string): Promise<void> {
    throw new Error('إعادة تعيين كلمة المرور متاحة عبر تسجيل الدخول الموحد في Supabase.');
  }

  async updatePassword(_password: string): Promise<void> {
    throw new Error('تغيير كلمة المرور متاح عبر تسجيل الدخول الموحد في Supabase.');
  }

  async login(email: string, password: string): Promise<AuthSession> {
    const data = await this.request<AuthSession>('/auth/login', {
      method: 'POST',
      body: JSON.stringify({ email, password }),
    });
    this.setSession(data);
    return data;
  }

  async register(input: {
    fullName: string;
    email: string;
    phone: string;
    password: string;
    role: 'CUSTOMER' | 'DRIVER' | 'RESTAURANT_OWNER';
  }): Promise<AuthSession> {
    const data = await this.request<AuthSession>('/auth/register', {
      method: 'POST',
      body: JSON.stringify(input),
    });
    this.setSession(data);
    return data;
  }

  async bootstrapSuperAdmin(input: {
    fullName?: string;
    email: string;
    phone?: string;
    password: string;
  }, bootstrapSecret: string): Promise<AuthSession> {
    const data = await this.request<AuthSession>('/auth/bootstrap-admin', {
      method: 'POST',
      headers: { 'x-bootstrap-admin-secret': bootstrapSecret },
      body: JSON.stringify({ ...input, fullName: input.fullName ?? '', phone: input.phone ?? '' }),
    });
    this.setSession(data);
    return data;
  }

  listRestaurants() {
    return this.request<any[]>('/restaurants');
  }

  listOrders() {
    return this.request<any[]>('/orders');
  }

  getDriverWallet() {
    return this.request<{ wallet: any; transactions: any[]; receivables: any[] }>('/driver/wallet');
  }

  setDriverOnline(isOnline: boolean) {
    return this.request('/driver/online-status', {
      method: 'PATCH',
      body: JSON.stringify({ isOnline }),
    });
  }

  getAdminAuditLogs() {
    return this.request<any[]>('/admin/audit-logs');
  }

  listUnlinkedProfiles(): Promise<any[]> {
    return Promise.resolve([]);
  }

  issueProfileInvite(_appUserId: string): Promise<never> {
    return Promise.reject(new Error('دعوات ربط الحساب متاحة بعد تفعيل مصدر Supabase.'));
  }

  assignDriver(orderId: string, driverId: string) {
    return this.request('/orders/' + orderId + '/assign-driver', {
      method: 'POST',
      body: JSON.stringify({ driverId }),
    });
  }

  getAdminKpis() {
    return this.request<any>('/admin/kpis');
  }

  getAdminServiceZones() {
    return this.request<any[]>('/admin/service-zones');
  }

  createAdminServiceZone(input: {
    cityName: string;
    nameAr: string;
    centerLat: number;
    centerLng: number;
    baseDeliveryFee: string;
    coveragePolygonGeoJson: string;
  }) {
    return this.request('/admin/service-zones', {
      method: 'POST',
      body: JSON.stringify(input),
    });
  }

  getAdminDrivers() {
    return this.request<any[]>('/admin/drivers');
  }

  getAdminReceivables() {
    return this.request<any[]>('/admin/receivables');
  }

  recordAdminSettlement(input: {
    restaurantId: string;
    driverId: string;
    receivableIds: string[];
    referenceNumber: string;
    notes: string;
  }) {
    return this.request('/admin/settlements', {
      method: 'POST',
      body: JSON.stringify(input),
    });
  }

  getAdminTopups() {
    return this.request<any[]>('/admin/topups');
  }

  reviewAdminTopup(topupId: string, approve: boolean, reason: string) {
    return this.request('/admin/topups/' + topupId + '/review', {
      method: 'PATCH',
      body: JSON.stringify({ approve, reason }),
    });
  }

  getAdminRestaurants() {
    return this.request<any[]>('/admin/restaurants');
  }

  getAdminRestaurantDetails(restaurantId: string) {
    return this.request<any>('/admin/restaurants/' + restaurantId + '/details');
  }

  deleteAdminRestaurant(restaurantId: string, password: string, reason: string) {
    return this.request('/admin/restaurants/' + restaurantId + '/delete', {
      method: 'POST',
      body: JSON.stringify({ password, reason }),
    });
  }

  updateAdminRestaurantLocation(restaurantId: string, lat: number, lng: number, reason: string) {
    return this.request('/admin/restaurants/' + restaurantId + '/location', {
      method: 'PATCH',
      body: JSON.stringify({ lat, lng, reason }),
    });
  }

  reviewAdminRestaurant(restaurantId: string, status: 'ACTIVE' | 'SUSPENDED', reason: string) {
    return this.request('/admin/restaurants/' + restaurantId + '/review', {
      method: 'PATCH',
      body: JSON.stringify({ status, reason }),
    });
  }

  reviewDriverVerification(driverId: string, isVerified: boolean, zoneId: string | null, reason: string) {
    return this.request('/admin/drivers/' + driverId + '/verification', {
      method: 'PATCH',
      body: JSON.stringify({ isVerified, zoneId, reason }),
    });
  }

  getAdminSettings() {
    return this.request<any>('/admin/settings');
  }

  updateAdminSettings(input: {
    lowBalanceWarningThreshold: string | null;
    driverOfferTimeoutSeconds?: number;
  }) {
    return this.request('/admin/settings', {
      method: 'PATCH',
      body: JSON.stringify(input),
    });
  }

  updateCommission(commissionRatePercent: string | null, reason: string) {
    return this.request('/admin/commission', {
      method: 'PATCH',
      body: JSON.stringify({ commissionRatePercent, reason }),
    });
  }
}

const legacyWaselApi = new WaselApiClient();
// No live fallback to NestJS: use Supabase exclusively, failing closed when
// public Supabase configuration is missing.
void legacyWaselApi;
export const waselApi = new SupabaseWaselApiClient();
