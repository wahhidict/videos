import type { AuthSession, UserRole } from './client';
import { waselSupabase } from './supabase';
import { mapAdminTopupRecord } from './admin-topup-mapper.mjs';

type Row = Record<string, any>;

function client() {
  if (!waselSupabase) throw new Error('إعداد اتصال Supabase غير مكتمل.');
  return waselSupabase as any;
}

function fail(error: any, fallback: string): never {
  const message = error?.message || error?.details || error?.hint;
  throw new Error(typeof message === 'string' ? message : fallback);
}

function numberOf(value: unknown): number {
  const n = Number(value ?? 0);
  return Number.isFinite(n) ? n : 0;
}

const allowedRoles = new Set<UserRole>([
  'CUSTOMER','DRIVER','RESTAURANT_OWNER','RESTAURANT_STAFF','ADMIN','SUPER_ADMIN',
]);

function sessionFrom(session: any): AuthSession | null {
  if (!session?.access_token || !session?.user?.id) return null;
  const user = session.user;
  const appId = user.app_metadata?.app_user_id || user.id;
  const rolePriority: UserRole[] = [
    'SUPER_ADMIN', 'ADMIN', 'DRIVER',
    'RESTAURANT_OWNER', 'RESTAURANT_STAFF', 'CUSTOMER',
  ];
  const roles = Array.isArray(user.app_metadata?.roles)
    ? user.app_metadata.roles
        .filter((role: unknown): role is UserRole =>
          typeof role === 'string' && allowedRoles.has(role as UserRole))
        .sort((a: UserRole, b: UserRole) =>
          rolePriority.indexOf(a) - rolePriority.indexOf(b))
    : [];
  return {
    accessToken: session.access_token,
    refreshToken: session.refresh_token || '',
    userId: appId,
    email: user.email || '',
    roles,
  };
}

function requireAdmin(session: AuthSession | null) {
  if (!session || !session.roles.some(role => role === 'ADMIN' || role === 'SUPER_ADMIN')) {
    throw new Error('هذه العملية متاحة للإدارة فقط.');
  }
}

async function appUserId(): Promise<string> {
  const { data, error } = await client().auth.getUser();
  if (error) fail(error, 'تعذر التحقق من الحساب.');
  const id = data?.user?.app_metadata?.app_user_id || data?.user?.id;
  if (typeof id !== 'string') throw new Error('تعذر تحديد ملف المستخدم.');
  return id;
}

async function rows(table: string, query: (q: any) => any): Promise<Row[]> {
  const q = query(client().from(table));
  const { data, error } = await q;
  if (error) fail(error, `تعذر قراءة ${table}.`);
  return (data || []) as Row[];
}

async function one(table: string, query: (q: any) => any): Promise<Row | null> {
  const q = query(client().from(table));
  const { data, error } = await q;
  if (error && error.code !== 'PGRST116') fail(error, `تعذر قراءة ${table}.`);
  return (data || null) as Row | null;
}

async function invokeRpc(name: string, params: Row) {
  const { data, error } = await client().rpc(name, params);
  if (error) fail(error, `تعذر تنفيذ العملية ${name}.`);
  return data;
}

export class SupabaseWaselApiClient {
  private snapshot: AuthSession | null = null;

  constructor() {
    if (waselSupabase) {
      waselSupabase.auth.onAuthStateChange((event, session) => {
        this.snapshot = sessionFrom(session);
        if (typeof window !== 'undefined') {
          if (event === 'PASSWORD_RECOVERY') {
            window.dispatchEvent(new Event('wasel:password-recovery'));
          }
          window.dispatchEvent(new Event('wasel:auth-state'));
          if (!session) window.dispatchEvent(new Event('wasel:session-expired'));
        }
      });
    }
  }

  getSession(): AuthSession | null {
    return this.snapshot;
  }

  async restoreSession(): Promise<AuthSession | null> {
    const { data, error } = await client().auth.getSession();
    if (error) fail(error, 'تعذر استعادة جلسة الدخول.');
    this.snapshot = sessionFrom(data.session);
    if (this.snapshot) {
      const { data: userData, error: userError } = await client().auth.getUser();
      if (userError) {
        this.snapshot = null;
        return null;
      }
      const user = userData.user;
      const session = data.session;
      this.snapshot = sessionFrom({ ...session, user });
    }
    if (this.snapshot && this.snapshot.roles.length === 0) {
      await client().auth.signOut();
      this.snapshot = null;
    }
    return this.snapshot;
  }

