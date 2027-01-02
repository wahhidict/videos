import React, { useEffect, useMemo, useState } from 'react';
import { waselApi } from './api/client';
import type { AuthSession } from './api/client';
import { MapContainer, TileLayer, CircleMarker, Popup, useMapEvents } from 'react-leaflet';
import 'leaflet/dist/leaflet.css';
import './styles/admin-workspace.css';

type RestaurantPointPickerProps = {
  latitude: number;
  longitude: number;
  onChange: (latitude: number, longitude: number) => void;
};

function RestaurantPointPicker({ latitude, longitude, onChange }: RestaurantPointPickerProps) {
  useMapEvents({
    click(event) { onChange(event.latlng.lat, event.latlng.lng); },
  });
  return (
    <CircleMarker
      center={[latitude, longitude]}
      radius={10}
      pathOptions={{ color: '#0E4D3B', fillColor: '#F25C2A', fillOpacity: 0.95, weight: 3 }}
    >
      <Popup>موقع المطعم المحدد</Popup>
    </CircleMarker>
  );
}

type Row = Record<string, any>;
type ViewKey = 'dashboard' | 'orders' | 'restaurants' | 'drivers' | 'zones' | 'finance' | 'settings' | 'accounts' | 'audit';
type AdminData = {
  health: Row | null;
  kpis: Row | null;
  settings: Row | null;
  orders: Row[];
  zones: Row[];
  drivers: Row[];
  restaurants: Row[];
  topups: Row[];
  receivables: Row[];
  audit: Row[];
  unlinkedProfiles: Row[];
};

const emptyData: AdminData = {
  health: null, kpis: null, settings: null, orders: [], zones: [], drivers: [],
  restaurants: [], topups: [], receivables: [], audit: [], unlinkedProfiles: [],
};

const navigation: Array<{ key: ViewKey; label: string; icon: string; group: string }> = [
  { key: 'dashboard', label: 'نظرة عامة', icon: '⌂', group: 'الرئيسية' },
  { key: 'orders', label: 'الطلبات', icon: '▤', group: 'التشغيل' },
  { key: 'restaurants', label: 'المطاعم', icon: '▥', group: 'التشغيل' },
  { key: 'drivers', label: 'السائقون', icon: '⌁', group: 'التشغيل' },
  { key: 'zones', label: 'مناطق الخدمة', icon: '◎', group: 'التشغيل' },
  { key: 'finance', label: 'المالية والمحافظ', icon: '◫', group: 'المالية' },
  { key: 'settings', label: 'العمولة والإعدادات', icon: '%', group: 'الإدارة' },
  { key: 'accounts', label: 'ربط الحسابات', icon: '♙', group: 'الإدارة' },
  { key: 'audit', label: 'سجل النشاط', icon: '◷', group: 'الإدارة' },
];

const pageDescriptions: Record<ViewKey, string> = {
  dashboard: 'مراقبة التشغيل والطلبات والمطاعم والسائقين من مكان واحد.',
  orders: 'تابع دورة الطلب وأسند الطلبات الجاهزة للسائقين المتاحين في المنطقة.',
  restaurants: 'راجع طلبات الانضمام وتابع بيانات المطاعم وحالة النشر.',
  drivers: 'اعتمد السائقين واربط كل حساب بمنطقة خدمة نشطة.',
  zones: 'أدر مناطق التغطية الجغرافية ورسوم التوصيل.',
  finance: 'راجع شحن أرصدة السائقين وسوِّ مستحقات المطاعم.',
  settings: 'تحكم بنسبة العمولة وإعدادات التشغيل الأساسية.',
  accounts: 'اربط ملفات الحسابات القديمة بهويات Supabase Auth.',
  audit: 'راجع سجل الإجراءات الإدارية المسجلة في قاعدة البيانات.',
};

const statusLabels: Record<string, string> = {
  DELETED: 'محذوف', PENDING: 'قيد الانتظار', ACCEPTED: 'مقبول',
  REJECTED: 'مرفوض', PREPARING: 'قيد التحضير', READY: 'جاهز للاستلام',
  DRIVER_ASSIGNED: 'بانتظار قبول السائق', DRIVER_ACCEPTED: 'قبله السائق',
  PICKED_UP: 'تم الاستلام', ON_THE_WAY: 'بالطريق', DELIVERED: 'تم التسليم',
  CANCELLED: 'ملغي', PENDING_REVIEW: 'بانتظار المراجعة', ACTIVE: 'نشط',
  SUSPENDED: 'موقوف', APPROVED: 'معتمد', UNPAID: 'غير مسدد', PAID: 'مسدد',
};

function valueOf(value: unknown, fallback = '—'): string {
  return value === null || value === undefined || value === '' ? fallback : String(value);
}

function money(value: unknown): string {
  if (value === null || value === undefined || value === '') return '—';
  const amount = Number(String(value).replaceAll(',', ''));
  if (!Number.isFinite(amount)) return '—';
  return new Intl.NumberFormat('ar-SY', { maximumFractionDigits: 2 }).format(amount) + ' ل.س';
}

function dateOf(value: unknown): string {
  if (!value) return '—';
  const date = new Date(String(value));
  if (Number.isNaN(date.getTime())) return String(value);
  return new Intl.DateTimeFormat('ar-SY', { dateStyle: 'medium', timeStyle: 'short' }).format(date);
}

function statusTone(value: string): string {
  if (['ACTIVE', 'DELIVERED', 'APPROVED', 'DRIVER_ACCEPTED'].includes(value)) return 'good';
  if (['PENDING', 'PENDING_REVIEW', 'READY', 'DRIVER_ASSIGNED', 'UNPAID'].includes(value)) return 'waiting';
  if (['SUSPENDED', 'REJECTED', 'CANCELLED', 'DELETED'].includes(value)) return 'danger';
  return 'neutral';
}

function Status({ value }: { value: string }) {
  return <span className={'wa2-status ' + statusTone(value)}>{statusLabels[value] || value || '—'}</span>;
}

function EmptyState({ title, description }: { title: string; description: string }) {
  return <div className="wa2-empty"><span>◇</span><b>{title}</b><p>{description}</p></div>;
}

function approvalIssue(restaurant: Row): string {
  const digits = String(restaurant.owner_phone ?? '').replace(/\\D/g, '');
  if (digits.length < 7 || digits.length > 15 || /(demo|test|placeholder|غير متوفر|تجريبي)/i.test(String(restaurant.owner_phone ?? ''))) {
    return 'رقم هاتف المالك غير صالح؛ حدّثه قبل الاعتماد.';
  }
  const address = String(restaurant.address_text ?? '').trim();
  if (address.length < 8 || /(demo|test|placeholder|موقع تجريبي|غير محدد|عنوان تجريبي)/i.test(address)) {
    return 'عنوان المطعم ناقص؛ أدخل عنواناً حقيقياً قبل الاعتماد.';
  }
  return '';
}

