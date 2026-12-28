import React, { useEffect, useMemo, useState } from 'react';
import { waselApi } from './api/client';
import type { AuthSession } from './api/client';
import './styles/admin.css';
import { divIcon } from 'leaflet';
import { MapContainer, Marker, Popup, TileLayer, useMap } from 'react-leaflet';
import 'leaflet/dist/leaflet.css';

type Row = Record<string, any>;
type ViewKey = 'dashboard' | 'orders' | 'restaurants' | 'drivers' | 'zones' | 'wallets' | 'topups' | 'settlements' | 'commission' | 'accounts' | 'audit';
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
  { key: 'dashboard', label: 'الرئيسية', icon: '⌂', group: 'الرئيسية' },
  { key: 'orders', label: 'الطلبات', icon: '▤', group: 'التشغيل' },
  { key: 'restaurants', label: 'المطاعم', icon: '▥', group: 'التشغيل' },
  { key: 'drivers', label: 'السائقون', icon: '⌁', group: 'التشغيل' },
  { key: 'zones', label: 'مناطق الخدمة', icon: '◎', group: 'التشغيل' },
  { key: 'wallets', label: 'محافظ السائقين', icon: '◫', group: 'المالية' },
  { key: 'topups', label: 'طلبات الشحن', icon: '⇧', group: 'المالية' },
  { key: 'settlements', label: 'التسويات', icon: '⇄', group: 'المالية' },
  { key: 'commission', label: 'العمولات والإعدادات', icon: '%', group: 'الإدارة' },
  { key: 'accounts', label: 'ربط الحسابات', icon: '♙', group: 'الإدارة' },
  { key: 'audit', label: 'سجل النشاط', icon: '◷', group: 'الإدارة' },
];

const pageDescriptions: Record<ViewKey, string> = {
  dashboard: 'نظرة عامة على أداء المنصة والعمليات التي تحتاج إلى متابعة.',
  orders: 'متابعة الطلبات وإسناد الطلبات الجاهزة إلى السائقين المتاحين.',
  restaurants: 'مراجعة طلبات الانضمام ومتابعة حالة المطاعم.',
  drivers: 'اعتماد السائقين وربط كل سائق بمنطقة خدمته.',
  zones: 'إدارة مناطق التغطية الجغرافية ورسوم التوصيل الأساسية.',
  wallets: 'متابعة أرصدة العمولات المسبقة للسائقين.',
  topups: 'مراجعة طلبات شحن الرصيد واعتمادها بعد التحقق من الإثبات.',
  settlements: 'إغلاق مستحقات أجور التوصيل على المطاعم بتوثيق مرجع التحصيل.',
  commission: 'ضبط نسبة المنصة وإعدادات التشغيل دون افتراض قيم تجارية.',
  accounts: 'ربط حسابات المطاعم والسائقين والزبائن الموجودة مسبقاً بهوية Supabase Auth عبر دعوات لمرة واحدة.',
  audit: 'مراجعة الإجراءات الإدارية المسجلة في قاعدة البيانات.',
};

const statusLabels: Record<string, string> = {
  DELETED: 'محذوف',
  PENDING: 'قيد الانتظار',
  ACCEPTED: 'مقبول',
  REJECTED: 'مرفوض',
  PREPARING: 'قيد التحضير',
  READY: 'جاهز للاستلام',
  DRIVER_ASSIGNED: 'بانتظار قبول السائق',
  DRIVER_ACCEPTED: 'قبله السائق',
  PICKED_UP: 'تم الاستلام',
  ON_THE_WAY: 'بالطريق',
  DELIVERED: 'تم التسليم',
  CANCELLED: 'ملغي',
  PENDING_REVIEW: 'بانتظار المراجعة',
  ACTIVE: 'نشط',
  SUSPENDED: 'موقوف',
  APPROVED: 'معتمد',
  UNPAID: 'غير مسدد',
  PAID: 'مسدد',
};

function showValue(value: unknown): string {
  if (value === null || value === undefined || value === '') return '—';
  return String(value);
}

function showMoney(value: unknown): string {
  if (value === null || value === undefined || value === '') return '—';
  const amount = Number(String(value).replaceAll(',', ''));
  if (!Number.isFinite(amount)) return '—';
  return `${new Intl.NumberFormat('en-US', { maximumFractionDigits: 2 }).format(amount)} ل.س`;
}

function showDate(value: unknown): string {
  if (!value) return '—';
  const date = new Date(String(value));
  if (Number.isNaN(date.getTime())) return String(value);
  return new Intl.DateTimeFormat('ar-SY', { dateStyle: 'medium', timeStyle: 'short' }).format(date);
}

function statusClass(status: string): string {
  if (['ACTIVE', 'DELIVERED', 'APPROVED'].includes(status)) return 'is-good';
  if (['PENDING', 'PENDING_REVIEW', 'READY', 'DRIVER_ASSIGNED', 'UNPAID'].includes(status)) return 'is-waiting';
  if (['SUSPENDED', 'REJECTED', 'CANCELLED'].includes(status)) return 'is-danger';
  return 'is-neutral';
}

function restaurantApprovalIssue(restaurant: Row): string {
  const phone = String(restaurant.owner_phone ?? '');
  const digits = phone.replace(/\\D/g, '');
  if (digits.length < 7 || digits.length > 15 || /(demo|test|placeholder|غير متوفر|تجريبي)/i.test(phone)) {
    return 'رقم هاتف المالك غير صالح أو تجريبي؛ حدّث رقم الهاتف أولاً.';
  }
  const address = String(restaurant.address_text ?? '').trim();
  if (address.length < 8 || /(demo|test|placeholder|موقع تجريبي|غير محدد|عنوان تجريبي)/i.test(address)) {
    return 'عنوان المطعم ناقص أو تجريبي؛ أدخل عنواناً حقيقياً وواضحاً.';
  }
  return '';
}

function Status({ value }: { value: string }) {
  return <span className={'wa-status ' + statusClass(value)}>{statusLabels[value] || value || '—'}</span>;
}

function MapResizeInvalidator() {
  const map = useMap();
  useEffect(() => {
    const refreshSize = () => map.invalidateSize({ pan: false, debounceMoveend: true });
    const first = window.setTimeout(refreshSize, 80);
    const second = window.setTimeout(refreshSize, 320);
    const observer = typeof ResizeObserver !== 'undefined'
      ? new ResizeObserver(refreshSize)
      : null;
    const parent = map.getContainer().parentElement;
    if (observer && parent) observer.observe(parent);
    window.addEventListener('resize', refreshSize);
    return () => {
      window.clearTimeout(first);
      window.clearTimeout(second);
      window.removeEventListener('resize', refreshSize);
      observer?.disconnect();
    };
  }, [map]);
  return null;
}

function EmptyState({ title, description }: { title: string; description: string }) {
  return (
    <div className="wa-empty">
      <span className="wa-empty-icon">◇</span>
      <strong>{title}</strong>
      <p>{description}</p>
    </div>
  );
}

function Metric({ label, value, note, icon, tone }: { label: string; value: unknown; note: string; icon: string; tone: string }) {
  return (
    <article className="wa-metric">
      <div className="wa-metric-top">
        <span>{label}</span>
        <span className={'wa-metric-icon ' + tone}>{icon}</span>
      </div>
      <strong className="wa-metric-value">{showValue(value)}</strong>
      <small>{note}</small>
    </article>
  );
}