  setSession(session: AuthSession | null) {
    if (session === null) {
      this.snapshot = null;
      void client().auth.signOut();
    } else {
      this.snapshot = session;
    }
  }

  async health() {
    const { error } = await client().from('restaurants').select('id').limit(1);
    if (error) fail(error, 'تعذر الاتصال بقاعدة Supabase.');
    return { status: 'ok', database: 'connected' };
  }

  async requestPasswordReset(email: string): Promise<void> {
    const { error } = await client().auth.resetPasswordForEmail(email.trim().toLowerCase());
    if (error) fail(error, 'تعذر إرسال رابط إعادة تعيين كلمة المرور.');
  }

  async updatePassword(password: string): Promise<void> {
    if (password.length < 8) throw new Error('كلمة المرور يجب ألا تقل عن 8 أحرف.');
    const { error } = await client().auth.updateUser({ password });
    if (error) fail(error, 'تعذر تحديث كلمة المرور.');
  }

  async login(email: string, password: string): Promise<AuthSession> {
    const { data, error } = await client().auth.signInWithPassword({
      email: email.trim().toLowerCase(), password,
    });
    if (error) fail(error, 'تعذر تسجيل الدخول.');
    const mapped = sessionFrom(data.session);
    if (!mapped) throw new Error('الحساب غير مفعّل أو لم تكتمل جلسة الدخول.');
    if (mapped.roles.length === 0) {
      await client().auth.signOut();
      throw new Error('لم يتم ربط هذا الحساب بدور في واصل. اطلب دعوة ربط من الإدارة.');
    }
    this.snapshot = mapped;
    return mapped;
  }

  async register(input: {
    fullName: string; email: string; phone: string; password: string;
    role: 'CUSTOMER' | 'DRIVER' | 'RESTAURANT_OWNER';
    restaurantName?: string; restaurantAddress?: string;
  }): Promise<AuthSession> {
    const { data, error } = await client().functions.invoke('wasel-public-signup', {
      body: {
        fullName: input.fullName.trim(),
        email: input.email.trim().toLowerCase(),
        phone: input.phone.trim(),
        password: input.password,
        role: input.role,
        restaurantName: input.restaurantName?.trim(),
        restaurantAddress: input.restaurantAddress?.trim(),
      },
    });
    if (error) fail(error, 'تعذر إنشاء الحساب.');
    if (!data || data.created !== true) throw new Error('تعذر إنشاء حساب واصل.');
    const { data: signedIn, error: signInError } = await client().auth.signInWithPassword({
      email: input.email.trim().toLowerCase(),
      password: input.password,
    });
    if (signInError) fail(signInError, 'تم إنشاء الحساب لكن تعذر تسجيل الدخول تلقائياً.');
    const mapped = sessionFrom(signedIn.session);
    if (!mapped || mapped.roles.length === 0) {
      await client().auth.signOut();
      throw new Error('تم إنشاء الحساب لكن لم يظهر دور واصل في الجلسة.');
    }
    this.snapshot = mapped;
    return mapped;
  }

  async bootstrapSuperAdmin(input: {
    email: string; password: string;
  }, bootstrapSecret: string): Promise<AuthSession> {
    // First-admin setup must use the existing, verified Auth account.
    // Never auto-sign-up here: that could create a duplicate identity/profile.
    const { data: signIn, error: signInError } = await client().auth.signInWithPassword({
      email: input.email.trim().toLowerCase(),
      password: input.password,
    });
    if (signInError || !signIn.session) {
      fail(signInError || new Error('تعذر فتح جلسة الحساب الحالي.'), 'سجّل الدخول ببيانات حسابك الحالي الموثّق قبل تهيئة المدير.');
    }

    const { error: claimError } = await client().functions.invoke(
      'wasel-bootstrap-admin',
      { body: { bootstrapToken: bootstrapSecret } },
    );
    if (claimError) fail(claimError, 'تعذر تفعيل المدير الأعلى. تحقق من الرمز وصلاحية البريد.');

    const { data: refreshed, error: refreshError } = await client().auth.refreshSession();
    if (refreshError) fail(refreshError, 'تم التفعيل لكن تعذر تحديث جلسة الدخول. سجّل الدخول مجدداً.');
    const mapped = sessionFrom(refreshed.session);
    if (!mapped || !mapped.roles.includes('SUPER_ADMIN')) {
      throw new Error('تم تنفيذ طلب التهيئة، لكن دور المدير الأعلى لم يظهر في الجلسة. سجّل الخروج ثم الدخول.');
    }
    this.snapshot = mapped;
    return mapped;
  }