export function AdminWorkspace({ session, onLogout }: { session: AuthSession; onLogout: () => void }) {
  const [view, setView] = useState<ViewKey>('dashboard');
  const [data, setData] = useState<AdminData>(emptyData);
  const [loading, setLoading] = useState(true);
  const [refreshing, setRefreshing] = useState(false);
  const [mobileOpen, setMobileOpen] = useState(false);
  const [search, setSearch] = useState('');
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const [busyAction, setBusyAction] = useState('');
  const [lastUpdated, setLastUpdated] = useState('');
  const [restaurantReasons, setRestaurantReasons] = useState<Record<string, string>>({});
  const [restaurantLocationDrafts, setRestaurantLocationDrafts] = useState<Record<string, { lat: number; lng: number }>>({});
  const [restaurantLocationReasons, setRestaurantLocationReasons] = useState<Record<string, string>>({});
  const [driverReasons, setDriverReasons] = useState<Record<string, string>>({});
  const [driverZones, setDriverZones] = useState<Record<string, string>>({});
  const [topupReasons, setTopupReasons] = useState<Record<string, string>>({});
  const [walletAdjustment, setWalletAdjustment] = useState({
    driverId: '', direction: 'CREDIT' as 'CREDIT' | 'DEBIT', amount: '', reason: '',
    requestId: crypto.randomUUID(),
  });
  const [settlementInputs, setSettlementInputs] = useState<Record<string, { reference: string; notes: string }>>({});
  const [commissionRate, setCommissionRate] = useState('');
  const [commissionReason, setCommissionReason] = useState('');
  const [balanceThreshold, setBalanceThreshold] = useState('');
  const [minimumDriverBalance, setMinimumDriverBalance] = useState('0');
  const [minimumDriverBalanceReason, setMinimumDriverBalanceReason] = useState('تحديث الحد الأدنى لرصيد السائق');
  const [offerTimeout, setOfferTimeout] = useState('');
  const [zoneForm, setZoneForm] = useState({
    cityName: 'دمشق', nameAr: '', baseDeliveryFee: '', centerLat: '33.5138',
    centerLng: '36.2765', coveragePolygonGeoJson: '',
  });
  const [issuedInvite, setIssuedInvite] = useState<Row | null>(null);

  const currentPage = navigation.find(item => item.key === view) || navigation[0];
  const pendingRestaurants = data.restaurants.filter(item => item.status === 'PENDING_REVIEW' && !item.deleted_at).length;
  const pendingDrivers = data.drivers.filter(item => !item.is_verified).length;
  const pendingTopups = data.topups.filter(item => item.status === 'PENDING').length;
  const activeRestaurants = data.restaurants.filter(item => item.status === 'ACTIVE' && !item.deleted_at).length;
  const approvedDrivers = data.drivers.filter(item => item.is_verified && item.is_active).length;

  const filteredOrders = useMemo(() => {
    const term = search.trim().toLowerCase();
    return data.orders.filter(item => !term || String(item.order_number || '').toLowerCase().includes(term));
  }, [data.orders, search]);

  async function refresh(showSpinner = true) {
    if (showSpinner) setRefreshing(true);
    setError('');
    try {
      const results = await Promise.allSettled([
        waselApi.health(),
        waselApi.getAdminKpis(),
        waselApi.getAdminSettings(),
        waselApi.listOrders(),
        waselApi.getAdminServiceZones(),
        waselApi.getAdminDrivers(),
        waselApi.getAdminRestaurants(),
        waselApi.getAdminTopups(),
        waselApi.getAdminReceivables(),
        waselApi.getAdminAuditLogs(),
        waselApi.listUnlinkedProfiles(),
      ]);
      const read = <T,>(index: number, fallback: T): T =>
        results[index].status === 'fulfilled'
          ? (results[index] as PromiseFulfilledResult<T>).value
          : fallback;
      const next: AdminData = {
        health: read(0, null), kpis: read(1, null), settings: read(2, null),
        orders: read(3, []), zones: read(4, []), drivers: read(5, []),
        restaurants: read(6, []), topups: read(7, []), receivables: read(8, []),
        audit: read(9, []), unlinkedProfiles: read(10, []),
      };
      setData(next);
      setCommissionRate(next.kpis?.commissionRatePercent == null ? '' : String(next.kpis.commissionRatePercent));
      setBalanceThreshold(next.settings?.low_balance_warning_threshold == null ? '' : String(next.settings.low_balance_warning_threshold));
      setOfferTimeout(next.settings?.driver_offer_timeout_seconds == null ? '' : String(next.settings.driver_offer_timeout_seconds));
      setMinimumDriverBalance(next.settings?.minimum_driver_prepaid_balance == null ? '0' : String(next.settings.minimum_driver_prepaid_balance));
      setLastUpdated(new Date().toISOString());
      const labels = ['الاتصال', 'المؤشرات', 'الإعدادات', 'الطلبات', 'المناطق', 'السائقون', 'المطاعم', 'طلبات الشحن', 'المستحقات', 'سجل النشاط', 'ربط الحسابات'];
      const failures = results.flatMap((result, index) => result.status === 'rejected'
        ? [labels[index] + ': ' + (result.reason instanceof Error ? result.reason.message : 'تعذر تحميل القسم')]
        : []);
      if (failures.length) setError('تعذر تحميل بعض الأقسام:\\n' + failures.join('\\n'));
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : 'تعذر تحميل لوحة الإدارة.');
    } finally {
      setLoading(false);
      setRefreshing(false);
    }
  }

  useEffect(() => { void refresh(false); }, []);

  async function runAction(key: string, action: () => Promise<unknown>, success: string) {
    setBusyAction(key);
    setError('');
    setNotice('');
    try {
      await action();
      setNotice(success);
      await refresh(false);
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : 'لم تكتمل العملية.');
    } finally {
      setBusyAction('');
    }
  }

  function goTo(next: ViewKey) {
    setView(next);
    setSearch('');
    setMobileOpen(false);
    setError('');
    setNotice('');
  }

  function renderDashboard() {
    const recent = data.orders.slice(0, 6);
    const mappedRestaurants = data.restaurants.filter(restaurant =>
      !restaurant.deleted_at && Number.isFinite(Number(restaurant.location_lat)) &&
      Number.isFinite(Number(restaurant.location_lng))
    );
    const alerts = [
      { label: 'طلبات المطاعم بانتظار المراجعة', count: pendingRestaurants, view: 'restaurants' as ViewKey },
      { label: 'السائقون بانتظار الاعتماد', count: pendingDrivers, view: 'drivers' as ViewKey },
      { label: 'طلبات شحن الرصيد المعلقة', count: pendingTopups, view: 'finance' as ViewKey },
      { label: 'مستحقات التوصيل غير المسددة', count: data.receivables.length, view: 'finance' as ViewKey },
    ];
    return <>
      <section className="wa2-hero">
        <div><span className="wa2-eyebrow"><i /> مركز عمليات واصل</span><h1>أهلاً بعودتك إلى واصل</h1><p>كل ما يحدث في المنصة، واضح أمامك ومتصّل مباشرة بقاعدة البيانات.</p></div>
        <button className="wa2-button wa2-primary" onClick={() => void refresh()} disabled={refreshing}>{refreshing ? 'جارٍ التحديث…' : '↻ تحديث البيانات'}</button>
      </section>
      <section className="wa2-connection">
        <span className={'wa2-dot ' + (data.health?.database === 'connected' ? 'online' : 'offline')} />
        <span>قاعدة البيانات: <b>{data.health?.database === 'connected' ? 'Supabase متصل' : 'الاتصال غير مؤكد'}</b></span>
        <span className="wa2-connection-detail">المزامنة من Supabase مباشرة</span>
        {lastUpdated && <small>آخر تحديث: {dateOf(lastUpdated)}</small>}
      </section>
      <div className="wa2-section-title"><div><h2>ملخص المنصة</h2><p>الأرقام مستخرجة من سجلات واصل الحالية.</p></div></div>
      <div className="wa2-metrics">
        <article className="wa2-metric"><span className="wa2-metric-icon pine">▤</span><div><small>إجمالي الطلبات</small><strong>{valueOf(data.kpis?.total_orders, String(data.orders.length))}</strong></div></article>
        <article className="wa2-metric"><span className="wa2-metric-icon orange">▥</span><div><small>المطاعم النشطة</small><strong>{activeRestaurants}</strong></div></article>
        <article className="wa2-metric"><span className="wa2-metric-icon gold">⌁</span><div><small>السائقون المعتمدون</small><strong>{approvedDrivers}</strong></div></article>
        <article className="wa2-metric"><span className="wa2-metric-icon gray">◷</span><div><small>مهام تحتاج متابعة</small><strong>{pendingRestaurants + pendingDrivers + pendingTopups + data.receivables.length}</strong></div></article>
      </div>
      <div className="wa2-finance">
        <div><small>قيمة الطعام (F)</small><b>{money(data.kpis?.food_gmv)}</b></div>
        <div><small>أجور التوصيل (D)</small><b>{money(data.kpis?.total_delivery_fees)}</b></div>
        <div><small>عمولات المنصة (C)</small><b>{money(data.kpis?.platform_commission_revenue)}</b></div>
        <div><small>نسبة العمولة</small><b>{data.kpis?.commissionRatePercent == null ? 'غير محددة' : String(data.kpis.commissionRatePercent) + '%'}</b></div>
      </div>
      <div className="wa2-dashboard-grid">
        <section className="wa2-panel">
          <div className="wa2-panel-head"><div><h3>آخر الطلبات</h3><p>آخر العمليات المسجلة على المنصة</p></div><button className="wa2-link" onClick={() => goTo('orders')}>عرض الكل ←</button></div>
          {recent.length === 0 ? <EmptyState title="لا توجد طلبات حتى الآن" description="ستظهر الطلبات هنا تلقائياً فور تسجيل أول طلب حقيقي أو تجريبي." /> :
            <div className="wa2-table-wrap"><table className="wa2-table"><thead><tr><th>رقم الطلب</th><th>الحالة</th><th>قيمة الطعام</th><th>التوصيل</th><th>التاريخ</th></tr></thead><tbody>
              {recent.map(order => <tr key={order.id}><td className="strong">{valueOf(order.order_number)}</td><td><Status value={order.status} /></td><td>{money(order.food_amount_f)}</td><td>{money(order.delivery_fee_d)}</td><td>{dateOf(order.created_at)}</td></tr>)}
            </tbody></table></div>}
        </section>
        <section className="wa2-panel">
          <div className="wa2-panel-head"><div><h3>قائمة المتابعة</h3><p>اضغط للانتقال مباشرة إلى الإجراء المطلوب.</p></div></div>
          <div className="wa2-alerts">{alerts.map(item => <button key={item.label} onClick={() => goTo(item.view)}><span>{item.label}</span><b>{item.count}</b></button>)}</div>
        </section>
      </div>
      <section className="wa2-panel wa2-map-panel">
        <div className="wa2-panel-head"><div><h3>خريطة المطاعم في دمشق</h3><p>المواقع المحفوظة في قاعدة البيانات — OpenStreetMap.</p></div><span className="wa2-count">{mappedRestaurants.length} موقع</span></div>
        {mappedRestaurants.length === 0 ? <EmptyState title="لا توجد مواقع مطاعم على الخريطة بعد" description="عند إضافة إحداثيات المطاعم ستظهر مواقعها هنا تلقائياً." /> :
          <div className="wa2-map"><MapContainer center={[33.5138, 36.2765]} zoom={12} scrollWheelZoom={false}>
            <TileLayer attribution="© OpenStreetMap" url="https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png" />
            {mappedRestaurants.map(restaurant => <CircleMarker key={restaurant.id} center={[Number(restaurant.location_lat), Number(restaurant.location_lng)]} radius={8} pathOptions={{ color: '#ffffff', weight: 2, fillColor: restaurant.is_open_now ? '#0e4d3b' : '#f25c2a', fillOpacity: 0.95 }}><Popup><b>{valueOf(restaurant.name_ar)}</b><br />{valueOf(restaurant.address_text)}<br /><Status value={restaurant.status} /></Popup></CircleMarker>)}
          </MapContainer></div>}
      </section>
    </>;
  }

  function renderOrders() {
    return <section className="wa2-panel">
      <div className="wa2-panel-head"><div><h3>إدارة الطلبات</h3><p>إسناد الطلبات الجاهزة للسائقين المطابقين لمنطقة الطلب فقط.</p></div><span className="wa2-count">{filteredOrders.length} طلب</span></div>
      {filteredOrders.length === 0 ? <EmptyState title="لا توجد طلبات" description="ستظهر الطلبات المسجلة هنا بشكل مباشر عند توفرها." /> :
        <div className="wa2-table-wrap"><table className="wa2-table"><thead><tr><th>الطلب</th><th>الحالة</th><th>الطعام</th><th>التوصيل</th><th>السائق</th><th>الإجراء</th></tr></thead><tbody>
          {filteredOrders.map(order => {
            const assigned = data.drivers.find(driver => driver.id === order.driver_id);
            return <tr key={order.id}>
              <td className="strong">{valueOf(order.order_number)}<small>{dateOf(order.created_at)}</small></td>
              <td><Status value={order.status} /></td><td>{money(order.food_amount_f)}</td>
              <td>{money(order.delivery_fee_d)}<small>{order.delivery_fee_paid_by === 'RESTAURANT' ? 'على المطعم' : 'على الزبون'}</small></td>
              <td>{assigned ? valueOf(assigned.full_name) : 'غير مسند'}</td>
              <td>{order.status === 'READY'
                ? <small>عند جاهزية الطلب، يرسل النظام العرض لكل السائقين ضمن أقرب مجموعة (250 متر) معاً؛ وينتقل للأبعد بعد رفض الجميع أو انتهاء 30 ثانية.</small>
                : '—'}</td>
            </tr>;
          })}
        </tbody></table></div>}
    </section>;
  }

  function renderRestaurants() {
    const term = search.trim().toLowerCase();
    const rows = data.restaurants.filter(item => !term ||
      String(item.name_ar || '').toLowerCase().includes(term) ||
      String(item.owner_name || '').toLowerCase().includes(term) ||
      String(item.owner_phone || '').includes(term));
    return <section className="wa2-panel">
      <div className="wa2-panel-head"><div><h3>المطاعم المسجلة</h3><p>طلبات التسجيل الجديدة تظهر بحالة انتظار حتى تعتمدها الإدارة.</p></div><span className="wa2-count">{rows.length} مطعم</span></div>
      {rows.length === 0 ? <EmptyState title="لا توجد مطاعم حالياً" description="سيظهر كل مطعم جديد هنا بعد إتمام التسجيل." /> :
        <div className="wa2-records">{rows.map(restaurant => {
          const issue = approvalIssue(restaurant);
          const reason = restaurantReasons[restaurant.id] || '';
          return <article className="wa2-record" key={restaurant.id}>
            <div className="wa2-record-heading"><div><h4>{valueOf(restaurant.name_ar)}{restaurant.is_test_account ? ' · اختبار' : ''}</h4><p>{valueOf(restaurant.description_ar)}</p></div><Status value={restaurant.deleted_at ? 'DELETED' : restaurant.status} /></div>
            <div className="wa2-facts">
              <span>المالك <b>{valueOf(restaurant.owner_name)}</b></span>
              <span>الهاتف <b>{valueOf(restaurant.owner_phone)}</b></span>
              <span>البريد <b>{valueOf(restaurant.owner_email)}</b></span>
              <span>العنوان <b>{valueOf(restaurant.address_text)}</b></span>
              <span>المنطقة <b>{valueOf(restaurant.zone_name_ar)}</b></span>
              <span>أجرة التوصيل <b>{money(restaurant.delivery_fee)}</b></span>
            </div>
            {restaurant.location_lat != null && restaurant.location_lng != null && Number.isFinite(Number(restaurant.location_lat)) && Number.isFinite(Number(restaurant.location_lng)) && (
              (() => {
                const current = restaurantLocationDrafts[restaurant.id] || {
                  lat: Number(restaurant.location_lat), lng: Number(restaurant.location_lng),
                };
                const reasonText = restaurantLocationReasons[restaurant.id] || '';
                return <div className="wa2-location-editor">
                  <b>تصحيح موقع المطعم</b>
                  <p>انقر على الخريطة لتحديد الموقع الجديد. لا يمكن الحفظ خارج منطقة الخدمة أو أثناء وجود طلبات نشطة.</p>
                  <MapContainer
                    center={[current.lat, current.lng]}
                    zoom={15}
                    scrollWheelZoom={false}
                    style={{ height: 220, width: '100%', borderRadius: 14, marginTop: 10 }}
                  >
                    <TileLayer
                      attribution='&copy; OpenStreetMap contributors'
                      url="https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png"
                    />
                    <RestaurantPointPicker
                      latitude={current.lat}
                      longitude={current.lng}
                      onChange={(lat, lng) => setRestaurantLocationDrafts(old => ({
                        ...old, [restaurant.id]: { lat, lng },
                      }))}
                    />
                  </MapContainer>
                  <div className="wa2-review">
                    <input
                      value={reasonText}
                      onChange={event => setRestaurantLocationReasons(old => ({ ...old, [restaurant.id]: event.target.value }))}
                      placeholder="سبب تعديل الموقع — مطلوب"
                    />
                    <button
                      className="wa2-button wa2-primary"
                      disabled={reasonText.trim().length < 3 || busyAction === 'restaurant-location-' + restaurant.id}
                      onClick={() => void runAction('restaurant-location-' + restaurant.id, () => waselApi.updateAdminRestaurantLocation(
                        restaurant.id, current.lat, current.lng, reasonText.trim(),
                      ), 'تم تحديث موقع المطعم والتحقق منه داخل منطقة الخدمة.')}
                    >حفظ الموقع الجديد</button>
                  </div>
                </div>;
              })()
            )}
            {restaurant.status === 'PENDING_REVIEW' && !restaurant.deleted_at && <div className="wa2-review">
              {issue && <p className="wa2-hint">{issue}</p>}
              <input value={reason} onChange={event => setRestaurantReasons(old => ({ ...old, [restaurant.id]: event.target.value }))} placeholder="سبب الاعتماد أو الرفض — مطلوب" />
              <button className="wa2-button wa2-primary" disabled={Boolean(issue) || reason.trim().length < 3 || busyAction === 'restaurant-' + restaurant.id} onClick={() => void runAction('restaurant-' + restaurant.id, () => waselApi.reviewAdminRestaurant(restaurant.id, 'ACTIVE', reason.trim()), 'تم اعتماد المطعم.')}>اعتماد المطعم</button>
              <button className="wa2-button wa2-danger" disabled={reason.trim().length < 3 || busyAction === 'restaurant-' + restaurant.id} onClick={() => void runAction('restaurant-' + restaurant.id, () => waselApi.reviewAdminRestaurant(restaurant.id, 'SUSPENDED', reason.trim()), 'تم رفض طلب المطعم.')}>رفض الطلب</button>
            </div>}
          </article>;
        })}</div>}
    </section>;
  }

  function renderDrivers() {
    const term = search.trim().toLowerCase();
    const rows = data.drivers.filter(item => !term ||
      String(item.full_name || '').toLowerCase().includes(term) || String(item.phone || '').includes(term));
    const zones = data.zones.filter(zone => zone.is_active);
    return <section className="wa2-panel">
      <div className="wa2-panel-head"><div><h3>حسابات السائقين</h3><p>يلزم تحديد منطقة نشطة وسبب مراجعة قبل اعتماد السائق.</p></div><span className="wa2-count">{rows.length} سائق</span></div>
      {rows.length === 0 ? <EmptyState title="لا يوجد سائقون بعد" description="ستظهر حسابات السائقين فور تسجيلهم عبر التطبيق." /> :
        <div className="wa2-records">{rows.map(driver => {
          const reason = driverReasons[driver.id] || '';
          const zoneId = driverZones[driver.id] ?? driver.zone_id ?? '';
          return <article className="wa2-record" key={driver.id}>
            <div className="wa2-record-heading"><div><h4>{valueOf(driver.full_name)}{driver.is_test_account ? ' · حساب اختبار' : ''}</h4><p>{valueOf(driver.phone)} · {valueOf(driver.email)}</p></div><Status value={driver.is_verified ? 'ACTIVE' : 'PENDING_REVIEW'} /></div>
            <div className="wa2-facts"><span>الاتصال <b>{driver.is_online ? 'متصل' : 'غير متصل'}</b></span><span>متاح للطلبات <b>{driver.is_available_for_dispatch ? 'نعم' : 'لا'}</b></span><span>المنطقة <b>{valueOf(driver.zone_name_ar)}</b></span><span>رصيد العمولة <b>{money(driver.prepaid_balance_p)}</b></span></div>
            <div className="wa2-review">
              <select value={zoneId} onChange={event => setDriverZones(old => ({ ...old, [driver.id]: event.target.value }))}>
                <option value="">اختر منطقة خدمة</option>{zones.map(zone => <option key={zone.id} value={zone.id}>{zone.name_ar} · {zone.city_name}</option>)}
              </select>
              <input value={reason} onChange={event => setDriverReasons(old => ({ ...old, [driver.id]: event.target.value }))} placeholder="سبب المراجعة — مطلوب" />
              {!driver.is_verified ?
                <button className="wa2-button wa2-primary" disabled={!zoneId || reason.trim().length < 3 || busyAction === 'driver-' + driver.id} onClick={() => void runAction('driver-' + driver.id, () => waselApi.reviewDriverVerification(driver.id, true, zoneId, reason.trim()), 'تم اعتماد السائق وربطه بمنطقة الخدمة.')}>اعتماد السائق</button> :
                <button className="wa2-button wa2-danger" disabled={reason.trim().length < 3 || busyAction === 'driver-' + driver.id} onClick={() => void runAction('driver-' + driver.id, () => waselApi.reviewDriverVerification(driver.id, false, null, reason.trim()), 'تم إلغاء اعتماد السائق.')}>إلغاء الاعتماد</button>}
            </div>
          </article>;
        })}</div>}
    </section>;
  }

  function renderZones() {
    const updateZone = (field: string, value: string) => setZoneForm(old => ({ ...old, [field]: value }));
    async function submitZone(event: React.FormEvent) {
      event.preventDefault();
      let parsed: Row;
      try { parsed = JSON.parse(zoneForm.coveragePolygonGeoJson); }
      catch { setError('صيغة GeoJSON غير صحيحة.'); return; }
      if (parsed.type !== 'Polygon' || !Array.isArray(parsed.coordinates)) { setError('يجب أن تكون حدود المنطقة من نوع Polygon.'); return; }
      const lat = Number(zoneForm.centerLat);
      const lng = Number(zoneForm.centerLng);
      if (!zoneForm.nameAr.trim() || !/^\d+(\.\d{1,2})?$/.test(zoneForm.baseDeliveryFee) ||
          !Number.isFinite(lat) || lat < -90 || lat > 90 || !Number.isFinite(lng) || lng < -180 || lng > 180) {
        setError('تحقق من اسم المنطقة والأجرة والإحداثيات.'); return;
      }
      await runAction('create-zone', () => waselApi.createAdminServiceZone({
        cityName: zoneForm.cityName.trim(), nameAr: zoneForm.nameAr.trim(),
        centerLat: lat, centerLng: lng, baseDeliveryFee: zoneForm.baseDeliveryFee,
        coveragePolygonGeoJson: zoneForm.coveragePolygonGeoJson,
      }), 'تم إنشاء منطقة الخدمة.');
      setZoneForm({ cityName: 'دمشق', nameAr: '', baseDeliveryFee: '', centerLat: '33.5138', centerLng: '36.2765', coveragePolygonGeoJson: '' });
    }
    return <>
      <section className="wa2-panel">
        <div className="wa2-panel-head"><div><h3>إضافة منطقة خدمة</h3><p>تحتاج كل منطقة إلى مركز جغرافي ومضلع GeoJSON صالح.</p></div></div>
        <form className="wa2-form" onSubmit={submitZone}>
          <label>المدينة<input value={zoneForm.cityName} onChange={event => updateZone('cityName', event.target.value)} required /></label>
          <label>اسم المنطقة<input value={zoneForm.nameAr} onChange={event => updateZone('nameAr', event.target.value)} placeholder="مثال: وسط دمشق" required /></label>
          <label>أجرة التوصيل الأساسية<input value={zoneForm.baseDeliveryFee} onChange={event => updateZone('baseDeliveryFee', event.target.value)} inputMode="decimal" required /></label>
          <label>خط العرض<input value={zoneForm.centerLat} onChange={event => updateZone('centerLat', event.target.value)} type="number" step="any" required /></label>
          <label>خط الطول<input value={zoneForm.centerLng} onChange={event => updateZone('centerLng', event.target.value)} type="number" step="any" required /></label>
          <label className="wide">حدود التغطية GeoJSON<textarea rows={5} value={zoneForm.coveragePolygonGeoJson} onChange={event => updateZone('coveragePolygonGeoJson', event.target.value)} placeholder='{"type":"Polygon","coordinates":[[[...]]]}' required /></label>
          <div className="wide"><button className="wa2-button wa2-primary" type="submit" disabled={busyAction === 'create-zone'}>حفظ منطقة الخدمة</button></div>
        </form>
      </section>
      <section className="wa2-panel">
        <div className="wa2-panel-head"><div><h3>المناطق المسجلة</h3><p>يجب أن تكون المنطقة نشطة وبها حدود لتُستخدم في التوزيع.</p></div><span className="wa2-count">{data.zones.length} منطقة</span></div>
        {data.zones.length === 0 ? <EmptyState title="لا توجد مناطق مسجلة" description="أضف أول منطقة خدمة قبل اعتماد حسابات المطاعم والسائقين." /> :
          <div className="wa2-zone-grid">{data.zones.map(zone => <article className="wa2-zone" key={zone.id}><div><b>{valueOf(zone.name_ar)}</b><Status value={zone.is_active ? 'ACTIVE' : 'SUSPENDED'} /></div><p>{valueOf(zone.city_name)}</p><small>الأجرة الأساسية: {money(zone.base_delivery_fee)}</small><small>{zone.has_coverage_polygon ? 'حدود جغرافية متوفرة' : 'لا توجد حدود جغرافية'}</small></article>)}</div>}
      </section>
    </>;
  }

  function renderFinance() {
    return <>
      <section className="wa2-panel">
        <div className="wa2-panel-head"><div><h3>طلبات شحن رصيد السائقين</h3><p>لا يُضاف الرصيد المسبق إلا بعد موافقة الإدارة.</p></div><span className="wa2-count">{pendingTopups} معلّق</span></div>
        {data.topups.length === 0 ? <EmptyState title="لا توجد طلبات شحن" description="ستظهر طلبات الشحن هنا عند تقديمها من حسابات السائقين." /> :
          <div className="wa2-records">{data.topups.map(topup => {
            const requestId = String(topup.topup_request_id || '');
            return <article className="wa2-record" key={requestId}>
              <div className="wa2-record-heading"><div><h4>{valueOf(topup.driver_name)}</h4><p>{valueOf(topup.phone)} · {valueOf(topup.email)}</p></div><Status value={topup.status} /></div>
              <div className="wa2-facts"><span>المبلغ <b>{money(topup.amount)}</b></span><span>الطريقة <b>{topup.method === 'CASH_AT_OFFICE' ? 'نقداً' : 'تحويل مالي'}</b></span><span>مرجع الإثبات <b>{valueOf(topup.proof_reference)}</b></span><span>التاريخ <b>{dateOf(topup.created_at)}</b></span></div>
              {topup.proof_file_url && <a className="wa2-proof" href={topup.proof_file_url} target="_blank" rel="noreferrer">فتح إثبات التحويل ↗</a>}
              {topup.status === 'PENDING' && <div className="wa2-review">
                <input value={topupReasons[requestId] || ''} onChange={event => setTopupReasons(old => ({ ...old, [requestId]: event.target.value }))} placeholder="سبب الاعتماد أو الرفض — مطلوب" />
                <button className="wa2-button wa2-primary" disabled={requestId.length < 10 || (topupReasons[requestId] || '').trim().length < 3 || busyAction === 'topup-' + requestId} onClick={() => void runAction('topup-' + requestId, () => waselApi.reviewAdminTopup(requestId, true, topupReasons[requestId].trim()), 'تم اعتماد الشحن وإضافة الرصيد.')}>اعتماد الشحن</button>
                <button className="wa2-button wa2-danger" disabled={requestId.length < 10 || (topupReasons[requestId] || '').trim().length < 3 || busyAction === 'topup-' + requestId} onClick={() => void runAction('topup-' + requestId, () => waselApi.reviewAdminTopup(requestId, false, topupReasons[requestId].trim()), 'تم رفض طلب الشحن.')}>رفض</button>
              </div>}
            </article>;
          })}</div>}
      </section>
      <section className="wa2-panel">
        <div className="wa2-panel-head"><div><h3>تعديل رصيد سائق مباشرة</h3><p>إيداع أو خصم إداري فوري مع سبب إلزامي وسجل محاسبي وتدقيق.</p></div></div>
        <div className="wa2-form">
          <label>السائق
            <select value={walletAdjustment.driverId} onChange={event => setWalletAdjustment(old => ({ ...old, driverId: event.target.value }))}>
              <option value="">اختر السائق</option>
              {data.drivers.map(driver => <option key={driver.id} value={driver.id}>{valueOf(driver.full_name)} · {valueOf(driver.phone)}</option>)}
            </select>
          </label>
          <label>نوع العملية
            <select value={walletAdjustment.direction} onChange={event => setWalletAdjustment(old => ({ ...old, direction: event.target.value as 'CREDIT' | 'DEBIT' }))}>
              <option value="CREDIT">إيداع رصيد</option><option value="DEBIT">خصم رصيد</option>
            </select>
          </label>
          <label>المبلغ<input inputMode="decimal" value={walletAdjustment.amount} onChange={event => setWalletAdjustment(old => ({ ...old, amount: event.target.value }))} placeholder="المبلغ الموجب" /></label>
          <label>سبب العملية<input value={walletAdjustment.reason} onChange={event => setWalletAdjustment(old => ({ ...old, reason: event.target.value }))} placeholder="سبب واضح — مطلوب" /></label>
          <div className="wide"><button className="wa2-button wa2-primary" disabled={!walletAdjustment.driverId || !/^\d+(\.\d{1,2})?$/.test(walletAdjustment.amount) || Number(walletAdjustment.amount) <= 0 || walletAdjustment.reason.trim().length < 3 || busyAction === 'wallet-adjust'} onClick={() => void runAction('wallet-adjust', async () => {
            const result = await waselApi.adjustAdminDriverWallet({
              driverId: walletAdjustment.driverId, direction: walletAdjustment.direction,
              amount: walletAdjustment.amount, reason: walletAdjustment.reason.trim(),
              requestId: walletAdjustment.requestId,
            });
            setWalletAdjustment({ driverId: '', direction: 'CREDIT', amount: '', reason: '', requestId: crypto.randomUUID() });
            return result;
          }, 'تم تعديل رصيد السائق وتسجيل العملية في السجل المالي والتدقيق.')}>تنفيذ تعديل الرصيد</button></div>
        </div>
      </section>
      <section className="wa2-panel">
        <div className="wa2-panel-head"><div><h3>مستحقات التوصيل للمطاعم</h3><p>سجّل مرجع التحصيل عند تسوية كل مستحق مع الاحتفاظ بسجل العملية.</p></div><span className="wa2-count">{data.receivables.length} مستحق غير مسدد</span></div>
        {data.receivables.length === 0 ? <EmptyState title="لا توجد مستحقات غير مسددة" description="ستظهر المستحقات هنا بعد اكتمال عمليات التوصيل." /> :
          <div className="wa2-records">{data.receivables.map(receivable => {
            const meta = settlementInputs[receivable.id] || { reference: '', notes: '' };
            return <article className="wa2-record" key={receivable.id}>
              <div className="wa2-record-heading"><div><h4>{valueOf(receivable.restaurant_name)}</h4><p>السائق: {valueOf(receivable.driver_name)} · الطلب: {valueOf(receivable.order_number)}</p></div><Status value="UNPAID" /></div>
              <div className="wa2-facts"><span>المبلغ <b>{money(receivable.amount)}</b></span><span>تاريخ الاستحقاق <b>{dateOf(receivable.created_at)}</b></span></div>
              <div className="wa2-review">
                <input value={meta.reference} onChange={event => setSettlementInputs(old => ({ ...old, [receivable.id]: { ...meta, reference: event.target.value } }))} placeholder="مرجع التحصيل — مطلوب" />
                <input value={meta.notes} onChange={event => setSettlementInputs(old => ({ ...old, [receivable.id]: { ...meta, notes: event.target.value } }))} placeholder="ملاحظات (اختياري)" />
                <button className="wa2-button wa2-primary" disabled={meta.reference.trim().length < 2 || busyAction === 'settlement-' + receivable.id} onClick={() => void runAction('settlement-' + receivable.id, () => waselApi.recordAdminSettlement({
                  restaurantId: receivable.restaurant_id, driverId: receivable.driver_id,
                  receivableIds: [receivable.id], referenceNumber: meta.reference.trim(), notes: meta.notes.trim(),
                }), 'تم تسجيل تسوية المستحق.')}>تسجيل التسوية</button>
              </div>
            </article>;
          })}</div>}
      </section>
      <section className="wa2-panel">
        <div className="wa2-panel-head"><div><h3>محافظ السائقين</h3><p>الرصيد المسبق مخصص لخصم عمولة المنصة فقط.</p></div><span className="wa2-count">{data.drivers.length} سائق</span></div>
        {data.drivers.length === 0 ? <EmptyState title="لا توجد محافظ" description="ستُعرض المحافظ عند تسجيل حسابات السائقين." /> :
          <div className="wa2-table-wrap"><table className="wa2-table"><thead><tr><th>السائق</th><th>الهاتف</th><th>الحالة</th><th>الاتصال</th><th>الرصيد المسبق</th></tr></thead><tbody>
            {data.drivers.map(driver => <tr key={driver.id}><td className="strong">{valueOf(driver.full_name)}</td><td>{valueOf(driver.phone)}</td><td><Status value={driver.is_verified ? 'ACTIVE' : 'PENDING_REVIEW'} /></td><td>{driver.is_online ? 'متصل' : 'غير متصل'}</td><td className="strong">{money(driver.prepaid_balance_p)}</td></tr>)}
          </tbody></table></div>}
      </section>
    </>;
  }

  function renderSettings() {
    return <>
      <section className="wa2-panel">
        <div className="wa2-panel-head"><div><h3>عمولة المنصة</h3><p>العمولة تُحتسب على أجرة التوصيل فقط، ولا تُخصم من قيمة الطعام.</p></div></div>
        <div className="wa2-form">
          <label>نسبة العمولة %<input type="number" min="0" max="100" step="0.01" value={commissionRate} onChange={event => setCommissionRate(event.target.value)} placeholder="مثال: 10" /></label>
          <label>سبب تعديل العمولة<input value={commissionReason} onChange={event => setCommissionReason(event.target.value)} placeholder="سبب واضح للتعديل — مطلوب" /></label>
          <div className="wide"><button className="wa2-button wa2-primary" disabled={!commissionRate.trim() || Number(commissionRate) < 0 || Number(commissionRate) > 100 || commissionReason.trim().length < 3 || busyAction === 'commission'} onClick={() => void runAction('commission', () => waselApi.updateCommission(commissionRate, commissionReason.trim()), 'تم تحديث نسبة العمولة وتسجيل السبب.')}>حفظ نسبة العمولة</button></div>
        </div>
      </section>
      <section className="wa2-panel">
        <div className="wa2-panel-head"><div><h3>إعدادات التشغيل</h3><p>اترك حد الرصيد فارغاً لتعطيل التنبيه. لا يتم حظر السائق تلقائياً.</p></div></div>
        <div className="wa2-form">
          <label>حد تنبيه انخفاض رصيد السائق<input inputMode="decimal" value={balanceThreshold} onChange={event => setBalanceThreshold(event.target.value)} placeholder="فارغ = معطّل" /></label>
          <label>الحد الأدنى الإلزامي لرصيد السائق<input inputMode="decimal" value={minimumDriverBalance} onChange={event => setMinimumDriverBalance(event.target.value)} placeholder="0 = لا يوجد حد عام" /></label>
          <label>سبب تعديل الحد الأدنى<input value={minimumDriverBalanceReason} onChange={event => setMinimumDriverBalanceReason(event.target.value)} placeholder="سبب واضح — مطلوب" /></label>
          <label>مهلة عرض الطلب للسائق (ثانية)<input type="number" min="5" max="3600" value={offerTimeout} onChange={event => setOfferTimeout(event.target.value)} placeholder="المدة بالثواني" /></label>
          <div className="wide"><button className="wa2-button wa2-primary" disabled={minimumDriverBalance.trim() === '' || !/^\d+(\.\d{1,2})?$/.test(minimumDriverBalance) || Number(minimumDriverBalance) < 0 || minimumDriverBalanceReason.trim().length < 3 || busyAction === 'minimum-driver-balance'} onClick={() => void runAction('minimum-driver-balance', () => waselApi.updateAdminDriverMinimumBalance(minimumDriverBalance, minimumDriverBalanceReason.trim()), 'تم تحديث الحد الأدنى الإلزامي لرصيد السائق.')}>حفظ الحد الأدنى الإلزامي</button></div>
          <div className="wide"><button className="wa2-button wa2-primary" disabled={balanceThreshold.trim() !== '' && !/^\d+(\.\d{1,2})?$/.test(balanceThreshold)} onClick={() => {
            const timeout = offerTimeout.trim() ? Number(offerTimeout) : undefined;
            if (timeout !== undefined && (!Number.isInteger(timeout) || timeout < 5 || timeout > 3600)) { setError('أدخل مهلة صحيحة بين 5 و3600 ثانية.'); return; }
            void runAction('settings', () => waselApi.updateAdminSettings({
              lowBalanceWarningThreshold: balanceThreshold.trim() === '' ? null : balanceThreshold.trim(),
              driverOfferTimeoutSeconds: timeout,
            }), 'تم حفظ إعدادات التشغيل.');
          }}>حفظ إعدادات التشغيل</button></div>
        </div>
      </section>
      <section className="wa2-panel wa2-note-panel">
        <b>ملاحظة مالية</b>
        <p>النظام يفصل قيمة الطعام (F) عن أجرة التوصيل (D) وعمولة المنصة (C). لا تغيّر أي نسبة قبل اعتماد سياسة التشغيل الخاصة بواصل.</p>
      </section>
    </>;
  }

  function renderAccounts() {
    return <section className="wa2-panel">
      <div className="wa2-panel-head"><div><h3>ملفات بانتظار ربط الهوية</h3><p>إصدار دعوة ربط لمرة واحدة لحساب Auth موجود مسبقاً.</p></div><span className="wa2-count">{data.unlinkedProfiles.length} ملف</span></div>
      {issuedInvite && <div className="wa2-invite"><b>تم إصدار الدعوة</b><p>الحساب: {valueOf(issuedInvite.email)}</p><code>{valueOf(issuedInvite.inviteToken)}</code><small>تنتهي الصلاحية: {dateOf(issuedInvite.expiresAt)}</small><button className="wa2-button" onClick={() => { void navigator.clipboard?.writeText(String(issuedInvite.inviteToken || '')); setNotice('تم نسخ رمز الدعوة.'); }}>نسخ الرمز</button></div>}
      {data.unlinkedProfiles.length === 0 ? <EmptyState title="لا توجد ملفات غير مربوطة" description="كل الملفات الحالية مرتبطة أو لا يوجد حسابات قديمة تحتاج إلى ربط." /> :
        <div className="wa2-records">{data.unlinkedProfiles.map((profile, index) => {
          const id = profile.app_user_id || profile.appUserId || profile.user_id || profile.id;
          return <article className="wa2-record" key={String(id || index)}>
            <div className="wa2-record-heading"><div><h4>{valueOf(profile.full_name || profile.name || profile.email)}</h4><p>{valueOf(profile.phone)} · {valueOf(profile.email)}</p></div><Status value="PENDING_REVIEW" /></div>
            <div className="wa2-review"><button className="wa2-button wa2-primary" disabled={!id || busyAction === 'invite-' + id} onClick={() => void runAction('invite-' + id, async () => {
              const invite = await waselApi.issueProfileInvite(String(id));
              setIssuedInvite(invite as unknown as Row);
            }, 'تم إصدار دعوة ربط الحساب.')}>إصدار دعوة ربط</button></div>
          </article>;
        })}</div>}
    </section>;
  }

  function renderAudit() {
    return <section className="wa2-panel">
      <div className="wa2-panel-head"><div><h3>سجل النشاط الإداري</h3><p>آخر الأحداث المسجلة في قاعدة البيانات.</p></div><span className="wa2-count">{data.audit.length} سجل</span></div>
      {data.audit.length === 0 ? <EmptyState title="لا توجد أحداث لعرضها" description="ستظهر الإجراءات الإدارية هنا عند تنفيذها." /> :
        <div className="wa2-table-wrap"><table className="wa2-table"><thead><tr><th>التاريخ</th><th>الحدث</th><th>الكيان</th><th>المنفّذ</th><th>التفاصيل</th></tr></thead><tbody>
          {data.audit.map((item, index) => <tr key={item.id || index}><td>{dateOf(item.created_at)}</td><td className="strong">{valueOf(item.action || item.action_type || item.event_type || item.event_name)}</td><td>{valueOf(item.entity_type || item.target_type)}</td><td>{valueOf(item.actor_user_id || item.user_id)}</td><td>{valueOf(item.reason || item.description || item.details ? JSON.stringify(item.reason || item.description || item.details) : '')}</td></tr>)}
        </tbody></table></div>}
    </section>;
  }

  function renderCurrentView() {
    if (loading) return <div className="wa2-panel"><EmptyState title="جارٍ تحميل بيانات الإدارة" description="يتم الاتصال بـ Supabase وقراءة أقسام لوحة التحكم." /></div>;
    if (view === 'dashboard') return renderDashboard();
    if (view === 'orders') return renderOrders();
    if (view === 'restaurants') return renderRestaurants();
    if (view === 'drivers') return renderDrivers();
    if (view === 'zones') return renderZones();
    if (view === 'finance') return renderFinance();
    if (view === 'settings') return renderSettings();
    if (view === 'accounts') return renderAccounts();
    return renderAudit();
  }

  const groups = Array.from(new Set(navigation.map(item => item.group)));
  return <div className="wa2-app">
    {mobileOpen && <button className="wa2-backdrop" aria-label="إغلاق القائمة" onClick={() => setMobileOpen(false)} />}
    <aside className={'wa2-sidebar ' + (mobileOpen ? 'open' : '')}>
      <div className="wa2-brand"><span className="wa2-brand-icon">و</span><div><b>واصل</b><small>WASEL CONTROL</small></div></div>
      <div className="wa2-admin-card"><span className="wa2-avatar">{(session.email || 'A').slice(0, 1).toUpperCase()}</span><div><b>مدير المنصة</b><small>{session.email}</small></div><span className="wa2-admin-dot" /></div>
      <nav className="wa2-nav">{groups.map(group => <div className="wa2-nav-group" key={group}><small>{group}</small>
        {navigation.filter(item => item.group === group).map(item => <button key={item.key} className={view === item.key ? 'active' : ''} onClick={() => goTo(item.key)}><span>{item.icon}</span>{item.label}
          {item.key === 'restaurants' && pendingRestaurants > 0 && <i>{pendingRestaurants}</i>}
          {item.key === 'drivers' && pendingDrivers > 0 && <i>{pendingDrivers}</i>}
          {item.key === 'finance' && pendingTopups > 0 && <i>{pendingTopups}</i>}
        </button>)}
      </div>)}</nav>
      <div className="wa2-sidebar-footer"><span>●</span> اتصال مباشر بـ Supabase</div>
    </aside>
    <div className="wa2-main">
      <header className="wa2-topbar">
        <button className="wa2-menu" onClick={() => setMobileOpen(true)} aria-label="فتح القائمة">☰</button>
        <div className="wa2-topbar-title"><small>WASEL / ADMIN</small><b>{currentPage.label}</b></div>
        <div className="wa2-topbar-actions">
          <input value={search} onChange={event => setSearch(event.target.value)} placeholder="بحث سريع…" aria-label="بحث سريع" />
          <button className="wa2-icon-button" title="تحديث البيانات" onClick={() => void refresh()} disabled={refreshing}>{refreshing ? '…' : '↻'}</button>
          <button className="wa2-button wa2-logout" onClick={onLogout}>تسجيل الخروج</button>
        </div>
      </header>
      <main className="wa2-content">
        <div className="wa2-page-heading"><div><h1>{currentPage.label}</h1><p>{pageDescriptions[view]}</p></div><span className="wa2-role-pill">{session.roles.includes('SUPER_ADMIN') ? 'مدير عام' : 'مدير'}</span></div>
        {error && <div className="wa2-message error"><span>{error}</span><button onClick={() => setError('')}>×</button></div>}
        {notice && <div className="wa2-message success"><span>{notice}</span><button onClick={() => setNotice('')}>×</button></div>}
        {renderCurrentView()}
        <footer className="wa2-footer">واصل · لوحة الإدارة · جميع البيانات تقرأ وتُحدّث عبر Supabase</footer>
      </main>
    </div>
  </div>;
}