export function AdminDashboard({ session, onLogout }: { session: AuthSession; onLogout: () => void }) {
  const [view, setView] = useState<ViewKey>('dashboard');
  const [data, setData] = useState<AdminData>(emptyData);
  const [loading, setLoading] = useState(true);
  const [refreshing, setRefreshing] = useState(false);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const [issuedInvite, setIssuedInvite] = useState<Row | null>(null);
  const [search, setSearch] = useState('');
  const [sidebarOpen, setSidebarOpen] = useState(false);
  const [busyAction, setBusyAction] = useState('');
  const [commissionRate, setCommissionRate] = useState('');
  const [commissionReason, setCommissionReason] = useState('');
  const [threshold, setThreshold] = useState('');
  const [offerTimeout, setOfferTimeout] = useState('');
  const [driverReasons, setDriverReasons] = useState<Record<string, string>>({});
  const [driverZones, setDriverZones] = useState<Record<string, string>>({});
  const [restaurantReasons, setRestaurantReasons] = useState<Record<string, string>>({});
  const [restaurantDetails, setRestaurantDetails] = useState<Row | null>(null);
  const [deleteRestaurantId, setDeleteRestaurantId] = useState('');
  const [deletePassword, setDeletePassword] = useState('');
  const [deleteReason, setDeleteReason] = useState('');
  const [restaurantLocations, setRestaurantLocations] = useState<Record<string, { lat: string; lng: string; reason: string }>>({});
  const [topupReasons, setTopupReasons] = useState<Record<string, string>>({});
  const [settlementRefs, setSettlementRefs] = useState<Record<string, string>>({});
  const [settlementNotes, setSettlementNotes] = useState<Record<string, string>>({});
  const [orderDrivers, setOrderDrivers] = useState<Record<string, string>>({});
  const [zoneForm, setZoneForm] = useState({
    cityName: 'دمشق', nameAr: '', baseDeliveryFee: '', centerLat: '', centerLng: '', coveragePolygonGeoJson: '',
  });

  const currentPage = navigation.find((item) => item.key === view) || navigation[0];
  const pendingRestaurants = data.restaurants.filter((item) => item.status === 'PENDING_REVIEW').length;
  const pendingDrivers = data.drivers.filter((item) => !item.is_verified).length;
  const pendingTopups = data.topups.filter((item) => item.status === 'PENDING').length;
  const unpaidReceivables = data.receivables.length;

  const filteredOrders = useMemo(() => {
    const term = search.trim().toLowerCase();
    return data.orders.filter((item) => !term || String(item.order_number || '').toLowerCase().includes(term));
  }, [data.orders, search]);

  async function refresh(showSpinner = true) {
    if (showSpinner) setRefreshing(true);
    setError('');
    try {
      // Keep successful dashboard sections visible even if one Supabase query/RPC fails.
      const labels = [
        'فحص الاتصال', 'مؤشرات المنصة', 'إعدادات المنصة', 'الطلبات',
        'مناطق الخدمة', 'السائقون', 'المطاعم', 'طلبات الشحن',
        'مستحقات التوصيل', 'سجل النشاط', 'ربط الحسابات',
      ];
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
      const value = <T,>(index: number, fallback: T): T =>
        results[index].status === 'fulfilled'
          ? (results[index] as PromiseFulfilledResult<T>).value
          : fallback;
      const next: AdminData = {
        health: value(0, null),
        kpis: value(1, null),
        settings: value(2, null),
        orders: value(3, []),
        zones: value(4, []),
        drivers: value(5, []),
        restaurants: value(6, []),
        topups: value(7, []),
        receivables: value(8, []),
        audit: value(9, []),
        unlinkedProfiles: value(10, []),
      };
      setData(next);
      setCommissionRate(next.kpis?.commissionRatePercent == null ? '' : String(next.kpis.commissionRatePercent));
      setThreshold(next.settings?.low_balance_warning_threshold == null ? '' : String(next.settings.low_balance_warning_threshold));
      setOfferTimeout(next.settings?.driver_offer_timeout_seconds == null ? '' : String(next.settings.driver_offer_timeout_seconds));

      const failures = results.flatMap((result, index) =>
        result.status === 'rejected'
          ? [`${labels[index]}: ${result.reason instanceof Error ? result.reason.message : 'تعذر تحميل القسم'}`]
          : [],
      );
      if (failures.length) {
        setError('بعض أقسام لوحة الإدارة لم تُحمّل:\n' + failures.join('\n'));
      }
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : 'تعذر تحميل بيانات لوحة الإدارة.');
    } finally {
      setLoading(false);
      setRefreshing(false);
    }
  }

  useEffect(() => {
    void refresh(false);
  }, []);

  async function runAction(key: string, action: () => Promise<unknown>, successText: string) {
    setBusyAction(key);
    setError('');
    setNotice('');
    try {
      await action();
      setNotice(successText);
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
    setSidebarOpen(false);
  }

  const availableDriversForOrder = (order: Row) => data.drivers.filter((driver) =>
    driver.is_active && driver.is_verified && driver.is_online && driver.is_available_for_dispatch &&
    driver.zone_id && driver.zone_id === order.zone_id
  );

  function renderDashboard() {
    const recent = data.orders.slice(0, 6);
    const activeRestaurants = data.restaurants.filter((item) => item.status === 'ACTIVE').length;
    const verifiedDrivers = data.drivers.filter((item) => item.is_verified && item.is_active).length;
    const alerts = [
      { label: 'طلبات مطاعم تنتظر المراجعة', count: pendingRestaurants, key: 'restaurants' as ViewKey },
      { label: 'سائقون بانتظار الاعتماد', count: pendingDrivers, key: 'drivers' as ViewKey },
      { label: 'طلبات شحن تنتظر المراجعة', count: pendingTopups, key: 'topups' as ViewKey },
      { label: 'مستحقات توصيل غير مسددة', count: unpaidReceivables, key: 'settlements' as ViewKey },
    ];
    return (
      <>
        <div className="wa-welcome">
          <div>
            <div className="wa-eyebrow"><span /> مركز إدارة المنصة</div>
            <h1>مرحباً بعودتك</h1>
            <p>هذه نظرة مباشرة على حالة منصة واصل والعمليات التي تحتاج إلى متابعة.</p>
          </div>
          <button className="wa-button wa-button-primary" onClick={() => void refresh()}>↻ تحديث البيانات</button>
        </div>
        <div className="wa-health-strip">
          <span className={'wa-led ' + (data.health?.status === 'ok' && data.health?.database === 'connected' ? 'online' : 'offline')} />
          <span>الخادم: <b>{data.health?.status === 'ok' ? 'يعمل' : 'غير مؤكد'}</b></span>
          <i />
          <span>قاعدة البيانات: <b>{data.health?.database === 'connected' ? 'متصلة' : 'غير متصلة'}</b></span>
          <small>آخر تحديث عند فتح اللوحة أو الضغط على تحديث</small>
        </div>
        <div className="wa-section-heading">
          <div><h2>ملخص المنصة</h2><p>مؤشرات مستخرجة من بيانات الخادم الحالية</p></div>
        </div>
        <div className="wa-metrics-grid">
          <Metric label="إجمالي الطلبات" value={data.kpis?.total_orders ?? '—'} note="كل الطلبات المسجلة" icon="▤" tone="green" />
          <Metric label="المطاعم النشطة" value={activeRestaurants} note="حالة النشر: نشط" icon="▥" tone="orange" />
          <Metric label="السائقون المعتمدون" value={verifiedDrivers} note="حسابات مفعّلة ومعتمدة" icon="⌁" tone="yellow" />
          <Metric label="طلبات الشحن المعلقة" value={pendingTopups} note="تحتاج قرار الإدارة" icon="⇧" tone="gray" />
        </div>
        <div className="wa-finance-strip">
          <div><span>قيمة الطعام (F)</span><b>{showValue(data.kpis?.food_gmv)}</b></div>
          <div><span>أجور التوصيل (D)</span><b>{showMoney(data.kpis?.total_delivery_fees)}</b></div>
          <div><span>عمولات المنصة (C)</span><b>{showValue(data.kpis?.platform_commission_revenue)}</b></div>
          <div><span>نسبة العمولة</span><b>{data.kpis?.commissionRatePercent == null ? 'غير محددة' : String(data.kpis.commissionRatePercent) + '%'}</b></div>
        </div>
        <div className="wa-dashboard-grid">
          <section className="wa-panel">
            <div className="wa-panel-head"><div><h3>أحدث الطلبات</h3><p>أحدث الطلبات المسجلة في المنصة</p></div><button className="wa-link" onClick={() => goTo('orders')}>عرض الكل ←</button></div>
            {recent.length === 0 ? <EmptyState title="لا توجد طلبات بعد" description="ستظهر الطلبات هنا عند بدء الزبائن باستخدام المنصة." /> : (
              <div className="wa-table-wrap"><table className="wa-table"><thead><tr><th>رقم الطلب</th><th>الحالة</th><th>الطعام</th><th>التوصيل</th><th>التاريخ</th></tr></thead><tbody>
                {recent.map((order) => <tr key={order.id}><td className="wa-strong">{showValue(order.order_number)}</td><td><Status value={order.status} /></td><td>{showMoney(order.food_amount_f)}</td><td>{showMoney(order.delivery_fee_d)}</td><td>{showDate(order.created_at)}</td></tr>)}
              </tbody></table></div>
            )}
          </section>
          <section className="wa-panel">
            <div className="wa-panel-head"><div><h3>مهام تحتاج إلى متابعة</h3><p>عدد العناصر التي تنتظر إجراءً</p></div></div>
            <div className="wa-alert-list">
              {alerts.map((item) => <button key={item.key} className="wa-alert-item" onClick={() => goTo(item.key)}><span>{item.label}</span><b>{item.count}</b></button>)}
            </div>
          </section>
        </div>
        <div className="wa-panel wa-quick-panel">
          <div className="wa-panel-head"><div><h3>الوصول السريع</h3><p>اختصارات إلى أهم مهام التشغيل</p></div></div>
          <div className="wa-quick-grid">
            {navigation.filter((item) => ['orders', 'restaurants', 'drivers', 'zones', 'topups', 'settlements'].includes(item.key)).map((item) =>
              <button key={item.key} className="wa-quick-item" onClick={() => goTo(item.key)}><span>{item.icon}</span><b>{item.label}</b><i>←</i></button>
            )}
          </div>
        </div>
      </>
    );
  }

  function renderOrders() {
    return (
      <section className="wa-panel">
        <div className="wa-panel-head"><div><h3>الطلبات</h3><p>الإسناد متاح للطلب الجاهز، ويطابق النظام منطقة السائق مع منطقة الطلب.</p></div><span className="wa-count">{data.orders.length} طلب</span></div>
        {filteredOrders.length === 0 ? <EmptyState title="لا توجد طلبات مطابقة" description="عند تسجيل الطلبات ستظهر هنا مع تفاصيلها وحالاتها." /> : (
          <div className="wa-table-wrap"><table className="wa-table"><thead><tr><th>الطلب</th><th>الحالة</th><th>قيمة الطعام F</th><th>التوصيل D</th><th>السائق</th><th>الإجراء</th></tr></thead><tbody>
            {filteredOrders.map((order) => {
              const eligible = availableDriversForOrder(order);
              const assigned = data.drivers.find((driver) => driver.id === order.driver_id);
              return <tr key={order.id}>
                <td><b>{showValue(order.order_number)}</b><small className="wa-cell-note">{showDate(order.created_at)}</small></td>
                <td><Status value={order.status} /></td>
                <td>{showMoney(order.food_amount_f)}</td>
                <td>{showMoney(order.delivery_fee_d)}<small className="wa-cell-note">{order.delivery_fee_paid_by === 'RESTAURANT' ? 'على المطعم' : 'على الزبون'}</small></td>
                <td>{assigned ? showValue(assigned.full_name) : 'غير مسند'}</td>
                <td>{order.status === 'READY' ? (
                  <div className="wa-inline-action">
                    <select className="wa-select wa-select-small" value={orderDrivers[order.id] || ''} onChange={(event) => setOrderDrivers((old) => ({ ...old, [order.id]: event.target.value }))}>
                      <option value="">اختر سائقاً</option>
                      {eligible.map((driver) => <option key={driver.id} value={driver.id}>{driver.full_name} · {driver.phone}</option>)}
                    </select>
                    <button className="wa-button wa-button-primary wa-button-small" disabled={!orderDrivers[order.id] || busyAction === 'assign-' + order.id} onClick={() => void runAction('assign-' + order.id, () => waselApi.assignDriver(order.id, orderDrivers[order.id]), 'تم إرسال عرض التوصيل إلى السائق.')}>إسناد</button>
                    {eligible.length === 0 && <small className="wa-cell-note">لا يوجد سائق متاح في المنطقة</small>}
                  </div>
                ) : <span className="wa-muted">—</span>}</td>
              </tr>;
            })}
          </tbody></table></div>
        )}
      </section>
    );
  }

  function renderRestaurants() {
    const term = search.trim().toLowerCase();
    const rows = data.restaurants.filter((item) => !term || String(item.name_ar || '').toLowerCase().includes(term) || String(item.owner_phone || '').includes(term));
    const mapped = rows.filter((item) => !item.deleted_at && Number.isFinite(Number(item.location_lat)) && Number.isFinite(Number(item.location_lng)));
    const closeDelete = () => { setDeleteRestaurantId(''); setDeletePassword(''); setDeleteReason(''); };
    return <>
      <section className="wa-panel">
        <div className="wa-panel-head"><div><h3>خريطة المطاعم</h3><p><span className="wa-map-legend wa-map-legend-open" /> متصل ومفتوح <span className="wa-map-legend wa-map-legend-closed" /> مغلق أو غير نشط</p></div><span className="wa-count">{mapped.length} موقع</span></div>
        <div className="wa-restaurants-map">
          <MapContainer center={[33.5138, 36.2765]} zoom={12} scrollWheelZoom={false} style={{ height: '100%', minHeight: '320px', width: '100%' }}><MapResizeInvalidator />
            <TileLayer attribution='&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>' url="https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png" />
            {mapped.map((restaurant) => {
              const isOpen = restaurant.is_open_now === true && !restaurant.deleted_at;
              const pin = divIcon({
                className: 'wa-map-pin-shell',
                html: '<span class="wa-map-pin ' + (isOpen ? 'open' : 'closed') + '"></span>',
                iconSize: [18, 18],
                iconAnchor: [9, 9],
              });
              return <Marker key={restaurant.id} position={[Number(restaurant.location_lat), Number(restaurant.location_lng)]} icon={pin}>
                <Popup><b>{showValue(restaurant.name_ar)}</b><br />{isOpen ? 'مفتوح' : 'مغلق'}<br /><button className="wa-button wa-button-small" onClick={() => void openRestaurantDetails(restaurant.id)}>معاينة المطعم</button></Popup>
              </Marker>;
            })}
          </MapContainer>
        </div>
      </section>
      {restaurantDetails && <section className="wa-panel wa-restaurant-preview">
        <div className="wa-panel-head"><div><h3>معاينة المطعم: {showValue(restaurantDetails.restaurant?.name_ar)}</h3><p>تفاصيل الحساب والقائمة وسجل الطلبات.</p></div><button className="wa-button" onClick={() => setRestaurantDetails(null)}>إغلاق المعاينة</button></div>
        {restaurantDetails.restaurant?.cover_image_url && <img className="wa-restaurant-preview-cover" src={restaurantDetails.restaurant.cover_image_url} alt="" />}
        <div className="wa-facts">
          <span>المالك: <b>{showValue(restaurantDetails.restaurant?.owner_name)}</b></span>
          <span>الهاتف: <b>{showValue(restaurantDetails.restaurant?.owner_phone)}</b></span>
          <span>البريد: <b>{showValue(restaurantDetails.restaurant?.owner_email)}</b></span>
          <span>العنوان: <b>{showValue(restaurantDetails.restaurant?.address_text)}</b></span>
          <span>المدينة/المنطقة: <b>{showValue(restaurantDetails.restaurant?.city_name)} · {showValue(restaurantDetails.restaurant?.zone_name_ar)}</b></span>
          <span>الطلبات: <b>{showValue(restaurantDetails.orders?.total_orders)} (نشطة: {showValue(restaurantDetails.orders?.active_orders)})</b></span>
          <span>الحد الأدنى: <b>{showMoney(restaurantDetails.restaurant?.min_order_amount)}</b></span>
          <span>أجرة التوصيل: <b>{showMoney(restaurantDetails.restaurant?.delivery_fee)}</b></span>
        </div>
        <h4>الأقسام والأصناف</h4>
        {(restaurantDetails.categories || []).map((category: Row) => <div className="wa-preview-category" key={category.id}><b>{showValue(category.name_ar)}</b>
          {(restaurantDetails.products || []).filter((product: Row) => product.category_id === category.id).map((product: Row) => <div className="wa-preview-product" key={product.id}>
            <div className="wa-preview-product-main">
              <b>{showValue(product.name_ar)} · {showMoney(product.price)}</b>
              <small>{product.is_available ? 'متاح' : 'غير متاح'}</small>
              <div className="wa-preview-images">{(product.images || []).map((image: Row) => <img key={image.id} src={image.image_url} alt={product.name_ar} />)}</div>
            </div>
          </div>)}
        </div>)}
      </section>}
      <section className="wa-panel">
        <div className="wa-panel-head"><div><h3>إدارة المطاعم</h3><p>معاينة كاملة، متابعة الحالة، وتعديل موقع المطعم. الحذف يتطلب كلمة مرور المدير.</p></div><span className="wa-count">{rows.length} مطعم</span></div>
        {rows.length === 0 ? <EmptyState title="لا توجد مطاعم لعرضها" description="ستظهر طلبات الانضمام والمطاعم المسجلة هنا." /> :
          <div className="wa-record-list">{rows.map((restaurant) => <article className="wa-record" key={restaurant.id}>
            <div className="wa-record-top"><div><h4>{showValue(restaurant.name_ar)}</h4><p>{showValue(restaurant.description_ar)}</p></div><Status value={restaurant.deleted_at ? 'DELETED' : restaurant.status} /></div>
            <div className="wa-facts"><span>المالك: <b>{showValue(restaurant.owner_name)}</b></span><span>الهاتف: <b>{showValue(restaurant.owner_phone)}</b></span><span>العنوان: <b>{showValue(restaurant.address_text)}</b></span><span>المنطقة: <b>{showValue(restaurant.zone_name_ar)}</b></span><span>أجرة التوصيل: <b>{showMoney(restaurant.delivery_fee)}</b></span><span>الحالة: <b>{restaurant.deleted_at ? 'محذوف من العرض' : restaurant.is_temporarily_closed ? 'مغلق مؤقتاً' : restaurant.is_open_now ? 'مفتوح الآن' : restaurant.status === 'ACTIVE' ? 'خارج ساعات العمل' : 'غير نشط'}</b></span></div>
            <div className="wa-review-actions">
              <button className="wa-button wa-button-primary" onClick={() => void openRestaurantDetails(restaurant.id)}>معاينة كل بيانات المطعم</button>
              {!restaurant.deleted_at && <button className="wa-button wa-button-danger" onClick={() => { setDeleteRestaurantId(restaurant.id); setDeleteReason(''); setDeletePassword(''); }}>حذف المطعم</button>}
            </div>
            {!restaurant.deleted_at && <div className="wa-review-actions">
              <input className="wa-input" inputMode="decimal" aria-label="خط العرض" placeholder="خط العرض" value={restaurantLocations[restaurant.id]?.lat ?? String(restaurant.location_lat ?? '')} onChange={(event) => setRestaurantLocations((old) => ({ ...old, [restaurant.id]: { lat: event.target.value, lng: old[restaurant.id]?.lng ?? String(restaurant.location_lng ?? ''), reason: old[restaurant.id]?.reason ?? '' } }))} />
              <input className="wa-input" inputMode="decimal" aria-label="خط الطول" placeholder="خط الطول" value={restaurantLocations[restaurant.id]?.lng ?? String(restaurant.location_lng ?? '')} onChange={(event) => setRestaurantLocations((old) => ({ ...old, [restaurant.id]: { lat: old[restaurant.id]?.lat ?? String(restaurant.location_lat ?? ''), lng: event.target.value, reason: old[restaurant.id]?.reason ?? '' } }))} />
              <input className="wa-input" placeholder="سبب تعديل الموقع — مطلوب" value={restaurantLocations[restaurant.id]?.reason ?? ''} onChange={(event) => setRestaurantLocations((old) => ({ ...old, [restaurant.id]: { lat: old[restaurant.id]?.lat ?? String(restaurant.location_lat ?? ''), lng: old[restaurant.id]?.lng ?? String(restaurant.location_lng ?? ''), reason: old[restaurant.id]?.reason ?? '' } }))} />
              <button className="wa-button wa-button-primary" disabled={busyAction === 'restaurant-location-' + restaurant.id} onClick={() => {
                const point = restaurantLocations[restaurant.id] || { lat: String(restaurant.location_lat ?? ''), lng: String(restaurant.location_lng ?? ''), reason: '' };
                const lat = Number(point.lat); const lng = Number(point.lng);
                if (!point.lat.trim() || !point.lng.trim() || !Number.isFinite(lat) || lat < -90 || lat > 90 || !Number.isFinite(lng) || lng < -180 || lng > 180) { setError('أدخل إحداثيات صحيحة للمطعم.'); return; }
                if (point.reason.trim().length < 3) { setError('اكتب سبب تعديل الموقع من 3 أحرف على الأقل.'); return; }
                void runAction('restaurant-location-' + restaurant.id, () => waselApi.updateAdminRestaurantLocation(restaurant.id, lat, lng, point.reason), 'تم تحديث موقع المطعم وتسجيله في سجل النشاط.');
              }}>حفظ موقع المطعم</button>
            </div>}
            {restaurant.status === 'PENDING_REVIEW' && !restaurant.deleted_at && <div className="wa-review-actions">
              {restaurantApprovalIssue(restaurant) && <small className="wa-cell-note">{restaurantApprovalIssue(restaurant)}</small>}
              <input className="wa-input" placeholder="سبب القرار — مطلوب" value={restaurantReasons[restaurant.id] || ''} onChange={(event) => setRestaurantReasons((old) => ({ ...old, [restaurant.id]: event.target.value }))} />
              <button className="wa-button wa-button-primary" disabled={busyAction === 'restaurant-' + restaurant.id || Boolean(restaurantApprovalIssue(restaurant))} onClick={() => {
                const reason = restaurantReasons[restaurant.id] || '';
                if (reason.trim().length < 3) { setError('اكتب سبب اعتماد واضحاً من 3 أحرف على الأقل.'); return; }
                void runAction('restaurant-' + restaurant.id, () => waselApi.reviewAdminRestaurant(restaurant.id, 'ACTIVE', reason), 'تم اعتماد المطعم.');
              }}>اعتماد المطعم</button>
              <button className="wa-button wa-button-danger" disabled={busyAction === 'restaurant-' + restaurant.id} onClick={() => {
                const reason = restaurantReasons[restaurant.id] || '';
                if (reason.trim().length < 3) { setError('اكتب سبب الرفض من 3 أحرف على الأقل.'); return; }
                void runAction('restaurant-' + restaurant.id, () => waselApi.reviewAdminRestaurant(restaurant.id, 'SUSPENDED', reason), 'تم رفض الطلب وتحديث حالته.');
              }}>رفض الطلب</button>
            </div>}
          </article>)}</div>
        }
      </section>
      {deleteRestaurantId && <div className="wa-modal-backdrop" onClick={closeDelete}>
        <section className="wa-modal" onClick={(event) => event.stopPropagation()}>
          <h3>تأكيد حذف المطعم</h3>
          <p>سيختفي المطعم من واجهة الزبائن، مع الاحتفاظ بالطلبات والسجلات المالية لأغراض التدقيق.</p>
          <label>كلمة مرور المدير<input className="wa-input" type="password" autoComplete="current-password" value={deletePassword} onChange={(event) => setDeletePassword(event.target.value)} /></label>
          <label>سبب الحذف<input className="wa-input" value={deleteReason} onChange={(event) => setDeleteReason(event.target.value)} placeholder="اكتب سبباً واضحاً للحذف" /></label>
          <div className="wa-review-actions">
            <button className="wa-button" onClick={closeDelete}>إلغاء</button>
            <button className="wa-button wa-button-danger" disabled={busyAction === 'delete-restaurant' || deletePassword.length < 8 || deleteReason.trim().length < 3} onClick={() => {
              void runAction('delete-restaurant', () => waselApi.deleteAdminRestaurant(deleteRestaurantId, deletePassword, deleteReason), 'تم حذف المطعم من المنصة مع الاحتفاظ بسجلاته.').then(closeDelete);
            }}>تأكيد الحذف</button>
          </div>
        </section>
      </div>}
    </>;
  }

  async function openRestaurantDetails(restaurantId: string) {
    setBusyAction('restaurant-details-' + restaurantId);
    setError('');
    try {
      const details = await waselApi.getAdminRestaurantDetails(restaurantId);
      setRestaurantDetails(details);
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : 'تعذر تحميل معاينة المطعم.');
    } finally {
      setBusyAction('');
    }
  }

  function renderDrivers() {
    const term = search.trim().toLowerCase();
    const rows = data.drivers.filter((item) => !term || String(item.full_name || '').toLowerCase().includes(term) || String(item.phone || '').includes(term));
    const activeZones = data.zones.filter((zone) => zone.is_active);
    return <section className="wa-panel">
      <div className="wa-panel-head"><div><h3>السائقون</h3><p>لا يُعتمد السائق إلا بعد اختيار منطقة خدمة نشطة.</p></div><span className="wa-count">{rows.length} سائق</span></div>
      {rows.length === 0 ? <EmptyState title="لا توجد حسابات سائقين" description="ستظهر الحسابات المسجلة هنا بعد إنشاء أول حساب سائق." /> :
        <div className="wa-record-list">{rows.map((driver) => <article className="wa-record" key={driver.id}>
          <div className="wa-record-top"><div><h4>{showValue(driver.full_name)}{driver.is_test_account ? ' · حساب اختبار' : ''}</h4><p>{showValue(driver.phone)} · {showValue(driver.email)}</p></div><Status value={driver.is_verified ? 'ACTIVE' : 'PENDING_REVIEW'} /></div>
          <div className="wa-facts"><span>الاتصال: <b>{driver.is_online ? 'متصل' : 'غير متصل'}</b></span><span>التوفر: <b>{driver.is_available_for_dispatch ? 'متاح' : 'غير متاح'}</b></span><span>المنطقة: <b>{showValue(driver.zone_name_ar)}</b></span><span>رصيد العمولات: <b>{showValue(driver.prepaid_balance_p)}</b></span></div>
          <div className="wa-review-actions">
            <select className="wa-select" value={driverZones[driver.id] ?? driver.zone_id ?? ''} onChange={(event) => setDriverZones((old) => ({ ...old, [driver.id]: event.target.value }))}>
              <option value="">اختر منطقة خدمة</option>
              {activeZones.map((zone) => <option key={zone.id} value={zone.id}>{zone.name_ar} · {zone.city_name}</option>)}
            </select>
            <input className="wa-input" placeholder="سبب المراجعة — مطلوب" value={driverReasons[driver.id] || ''} onChange={(event) => setDriverReasons((old) => ({ ...old, [driver.id]: event.target.value }))} />
            {!driver.is_verified ? <button className="wa-button wa-button-primary" disabled={busyAction === 'driver-' + driver.id} onClick={() => {
              const reason = driverReasons[driver.id] || '';
              const zoneId = driverZones[driver.id] ?? driver.zone_id;
              if (!zoneId) { setError('اختر منطقة خدمة قبل اعتماد السائق.'); return; }
              if (reason.trim().length < 3) { setError('اكتب سبب الاعتماد من 3 أحرف على الأقل.'); return; }
              void runAction('driver-' + driver.id, () => waselApi.reviewDriverVerification(driver.id, true, zoneId, reason), 'تم اعتماد السائق وربطه بمنطقة الخدمة.');
            }}>اعتماد السائق</button> : <button className="wa-button wa-button-danger" disabled={busyAction === 'driver-' + driver.id} onClick={() => {
              const reason = driverReasons[driver.id] || '';
              if (reason.trim().length < 3) { setError('اكتب سبب إلغاء الاعتماد من 3 أحرف على الأقل.'); return; }
              void runAction('driver-' + driver.id, () => waselApi.reviewDriverVerification(driver.id, false, null, reason), 'تم إلغاء اعتماد السائق.');
            }}>إلغاء الاعتماد</button>}
          </div>
        </article>)}</div>
      }
    </section>;
  }

  function renderZones() {
    const updateZone = (field: string, value: string) => setZoneForm((old) => ({ ...old, [field]: value }));
    async function submitZone(event: React.FormEvent) {
      event.preventDefault();
      let parsed: Row;
      try { parsed = JSON.parse(zoneForm.coveragePolygonGeoJson); } catch { setError('صيغة GeoJSON غير صحيحة.'); return; }
      if (parsed.type !== 'Polygon' || !Array.isArray(parsed.coordinates)) { setError('يجب أن تكون الحدود من نوع Polygon.'); return; }
      if (!zoneForm.nameAr.trim() || !/^\d+(\.\d{1,2})?$/.test(zoneForm.baseDeliveryFee)) { setError('تحقق من اسم المنطقة ورسوم التوصيل.'); return; }
      const lat = Number(zoneForm.centerLat);
      const lng = Number(zoneForm.centerLng);
      if (!Number.isFinite(lat) || lat < -90 || lat > 90 || !Number.isFinite(lng) || lng < -180 || lng > 180) { setError('إحداثيات مركز المنطقة غير صحيحة.'); return; }
      await runAction('create-zone', () => waselApi.createAdminServiceZone({
        cityName: zoneForm.cityName, nameAr: zoneForm.nameAr, centerLat: lat, centerLng: lng,
        baseDeliveryFee: zoneForm.baseDeliveryFee, coveragePolygonGeoJson: zoneForm.coveragePolygonGeoJson,
      }), 'تم إنشاء منطقة الخدمة.');
      setZoneForm({ cityName: 'دمشق', nameAr: '', baseDeliveryFee: '', centerLat: '', centerLng: '', coveragePolygonGeoJson: '' });
    }
    return <>
      <section className="wa-panel">
        <div className="wa-panel-head"><div><h3>إضافة منطقة خدمة</h3><p>تحتاج كل منطقة إلى مركز جغرافي ومضلع GeoJSON صالح.</p></div></div>
        <form className="wa-form-grid" onSubmit={submitZone}>
          <label>المدينة<input className="wa-input" value={zoneForm.cityName} onChange={(event) => updateZone('cityName', event.target.value)} required /></label>
          <label>اسم المنطقة<input className="wa-input" value={zoneForm.nameAr} onChange={(event) => updateZone('nameAr', event.target.value)} placeholder="مثال: وسط دمشق" required /></label>
          <label>أجرة التوصيل الأساسية<input className="wa-input" inputMode="decimal" value={zoneForm.baseDeliveryFee} onChange={(event) => updateZone('baseDeliveryFee', event.target.value)} placeholder="اترك العملة غير مفترضة" required /></label>
          <label>خط العرض لمركز المنطقة<input className="wa-input" type="number" step="any" value={zoneForm.centerLat} onChange={(event) => updateZone('centerLat', event.target.value)} required /></label>
          <label>خط الطول لمركز المنطقة<input className="wa-input" type="number" step="any" value={zoneForm.centerLng} onChange={(event) => updateZone('centerLng', event.target.value)} required /></label>
          <label className="wa-form-wide">حدود التغطية GeoJSON<textarea className="wa-input wa-textarea" rows={5} value={zoneForm.coveragePolygonGeoJson} onChange={(event) => updateZone('coveragePolygonGeoJson', event.target.value)} placeholder='{"type":"Polygon","coordinates":[[[...]]]} ' required /></label>
          <div className="wa-form-wide"><button className="wa-button wa-button-primary" type="submit" disabled={busyAction === 'create-zone'}>حفظ منطقة الخدمة</button></div>
        </form>
      </section>
      <section className="wa-panel">
        <div className="wa-panel-head"><div><h3>المناطق المسجلة</h3><p>المناطق النشطة ذات الحدود الجغرافية هي التي تقبل الطلبات.</p></div><span className="wa-count">{data.zones.length} منطقة</span></div>
        {data.zones.length === 0 ? <EmptyState title="لم تُضف مناطق خدمة بعد" description="أنشئ أول منطقة قبل اعتماد المطاعم والسائقين." /> :
          <div className="wa-zone-grid">{data.zones.map((zone) => <article className="wa-zone-card" key={zone.id}><div className="wa-record-top"><h4>{showValue(zone.name_ar)}</h4><Status value={zone.is_active ? 'ACTIVE' : 'SUSPENDED'} /></div><p>{showValue(zone.city_name)}</p><div className="wa-facts"><span>الأجرة الأساسية: <b>{showMoney(zone.base_delivery_fee)}</b></span><span>{zone.has_coverage_polygon ? 'حدود جغرافية متوفرة' : 'لا توجد حدود جغرافية'}</span></div></article>)}</div>
        }
      </section>
    </>;
  }

  function renderWallets() {
    return <section className="wa-panel">
      <div className="wa-panel-head"><div><h3>محافظ السائقين</h3><p>الرصيد المسبق مخصص لخصم عمولة المنصة فقط، وليس النقد المحصل أو أرباح السائق.</p></div><span className="wa-count">{data.drivers.length} سائق</span></div>
      {data.drivers.length === 0 ? <EmptyState title="لا توجد محافظ معروضة" description="ستظهر أرصدة السائقين بعد تسجيل حساباتهم." /> :
        <div className="wa-table-wrap"><table className="wa-table"><thead><tr><th>السائق</th><th>رقم الهاتف</th><th>حالة الحساب</th><th>الاتصال</th><th>الرصيد المسبق P</th></tr></thead><tbody>
          {data.drivers.map((driver) => <tr key={driver.id}><td className="wa-strong">{showValue(driver.full_name)}</td><td>{showValue(driver.phone)}</td><td><Status value={driver.is_verified ? 'ACTIVE' : 'PENDING_REVIEW'} /></td><td>{driver.is_online ? 'متصل' : 'غير متصل'}</td><td className="wa-strong">{showValue(driver.prepaid_balance_p)}</td></tr>)}
        </tbody></table></div>
      }
    </section>;
  }

  function renderTopups() {
    const term = search.trim().toLowerCase();
    const rows = data.topups.filter((item) => !term || String(item.driver_name || '').toLowerCase().includes(term) || String(item.driver_phone || '').includes(term));
    return <section className="wa-panel">
      <div className="wa-panel-head"><div><h3>طلبات شحن الرصيد</h3><p>لا يُضاف الرصيد إلا بعد اعتماد الإدارة.</p></div><span className="wa-count">{pendingTopups} بانتظار المراجعة</span></div>
      {rows.length === 0 ? <EmptyState title="لا توجد طلبات شحن" description="ستظهر الطلبات الجديدة هنا عند تقديم السائقين لطلبات الشحن." /> :
        <div className="wa-record-list">{rows.map((topup) => <article className="wa-record" key={topup.id}>
          <div className="wa-record-top"><div><h4>{showValue(topup.driver_name)}</h4><p>{showValue(topup.driver_phone)} · {showValue(topup.driver_email)}</p></div><Status value={topup.status} /></div>
          <div className="wa-facts"><span>المبلغ: <b>{showMoney(topup.amount)}</b></span><span>الطريقة: <b>{topup.method === 'CASH_AT_OFFICE' ? 'نقداً لدى مسؤول المنصة' : 'تحويل مالي'}</b></span><span>مرجع الإثبات: <b>{showValue(topup.proof_reference)}</b></span><span>تاريخ الطلب: <b>{showDate(topup.created_at)}</b></span></div>
          {topup.proof_file_url && <a className="wa-proof-link" href={topup.proof_file_url} target="_blank" rel="noreferrer">فتح ملف إثبات التحويل ↗</a>}
          {topup.status === 'PENDING' && <div className="wa-review-actions">
            <input className="wa-input" placeholder="سبب الاعتماد أو الرفض — مطلوب" value={topupReasons[topup.id] || ''} onChange={(event) => setTopupReasons((old) => ({ ...old, [topup.id]: event.target.value }))} />
            <button className="wa-button wa-button-primary" disabled={busyAction === 'topup-' + topup.id} onClick={() => {
              const reason = topupReasons[topup.id] || '';
              if (reason.trim().length < 3) { setError('اكتب سبب اعتماد واضحاً.'); return; }
              void runAction('topup-' + topup.id, () => waselApi.reviewAdminTopup(topup.id, true, reason), 'تم اعتماد الشحن وإضافة الرصيد.');
            }}>اعتماد الشحن</button>
            <button className="wa-button wa-button-danger" disabled={busyAction === 'topup-' + topup.id} onClick={() => {
              const reason = topupReasons[topup.id] || '';
              if (reason.trim().length < 3) { setError('اكتب سبب الرفض.'); return; }
              void runAction('topup-' + topup.id, () => waselApi.reviewAdminTopup(topup.id, false, reason), 'تم رفض طلب الشحن.');
            }}>رفض الطلب</button>
          </div>}
        </article>)}</div>
      }
    </section>;
  }

  function renderSettlements() {
    return <section className="wa-panel">
      <div className="wa-panel-head"><div><h3>مستحقات أجور التوصيل</h3><p>هذه الذمم تخص الحالة التي يتحمل فيها المطعم أجرة التوصيل، وتُقفل بعد تحصيل موثق.</p></div><span className="wa-count">{data.receivables.length} ذمة غير مسددة</span></div>
      {data.receivables.length === 0 ? <EmptyState title="لا توجد مستحقات غير مسددة" description="ستظهر هنا مستحقات السائقين على المطاعم بعد إتمام الطلبات ذات الصلة." /> :
        <div className="wa-record-list">{data.receivables.map((item) => <article className="wa-record" key={item.id}>
          <div className="wa-record-top"><div><h4>{showValue(item.restaurant_name)}</h4><p>السائق: {showValue(item.driver_name)} · الطلب: {showValue(item.order_number)}</p></div><Status value="UNPAID" /></div>
          <div className="wa-facts"><span>المبلغ المستحق للسائق: <b>{showMoney(item.amount_d)}</b></span><span>رقم الهاتف: <b>{showValue(item.driver_phone)}</b></span><span>تاريخ الإنشاء: <b>{showDate(item.created_at)}</b></span></div>
          <div className="wa-review-actions">
            <input className="wa-input" placeholder="رقم مرجع التحصيل" value={settlementRefs[item.id] || ''} onChange={(event) => setSettlementRefs((old) => ({ ...old, [item.id]: event.target.value }))} />
            <input className="wa-input" placeholder="ملاحظات التسوية" value={settlementNotes[item.id] || ''} onChange={(event) => setSettlementNotes((old) => ({ ...old, [item.id]: event.target.value }))} />
            <button className="wa-button wa-button-primary" disabled={busyAction === 'settlement-' + item.id} onClick={() => {
              const referenceNumber = settlementRefs[item.id] || '';
              const notes = settlementNotes[item.id] || '';
              if (!referenceNumber.trim() || !notes.trim()) { setError('رقم المرجع وملاحظات التسوية إلزاميان.'); return; }
              void runAction('settlement-' + item.id, () => waselApi.recordAdminSettlement({
                restaurantId: item.restaurant_id, driverId: item.driver_id, receivableIds: [item.id], referenceNumber, notes,
              }), 'تم تسجيل التسوية وإغلاق الذمة.');
            }}>تأكيد التسوية</button>
          </div>
        </article>)}</div>
      }
    </section>;
  }

  function renderCommission() {
    const configuredRate = data.kpis?.commissionRatePercent;
    return <>
      <section className="wa-panel">
        <div className="wa-panel-head"><div><h3>نسبة عمولة المنصة</h3><p>العمولة تُحسب من أجرة التوصيل D فقط، ولا تُحسب من قيمة الطعام F.</p></div><Status value={configuredRate == null ? 'PENDING_REVIEW' : 'ACTIVE'} /></div>
        <div className="wa-current-rate"><span>النسبة الحالية</span><strong>{configuredRate == null ? 'غير محددة' : String(configuredRate) + '%'}</strong><small>لا توجد نسبة افتراضية. لن يُسجل خصم وهمي قبل ضبط النسبة.</small></div>
        {configuredRate == null && <div className="wa-note">إجراء مطلوب قبل التشغيل: يجب أن يحدد المدير نسبة العمولة. سيمنع النظام إنشاء طلب جديد حتى تُحفظ النسبة، ثم يثبتها على الطلب لحظة إنشائه حتى لا تتغير حساباته لاحقاً.</div>}
        <div className="wa-form-grid wa-form-compact">
          <label>النسبة الجديدة %<input className="wa-input" inputMode="decimal" value={commissionRate} onChange={(event) => setCommissionRate(event.target.value)} placeholder="مثال: 10" /></label>
          <label className="wa-form-wide">سبب التعديل<input className="wa-input" value={commissionReason} onChange={(event) => setCommissionReason(event.target.value)} placeholder="سبب واضح لتوثيق تغيير النسبة" /></label>
          <div className="wa-form-wide"><button className="wa-button wa-button-primary" disabled={busyAction === 'commission'} onClick={() => {
            const numeric = Number(commissionRate);
            if (!commissionRate.trim() || !Number.isFinite(numeric) || numeric < 0 || numeric > 100) { setError('أدخل نسبة صحيحة بين 0 و100.'); return; }
            if (commissionReason.trim().length < 3) { setError('سبب تعديل العمولة إلزامي.'); return; }
            void runAction('commission', () => waselApi.updateCommission(commissionRate.trim(), commissionReason.trim()), 'تم تحديث نسبة العمولة وتوثيق السبب.');
            setCommissionReason('');
          }}>حفظ نسبة العمولة</button></div>
        </div>
      </section>
      <section className="wa-panel">
        <div className="wa-panel-head"><div><h3>إعدادات التشغيل</h3><p>اترك حد التنبيه فارغاً لإبقائه معطلاً. التنبيه لا يحظر السائق.</p></div></div>
        <div className="wa-form-grid wa-form-compact">
          <label>حد تنبيه انخفاض رصيد السائق<input className="wa-input" inputMode="decimal" value={threshold} onChange={(event) => setThreshold(event.target.value)} placeholder="فارغ = غير مفعّل" /></label>
          <label>مهلة قبول عرض السائق بالثواني<input className="wa-input" type="number" min="10" max="300" value={offerTimeout} onChange={(event) => setOfferTimeout(event.target.value)} placeholder="القيمة الحالية على الخادم" /></label>
          <div className="wa-form-wide"><button className="wa-button wa-button-primary" disabled={busyAction === 'settings'} onClick={() => {
            const input: { lowBalanceWarningThreshold: string | null; driverOfferTimeoutSeconds?: number } = {
              lowBalanceWarningThreshold: threshold.trim() === '' ? null : threshold.trim(),
            };
            if (offerTimeout.trim() !== '') {
              const seconds = Number(offerTimeout);
              if (!Number.isInteger(seconds) || seconds < 10 || seconds > 300) { setError('مهلة العرض يجب أن تكون بين 10 و300 ثانية.'); return; }
              input.driverOfferTimeoutSeconds = seconds;
            }
            if (threshold.trim() !== '' && !/^\d+(\.\d{1,2})?$/.test(threshold.trim())) { setError('أدخل مبلغاً صحيحاً بمنزلتين عشريتين كحد أقصى.'); return; }
            void runAction('settings', () => waselApi.updateAdminSettings(input), 'تم حفظ إعدادات التشغيل.');
          }}>حفظ الإعدادات</button></div>
        </div>
        <div className="wa-note">العملة الرسمية وسياسات التسوية والإلغاء لم تُعتمد بعد؛ لا نضع لها قيماً افتراضية في اللوحة.</div>
      </section>
    </>;
  }

  function renderAccounts() {
    return (
      <section className="wa-panel">
        <div className="wa-panel-head">
          <div><h3>ربط الحسابات الموجودة</h3><p>هذه الحسابات لا تملك جلسة Supabase Auth بعد. إصدار الدعوة لا يرسل بريداً أو رسالة؛ انسخ الرمز وسلّمه لصاحب الحساب عبر قناة خاصة موثوقة.</p></div>
          <span className="wa-count">{data.unlinkedProfiles.length} حساب غير مربوط</span>
        </div>
        {issuedInvite && (
          <div className="wa-note" style={{marginBottom:16}}>
            <b>دعوة جاهزة لـ {issuedInvite.email}</b>
            <p>تنتهي: {showDate(issuedInvite.expiresAt)}. الرمز يظهر مرة واحدة هنا فقط؛ انسخه الآن واحتفظ به بشكل آمن.</p>
            <textarea className="wa-input" rows={3} readOnly value={issuedInvite.inviteToken} />
            <button className="wa-button wa-button-primary" onClick={() => {
              void navigator.clipboard.writeText(String(issuedInvite.inviteToken))
                .then(() => setNotice('تم نسخ رمز الدعوة. سلّمه لصاحب الحساب بشكل خاص.'))
                .catch(() => setError('تعذر النسخ تلقائياً؛ حدّد الرمز وانسخه يدوياً.'));
            }}>نسخ رمز الدعوة</button>
            <button className="wa-button wa-button-outline" style={{marginInlineStart:8}} onClick={() => setIssuedInvite(null)}>إخفاء الرمز</button>
          </div>
        )}
        {data.unlinkedProfiles.length === 0 ? (
          <EmptyState title="لا توجد حسابات غير مربوطة" description="بعد إنشاء الحسابات أو ربطها ستظهر حالتها هنا." />
        ) : (
          <div className="wa-table-wrap"><table className="wa-table">
            <thead><tr><th>الاسم</th><th>البريد</th><th>الهاتف</th><th>الأدوار</th><th>الإجراء</th></tr></thead>
            <tbody>{data.unlinkedProfiles.map((profile) => (
              <tr key={profile.app_user_id}>
                <td className="wa-strong">{showValue(profile.full_name)}</td>
                <td>{showValue(profile.email)}</td>
                <td>{showValue(profile.phone)}</td>
                <td>{Array.isArray(profile.roles) ? profile.roles.join('، ') : showValue(profile.roles)}</td>
                <td><button className="wa-button wa-button-primary" disabled={busyAction === profile.app_user_id || !profile.email}
                  onClick={() => void runAction(profile.app_user_id,
                    async () => { const invite = await waselApi.issueProfileInvite(profile.app_user_id); setIssuedInvite(invite); },
                    'تم إصدار دعوة ربط الحساب. انسخ الرمز وسلّمه لصاحبه بشكل خاص.')}>إصدار دعوة</button></td>
              </tr>
            ))}</tbody>
          </table></div>
        )}
      </section>
    );
  }

  function renderAudit() {
    const term = search.trim().toLowerCase();
    const rows = data.audit.filter((item) => !term || [item.action_type, item.entity_type, item.reason, item.request_reference].some((value) => String(value || '').toLowerCase().includes(term)));
    return <section className="wa-panel">
      <div className="wa-panel-head"><div><h3>سجل النشاط الإداري</h3><p>آخر 100 حدث محفوظ في سجل التدقيق، للقراءة فقط.</p></div><span className="wa-count">{rows.length} حدث</span></div>
      {rows.length === 0 ? <EmptyState title="لا توجد أحداث معروضة" description="ستظهر الإجراءات الإدارية هنا بعد تنفيذها." /> :
        <div className="wa-table-wrap"><table className="wa-table"><thead><tr><th>الإجراء</th><th>نوع العنصر</th><th>المعرّف</th><th>السبب</th><th>مرجع الطلب</th><th>التاريخ</th></tr></thead><tbody>
          {rows.map((item) => <tr key={item.id}><td className="wa-strong">{showValue(item.action_type)}</td><td>{showValue(item.entity_type)}</td><td className="wa-id-cell">{showValue(item.entity_id)}</td><td>{showValue(item.reason)}</td><td>{showValue(item.request_reference)}</td><td>{showDate(item.created_at)}</td></tr>)}
        </tbody></table></div>
      }
    </section>;
  }

  function renderPage() {
    if (view === 'dashboard') return renderDashboard();
    if (view === 'orders') return renderOrders();
    if (view === 'restaurants') return renderRestaurants();
    if (view === 'drivers') return renderDrivers();
    if (view === 'zones') return renderZones();
    if (view === 'wallets') return renderWallets();
    if (view === 'topups') return renderTopups();
    if (view === 'settlements') return renderSettlements();
    if (view === 'commission') return renderCommission();
    if (view === 'accounts') return renderAccounts();
    return renderAudit();
  }

  const showSearch = ['orders', 'restaurants', 'drivers', 'topups', 'audit'].includes(view);

  return (
    <div className="wa-admin-app" dir="rtl">
      <aside className={'wa-sidebar ' + (sidebarOpen ? 'is-open' : '')}>
        <div className="wa-brand">
          <img className="wa-brand-mark" src="/wasel-logo.svg" alt="واصل" />
          <span><b>واصل</b><small>WASEL PLATFORM</small></span>
        </div>
        <div className="wa-sidebar-caption">مساحة العمل</div>
        <nav className="wa-nav">
          {navigation.map((item, index) => (
            <React.Fragment key={item.key}>
              {(index === 0 || navigation[index - 1].group !== item.group) && <div className="wa-nav-group">{item.group}</div>}
              <button className={'wa-nav-item ' + (view === item.key ? 'active' : '')} onClick={() => goTo(item.key)}>
                <span className="wa-nav-icon">{item.icon}</span><span>{item.label}</span>
                {item.key === 'restaurants' && pendingRestaurants > 0 && <b className="wa-nav-count">{pendingRestaurants}</b>}
                {item.key === 'drivers' && pendingDrivers > 0 && <b className="wa-nav-count">{pendingDrivers}</b>}
                {item.key === 'topups' && pendingTopups > 0 && <b className="wa-nav-count">{pendingTopups}</b>}
              </button>
            </React.Fragment>
          ))}
        </nav>
        <div className="wa-sidebar-bottom">
          <div className="wa-support-card"><span>✓</span><b>مركز تشغيل واصل</b><p>تأكد من مراجعة الطلبات المالية والاعتمادات قبل إغلاق يوم العمل.</p></div>
          <div className="wa-profile">
            <span className="wa-avatar">{(session.email || 'W').slice(0, 1).toUpperCase()}</span>
            <span><b>{session.email}</b><small>مدير رئيسي · SUPER_ADMIN</small></span>
          </div>
        </div>
      </aside>

      {sidebarOpen && <button className="wa-sidebar-backdrop" aria-label="إغلاق القائمة" onClick={() => setSidebarOpen(false)} />}
      <main className="wa-main">
        <header className="wa-topbar">
          <div className="wa-topbar-title">
            <button className="wa-menu-toggle" onClick={() => setSidebarOpen((open) => !open)} aria-label="فتح القائمة">☰</button>
            <div><small>إدارة المنصة <span> / </span> {currentPage.label}</small><b>{currentPage.label}</b></div>
          </div>
          <div className="wa-topbar-actions">
            {showSearch && <input className="wa-search" value={search} onChange={(event) => setSearch(event.target.value)} placeholder="بحث في هذا القسم..." />}
            <span className="wa-connection"><i className={data.health?.database === 'connected' ? 'online' : 'offline'} />{data.health?.database === 'connected' ? 'متصل' : 'غير مؤكد'}</span>
            <button className="wa-icon-button" onClick={() => void refresh()} disabled={refreshing} title="تحديث البيانات">↻</button>
            <button className="wa-button wa-button-outline" onClick={onLogout}>تسجيل الخروج</button>
          </div>
        </header>
        <div className="wa-content">
          {error && <div className="wa-message wa-message-error"><b>تعذر تنفيذ العملية</b><span>{error}</span><button onClick={() => setError('')}>×</button></div>}
          {notice && <div className="wa-message wa-message-success"><b>تمت العملية</b><span>{notice}</span><button onClick={() => setNotice('')}>×</button></div>}
          <div className="wa-page-heading">
            <div><div className="wa-eyebrow"><span /> واصل · لوحة الإدارة</div><h1>{currentPage.label}</h1><p>{pageDescriptions[view]}</p></div>
            {view !== 'dashboard' && <button className="wa-button wa-button-outline" onClick={() => void refresh()} disabled={refreshing}>↻ تحديث</button>}
          </div>
          {loading ? <div className="wa-panel"><EmptyState title="جاري تحميل البيانات" description="يتم الاتصال بالخادم وقراءة بيانات لوحة الإدارة." /></div> : renderPage()}
          <footer className="wa-footer">واصل WASEL · لوحة الإدارة · البيانات المعروضة من الخادم</footer>
        </div>
      </main>
    </div>
  );
}