  async listRestaurants() {
    return rows('restaurants', q => q
      .select('id,name_ar,description_ar,delivery_fee,delivery_fee_paid_by,status,is_temporarily_closed')
      .eq('status','ACTIVE').is('deleted_at',null).order('name_ar'));
  }

  async listOrders() {
    return rows('orders', q => q
      .select('id,order_number,status,food_amount_f,delivery_fee_d,delivery_fee_paid_by,total_customer_due,created_at,zone_id,driver_id,is_commission_deducted,is_delivery_completed')
      .order('created_at',{ascending:false}).limit(200));
  }

  async getDriverWallet() {
    const driverId = await appUserId();
    const [wallet, transactions, receivables] = await Promise.all([
      one('driver_wallets',q=>q.select('*').eq('driver_id',driverId).maybeSingle()),
      rows('wallet_transactions',q=>q.select('*').eq('driver_id',driverId).order('created_at',{ascending:false}).limit(100)),
      rows('driver_receivables',q=>q.select('*').eq('driver_id',driverId).order('created_at',{ascending:false}).limit(100)),
    ]);
    return { wallet, transactions, receivables };
  }

  async setDriverOnline(isOnline: boolean) {
    return invokeRpc('wasel_set_driver_online',{p_is_online:isOnline});
  }

  async getAdminAuditLogs() {
    requireAdmin(this.snapshot);
    return rows('audit_logs',q=>q.select('*').order('created_at',{ascending:false}).limit(100));
  }

  async assignDriver(orderId: string, driverId: string) {
    requireAdmin(this.snapshot);
    return invokeRpc('wasel_assign_driver',{p_order_id:orderId,p_driver_id:driverId});
  }

  async getAdminKpis() {
    requireAdmin(this.snapshot);
    const [aggregate, commission] = await Promise.all([
      invokeRpc('wasel_admin_dashboard_kpis', {}),
      one('commission_settings',q=>q.select('commission_rate_percent').eq('id',1).maybeSingle()),
    ]);
    return {
      ...(aggregate || {}),
      commissionRatePercent: commission?.commission_rate_percent ?? null,
    };
  }

  async listUnlinkedProfiles() {
    requireAdmin(this.snapshot);
    return invokeRpc('wasel_admin_list_unlinked_profiles', {}) as Promise<Row[]>;
  }

  async issueProfileInvite(appUserId: string) {
    requireAdmin(this.snapshot);
    const { data, error } = await client().functions.invoke(
      'wasel-issue-profile-invite',
      { body: { appUserId } },
    );
    if (error) fail(error, 'تعذر إصدار دعوة ربط الحساب.');
    if (!data || data.issued !== true || typeof data.inviteToken !== 'string') {
      throw new Error('استجابة دعوة الحساب غير صالحة.');
    }
    return data as {
      issued: true;
      appUserId: string;
      email: string;
      expiresAt: string;
      inviteToken: string;
    };
  }

