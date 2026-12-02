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
  private session: AuthSession | null = null;

  setSession(session: AuthSession | null) {
    this.session = session;
  }

  getSession(): AuthSession | null {
    return this.session;
  }

  private async request<T>(path: string, init: RequestInit = {}, retry = true): Promise<T> {
    const headers: Record<string, string> = {
      'Content-Type': 'application/json',
      ...(init.headers as Record<string, string> | undefined),
    };
    if (this.session?.accessToken) {
      headers.Authorization = `Bearer ${this.session.accessToken}`;
    }

    const res = await fetch(`${API_BASE}${path}`, { ...init, headers });
    if (res.status === 401 && retry && this.session?.refreshToken) {
      const refreshed = await fetch(`${API_BASE}/auth/refresh`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ refreshToken: this.session.refreshToken }),
      });
      if (refreshed.ok) {
        const nextSession = (await refreshed.json()) as AuthSession;
        this.session = nextSession;
        return this.request<T>(path, init, false);
      }
      this.session = null;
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

  async login(email: string, password: string): Promise<AuthSession> {
    const data = await this.request<AuthSession>('/auth/login', {
      method: 'POST',
      body: JSON.stringify({ email, password }),
    });
    this.session = data;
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
    this.session = data;
    return data;
  }

  async bootstrapSuperAdmin(input: {
    fullName: string;
    email: string;
    phone: string;
    password: string;
  }, bootstrapSecret: string): Promise<AuthSession> {
    const data = await this.request<AuthSession>('/auth/bootstrap-admin', {
      method: 'POST',
      headers: { 'x-bootstrap-admin-secret': bootstrapSecret },
      body: JSON.stringify(input),
    });
    this.session = data;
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

export const waselApi = new WaselApiClient();