  async claimPreprovisionedProfile(inviteToken: string) {
    if (!/^[0-9a-f]{64}$/i.test(inviteToken.trim())) {
      throw new Error('رمز دعوة ربط الحساب غير صالح.');
    }
    const result = await invokeRpc('claim_preprovisioned_wasel_profile', {
      p_invite_token: inviteToken.trim(),
    }) as Row;
    if (result?.claimed !== true || typeof result.app_user_id !== 'string') {
      throw new Error('لم يتم ربط ملف المستخدم.');
    }

    // The database updates server-controlled app_metadata during the claim.
    // Refresh the JWT before the client relies on the newly assigned roles.
    const { data, error } = await client().auth.refreshSession();
    if (error) fail(error, 'تم ربط الحساب لكن تعذر تحديث جلسة الدخول. سجّل الدخول مجدداً.');
    const mapped = sessionFrom(data.session);
    if (!mapped || mapped.userId !== result.app_user_id) {
      throw new Error('تم تنفيذ الربط، لكن تعذر تأكيد هوية ملف المستخدم بعد تحديث الجلسة.');
    }
    const returnedRoles = Array.isArray(result.roles) ? result.roles : [];
    if (!returnedRoles.every((role: unknown) => mapped.roles.includes(role as UserRole))) {
      throw new Error('تم ربط الحساب لكن صلاحيات الجلسة لم تتحدث بشكل صحيح.');
    }
    this.snapshot = mapped;
    return { ...result, session: mapped };
  }

  async getAdminServiceZones() {
    requireAdmin(this.snapshot);
    return rows('service_zones',q=>q.select('id,city_name,name_ar,base_delivery_fee,is_active,coverage_polygon').order('city_name'))
      .then(items=>items.map(z=>({...z,has_coverage_polygon:z.coverage_polygon!==null})));
  }

  async createAdminServiceZone(input: {
    cityName: string; nameAr: string; centerLat: number; centerLng: number;
    baseDeliveryFee: string; coveragePolygonGeoJson: string;
  }) {
    requireAdmin(this.snapshot);
    return invokeRpc('wasel_admin_upsert_service_zone',{
      p_zone_id:null,p_city_name:input.cityName,p_name_ar:input.nameAr,
      p_center_lat:input.centerLat,p_center_lng:input.centerLng,
      p_base_delivery_fee:numberOf(input.baseDeliveryFee),
      p_polygon_geojson:input.coveragePolygonGeoJson,p_is_active:true,
    });
  }

  async getAdminDrivers() {
    requireAdmin(this.snapshot);
    const profiles = await rows('driver_profiles',q=>q.select('*'));
    const ids = profiles.map(x=>x.user_id);
    if (!ids.length) return [];
    const [users,wallets,zones] = await Promise.all([
      rows('users',q=>q.select('id,full_name,email,phone,is_active,is_verified,is_test_account').in('id',ids)),
      rows('driver_wallets',q=>q.select('driver_id,prepaid_balance_p,total_cash_collected,total_commissions_deducted').in('driver_id',ids)),
      rows('service_zones',q=>q.select('id,name_ar,city_name').in('id',profiles.map(x=>x.zone_id).filter(Boolean))),
    ]);
    return profiles.map(profile=>{
      const user=users.find(x=>x.id===profile.user_id)||{};
      const wallet=wallets.find(x=>x.driver_id===profile.user_id)||{};
      const zone=zones.find(x=>x.id===profile.zone_id)||{};
      return {id:profile.user_id,...user,...profile,...wallet,zone_name_ar:zone.name_ar||null};
    });
  }

  async getAdminReceivables() {
    requireAdmin(this.snapshot);
    const receivables=await rows('driver_receivables',q=>q.select('*').eq('status','UNPAID').order('created_at'));
    if(!receivables.length)return [];
    const restaurantIds=[...new Set(receivables.map(x=>x.restaurant_id))];
    const driverIds=[...new Set(receivables.map(x=>x.driver_id))];
    const orderIds=receivables.map(x=>x.order_id);
    const [restaurants,users,orders]=await Promise.all([
      rows('restaurants',q=>q.select('id,name_ar').in('id',restaurantIds)),
      rows('users',q=>q.select('id,full_name,phone').in('id',driverIds)),
      rows('orders',q=>q.select('id,order_number').in('id',orderIds)),
    ]);
    return receivables.map(r=>({
      ...r,
      restaurant_name:restaurants.find(x=>x.id===r.restaurant_id)?.name_ar||'',
      driver_name:users.find(x=>x.id===r.driver_id)?.full_name||'',
      driver_phone:users.find(x=>x.id===r.driver_id)?.phone||'',
      order_number:orders.find(x=>x.id===r.order_id)?.order_number||'',
    }));
  }

  async recordAdminSettlement(input:{
    restaurantId:string;driverId:string;receivableIds:string[];
    referenceNumber:string;notes:string;
  }){
    requireAdmin(this.snapshot);
    return invokeRpc('wasel_record_restaurant_settlement',{
      p_restaurant_id:input.restaurantId,p_driver_id:input.driverId,
      p_receivable_ids:input.receivableIds,p_reference_number:input.referenceNumber,
      p_notes:input.notes,
    });
  }

  async getAdminTopups(){
    requireAdmin(this.snapshot);
    const topups=await rows('topup_requests',q=>q.select('*').order('created_at',{ascending:false}));
    if(!topups.length)return [];
    const ids=topups.map(x=>x.id), drivers=[...new Set(topups.map(x=>x.driver_id))];
    const [proofs,users]=await Promise.all([
      rows('topup_proofs',q=>q.select('*').in('topup_request_id',ids)),
      rows('users',q=>q.select('id,full_name,phone,email').in('id',drivers)),
    ]);
    return Promise.all(topups.map(async t=>{
      const proof=proofs.find(x=>x.topup_request_id===t.id)||{};
      const driver=users.find(x=>x.id===t.driver_id)||{};
      let proofUrl: string | null = null;
      const path = proof.proof_file_url as string | null;
      if (path && !/^https?:\/\//i.test(path)) {
        const { data, error } = await client().storage
          .from('wasel-user-attachments')
          .createSignedUrl(path, 3600);
        if (!error) proofUrl = data?.signedUrl ?? null;
      } else if (path) {
        proofUrl = path;
      }
      return mapAdminTopupRecord(t, driver, proofUrl, proof);
    }));
  }

  async reviewAdminTopup(topupId:string,approve:boolean,reason:string){
    requireAdmin(this.snapshot);
    return invokeRpc('wasel_review_topup_request',{
      p_topup_request_id:topupId,p_approve:approve,p_reason:reason,
    });
  }

  async getAdminRestaurants(){
    requireAdmin(this.snapshot);
    const restaurants=await rows('restaurants',q=>q.select('*').order('created_at',{ascending:false}));
    if(!restaurants.length)return [];
    const ownerIds=[...new Set(restaurants.map(x=>x.owner_user_id))];
    const zoneIds=[...new Set(restaurants.map(x=>x.zone_id))];
    const [users,zones,points]=await Promise.all([
      rows('users',q=>q.select('id,full_name,email,phone').in('id',ownerIds)),
      rows('service_zones',q=>q.select('id,name_ar,city_name').in('id',zoneIds)),
      invokeRpc('wasel_admin_list_restaurant_locations',{}),
    ]);
    const pointById = new Map((Array.isArray(points) ? points : []).map((point: Row) => [point.restaurant_id, point]));
    return restaurants.map(r=>{
      const owner=users.find(x=>x.id===r.owner_user_id)||{};
      const zone=zones.find(x=>x.id===r.zone_id)||{};
      const point=pointById.get(r.id) as Row | undefined;
      return {...r,owner_name:owner.full_name,owner_email:owner.email,owner_phone:owner.phone,
        zone_name_ar:zone.name_ar||null,
        location_lng:point?.longitude ?? null,
        location_lat:point?.latitude ?? null,
        is_open_now:r.status==='ACTIVE'&&!r.is_temporarily_closed};
    });
  }

  async getAdminRestaurantDetails(restaurantId:string){
    requireAdmin(this.snapshot);
    const restaurant=await one('restaurants',q=>q.select('*').eq('id',restaurantId).single());
    if(!restaurant)throw new Error('المطعم غير موجود.');
    const [owner,categories,products,orders]=await Promise.all([
      one('users',q=>q.select('id,full_name,email,phone').eq('id',restaurant.owner_user_id).single()),
      rows('categories',q=>q.select('*').eq('restaurant_id',restaurantId).order('sort_order')),
      rows('products',q=>q.select('*').eq('restaurant_id',restaurantId).order('name_ar')),
      rows('orders',q=>q.select('id,order_number,status,food_amount_f,delivery_fee_d,created_at').eq('restaurant_id',restaurantId).order('created_at',{ascending:false}).limit(100)),
    ]);
    const productIds=products.map(x=>x.id);
    const images=productIds.length?await rows('product_images',q=>q.select('*').in('product_id',productIds)):[];
    return {restaurant:{...restaurant,...owner},orders,categories,
      products:products.map(p=>({...p,images:images.filter(i=>i.product_id===p.id)}))};
  }

  async deleteAdminRestaurant(restaurantId:string,password:string,reason:string){
    requireAdmin(this.snapshot);
    const {data:{user},error}=await client().auth.getUser();
    if(error)fail(error,'تعذر التحقق من المدير.');
    if(!user?.email)throw new Error('لا يوجد بريد مرتبط بحساب المدير.');
    const {error:reauthError}=await client().auth.signInWithPassword({email:user.email,password});
    if(reauthError)fail(reauthError,'كلمة مرور المدير غير صحيحة.');
    const result=await invokeRpc('wasel_admin_soft_delete_restaurant',{
      p_restaurant_id:restaurantId,p_reason:reason,
    });
    await this.restoreSession();
    return result;
  }

  async updateAdminRestaurantLocation(restaurantId:string,lat:number,lng:number,reason:string){
    requireAdmin(this.snapshot);
    return invokeRpc('wasel_admin_update_restaurant_location',{
      p_restaurant_id:restaurantId,p_lat:lat,p_lng:lng,p_reason:reason,
    });
  }

  async reviewAdminRestaurant(restaurantId:string,status:'ACTIVE'|'SUSPENDED',reason:string){
    requireAdmin(this.snapshot);
    return invokeRpc('wasel_admin_review_restaurant',{
      p_restaurant_id:restaurantId,p_decision:status==='ACTIVE'?'APPROVE':'REJECT',p_reason:reason,
    });
  }

  async reviewDriverVerification(driverId:string,isVerified:boolean,zoneId:string|null,reason:string){
    requireAdmin(this.snapshot);
    return invokeRpc('wasel_admin_review_driver',{
      p_driver_id:driverId,p_approve:isVerified,p_zone_id:zoneId,p_reason:reason,
    });
  }

  async adjustAdminDriverWallet(input:{
    driverId:string;direction:'CREDIT'|'DEBIT';amount:string;reason:string;requestId:string;
  }){
    requireAdmin(this.snapshot);
    return invokeRpc('wasel_admin_adjust_driver_wallet',{
      p_driver_id:input.driverId,
      p_direction:input.direction,
      p_amount:numberOf(input.amount),
      p_reason:input.reason,
      p_request_id:input.requestId,
    });
  }

  async updateAdminDriverMinimumBalance(minimumBalance:string,reason:string){
    requireAdmin(this.snapshot);
    return invokeRpc('wasel_admin_update_driver_balance_minimum',{
      p_minimum_balance:numberOf(minimumBalance),
      p_reason:reason,
    });
  }

  async getAdminSettings(): Promise<Row> {
    requireAdmin(this.snapshot);
    const [settings,commission]=await Promise.all([
      one('platform_settings',q=>q.select('*').eq('id',1).maybeSingle()),
      one('commission_settings',q=>q.select('commission_rate_percent').eq('id',1).maybeSingle()),
    ]);
    return {...settings,commission_rate_percent:commission?.commission_rate_percent??null};
  }

  async updateAdminSettings(input:{lowBalanceWarningThreshold:string|null;driverOfferTimeoutSeconds?:number}){
    requireAdmin(this.snapshot);
    const current=await this.getAdminSettings();
    return invokeRpc('wasel_admin_update_platform_settings',{
      p_low_balance_warning_threshold:input.lowBalanceWarningThreshold===null?null:numberOf(input.lowBalanceWarningThreshold),
      p_driver_offer_timeout_seconds:input.driverOfferTimeoutSeconds??current.driver_offer_timeout_seconds,
      p_reason:'تحديث إعدادات المنصة من لوحة الإدارة',
    });
  }

  async updateCommission(commissionRatePercent:string|null,reason:string){
    requireAdmin(this.snapshot);
    return invokeRpc('wasel_update_commission_rate',{
      p_new_rate_percent:commissionRatePercent===null?null:numberOf(commissionRatePercent),
      p_reason:reason,
    });
  }
}
