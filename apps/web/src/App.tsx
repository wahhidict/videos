import React, { useEffect, useState } from 'react';
import { AuthSession, waselApi } from './api/client';
import { AdminWorkspace } from './AdminWorkspace';
import { waselSupabaseDataSourceEnabled } from './api/supabase';

export function App() {
  const [session, setSession] = useState<AuthSession | null>(() => waselApi.getSession());
  const [mode, setMode] = useState<'LOGIN' | 'REGISTER' | 'BOOTSTRAP'>('LOGIN');
  const [error, setError] = useState<string | null>(null);
  const [resetNotice, setResetNotice] = useState<string | null>(null);
  const [recoveryMode, setRecoveryMode] = useState(false);
  const [newPassword, setNewPassword] = useState('');
  const [confirmNewPassword, setConfirmNewPassword] = useState('');
  const [healthText, setHealthText] = useState<string>('جاري فحص اتصال الخادم...');

  // Form states
  const [fullName, setFullName] = useState('');
  const [email, setEmail] = useState('');
  const [phone, setPhone] = useState('');
  const [password, setPassword] = useState('');
  const [bootstrapSecret, setBootstrapSecret] = useState('');
  const [registerRole, setRegisterRole] = useState<'CUSTOMER' | 'DRIVER' | 'RESTAURANT_OWNER'>('CUSTOMER');
  const [restaurantName, setRestaurantName] = useState('');
  const [restaurantAddress, setRestaurantAddress] = useState('');

  // Role portal data
  const [restaurants, setRestaurants] = useState<any[]>([]);
  const [orders, setOrders] = useState<any[]>([]);
  const [driverData, setDriverData] = useState<{ wallet: any; transactions: any[]; receivables: any[] } | null>(null);
  const [adminKpis, setAdminKpis] = useState<any>(null);
  const [adminSettings, setAdminSettings] = useState<any>(null);
  const [lowBalanceThresholdInput, setLowBalanceThresholdInput] = useState('');
  const [adminZones, setAdminZones] = useState<any[]>([]);
  const [adminDrivers, setAdminDrivers] = useState<any[]>([]);
  const [adminRestaurants, setAdminRestaurants] = useState<any[]>([]);
  const [adminTopups, setAdminTopups] = useState<any[]>([]);
  const [adminReceivables, setAdminReceivables] = useState<any[]>([]);
  const [topupReviewReasons, setTopupReviewReasons] = useState<Record<string, string>>({});
  const [settlementReferences, setSettlementReferences] = useState<Record<string, string>>({});
  const [settlementNotes, setSettlementNotes] = useState<Record<string, string>>({});
  const [commRateInput, setCommRateInput] = useState('');
  const [commReasonInput, setCommReasonInput] = useState('');
  const [zoneCity, setZoneCity] = useState('دمشق');
  const [zoneName, setZoneName] = useState('');
  const [zoneBaseFee, setZoneBaseFee] = useState('');
  const [zoneCenterLat, setZoneCenterLat] = useState('');
  const [zoneCenterLng, setZoneCenterLng] = useState('');
  const [zonePolygon, setZonePolygon] = useState('');
  const [driverZoneSelections, setDriverZoneSelections] = useState<Record<string, string>>({});
  const [driverReviewReasons, setDriverReviewReasons] = useState<Record<string, string>>({});
  const [restaurantReviewReasons, setRestaurantReviewReasons] = useState<Record<string, string>>({});

  useEffect(() => {
    waselApi
      .health()
      .then((h) => setHealthText(`الخادم متصل (${h.database})`))
      .catch(() => setHealthText('تعذر الاتصال بقاعدة Supabase — تحقق من إعدادات الاتصال'));
  }, []);

  async function loadPortalData(activeSession: AuthSession) {
    try {
      setError(null);
      const [restList, orderList] = await Promise.all([
        waselApi.listRestaurants(),
        waselApi.listOrders(),
      ]);
      setRestaurants(restList);
      setOrders(orderList);

      if (activeSession.roles.includes('DRIVER')) {
        setDriverData(await waselApi.getDriverWallet());
      }
      if (activeSession.roles.includes('ADMIN') || activeSession.roles.includes('SUPER_ADMIN')) {
        const [kpis, settings, zones, drivers, restaurantApplications, topupRequests, receivables] = await Promise.all([
          waselApi.getAdminKpis(),
          waselApi.getAdminSettings(),
          waselApi.getAdminServiceZones(),
          waselApi.getAdminDrivers(),
          waselApi.getAdminRestaurants(),
          waselApi.getAdminTopups(),
          waselApi.getAdminReceivables(),
        ]);
        setAdminKpis(kpis);
        setAdminSettings(settings);
        setLowBalanceThresholdInput(settings.low_balance_warning_threshold?.toString() ?? '');
        setAdminZones(zones);
        setAdminDrivers(drivers);
        setAdminRestaurants(restaurantApplications);
        setAdminTopups(topupRequests);
        setAdminReceivables(receivables);
      }
    } catch (e: any) {
      setError(e.message);
    }
  }

  useEffect(() => {
    let mounted = true;
    void waselApi.restoreSession().then((activeSession) => {
      if (!mounted) return;
      setSession(activeSession);
      if (activeSession) void loadPortalData(activeSession);
    }).catch((e: any) => {
      if (mounted) setError(e.message);
    });

    const handleExpiredSession = () => {
      setRecoveryMode(false);
      setSession(null);
      setOrders([]);
      setDriverData(null);
      setAdminKpis(null);
    };
    const handleAuthState = () => {
      const activeSession = waselApi.getSession();
      setSession(activeSession);
      if (activeSession) void loadPortalData(activeSession);
    };
    const handlePasswordRecovery = () => {
      setRecoveryMode(true);
      setError(null);
      setResetNotice(null);
      setNewPassword('');
      setConfirmNewPassword('');
    };
    window.addEventListener('wasel:session-expired', handleExpiredSession);
    window.addEventListener('wasel:auth-state', handleAuthState);
    window.addEventListener('wasel:password-recovery', handlePasswordRecovery);
    return () => {
      mounted = false;
      window.removeEventListener('wasel:session-expired', handleExpiredSession);
      window.removeEventListener('wasel:auth-state', handleAuthState);
      window.removeEventListener('wasel:password-recovery', handlePasswordRecovery);
    };
  }, []);

  async function handlePasswordUpdate(e: React.FormEvent) {
    e.preventDefault();
    setError(null);
    if (newPassword.length < 8) {
      setError('كلمة المرور الجديدة يجب ألا تقل عن 8 أحرف.');
      return;
    }
    if (newPassword !== confirmNewPassword) {
      setError('تأكيد كلمة المرور غير مطابق.');
      return;
    }
    try {
      await waselApi.updatePassword(newPassword);
      setRecoveryMode(false);
      setNewPassword('');
      setConfirmNewPassword('');
      setPassword('');
      setResetNotice('تم تحديث كلمة المرور بنجاح. يمكنك متابعة استخدام لوحة الإدارة.');
    } catch (err: any) {
      setError(err.message || 'تعذر تحديث كلمة المرور.');
    }
  }

  async function handleAuthSubmit(e: React.FormEvent) {
    e.preventDefault();
    setError(null);
    try {
      let auth: AuthSession;
      if (mode === 'LOGIN') {
        auth = await waselApi.login(email, password);
      } else if (mode === 'REGISTER') {
        auth = await waselApi.register({ fullName, email, phone, password, role: registerRole, restaurantName, restaurantAddress });
      } else {
        auth = await waselApi.bootstrapSuperAdmin({ email, password }, bootstrapSecret);
      }
      setSession(auth);
      await loadPortalData(auth);
    } catch (err: any) {
      setError(err.message);
    }
  }

  function handleLogout() {
    setRecoveryMode(false);
    waselApi.setSession(null);
    setSession(null);
    setOrders([]);
    setDriverData(null);
    setAdminKpis(null);
  }

  const primaryRole: string | null = session?.roles?.[0] ?? null;

  return (
    <div className="wasel-shell">
      <header className="wasel-header">
        <div className="wasel-brand">
          <span>واصل | WASEL</span>
          <span className="wasel-badge">{healthText}</span>
        </div>
        {session && !recoveryMode && (
          <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
            <span className="wasel-badge">{session.email} ({primaryRole})</span>
            <button className="wasel-btn wasel-btn-outline" onClick={handleLogout}>
              تسجيل الخروج
            </button>
          </div>
        )}
      </header>

      <main className="wasel-container">
        {error && <div className="wasel-alert-error">{error}</div>}

        {recoveryMode ? (
          <section className="wasel-card" style={{ maxWidth: 480, margin: '24px auto' }}>
            <h2 style={{ marginTop: 0 }}>تعيين كلمة مرور جديدة</h2>
            <p className="wasel-badge">تم التحقق من رابط الاستعادة. اختر كلمة مرور جديدة لحسابك.</p>
            <form onSubmit={handlePasswordUpdate}>
              <input
                className="wasel-input"
                type="password"
                placeholder="كلمة المرور الجديدة — 8 أحرف على الأقل"
                value={newPassword}
                onChange={(e) => setNewPassword(e.target.value)}
                minLength={8}
                required
              />
              <input
                className="wasel-input"
                type="password"
                placeholder="تأكيد كلمة المرور الجديدة"
                value={confirmNewPassword}
                onChange={(e) => setConfirmNewPassword(e.target.value)}
                minLength={8}
                required
              />
              <button className="wasel-btn" type="submit" style={{ width: '100%' }}>حفظ كلمة المرور</button>
              <button className="wasel-btn wasel-btn-outline" type="button" style={{ width: '100%', marginTop: 8 }} onClick={handleLogout}>إلغاء</button>
            </form>
          </section>
        ) : !session ? (
          <section className="wasel-card" style={{ maxWidth: 480, margin: '24px auto' }}>
            <h2 style={{ marginTop: 0 }}>
              {mode === 'LOGIN'
                ? 'تسجيل الدخول إلى منصة واصل'
                : mode === 'REGISTER'
                ? 'إنشاء حساب جديد'
                : 'تهيئة أول مدير عام (Super Admin)'}
            </h2>

            <div style={{ display: 'flex', gap: 8, marginBottom: 16, flexWrap: 'wrap' }}>
              <button
                type="button"
                className={`wasel-btn ${mode === 'LOGIN' ? '' : 'wasel-btn-outline'}`}
                onClick={() => setMode('LOGIN')}
              >
                دخول
              </button>
              <button
                type="button"
                className={`wasel-btn ${mode === 'REGISTER' ? '' : 'wasel-btn-outline'}`}
                onClick={() => setMode('REGISTER')}
              >
                حساب جديد
              </button>
              <button
                type="button"
                className={`wasel-btn ${mode === 'BOOTSTRAP' ? '' : 'wasel-btn-outline'}`}
                onClick={() => setMode('BOOTSTRAP')}
              >
                تهيئة أول مدير
              </button>
            </div>

            <form onSubmit={handleAuthSubmit}>
              {mode === 'REGISTER' && (
                <>
                  <input
                    className="wasel-input"
                    placeholder="الاسم الكامل"
                    value={fullName}
                    onChange={(e) => setFullName(e.target.value)}
                    required
                  />
                  <input
                    className="wasel-input"
                    placeholder="رقم الهاتف"
                    value={phone}
                    onChange={(e) => setPhone(e.target.value)}
                    required
                  />
                </>
              )}

              {mode === 'BOOTSTRAP' && (
                <>
                  <p className="wasel-badge">استخدم حسابك الحالي الموثّق في واصل. لن يتم إنشاء حساب جديد في هذه الخطوة.</p>
                  <input
                    className="wasel-input"
                    type="password"
                    placeholder="رمز التهيئة لمرة واحدة"
                    value={bootstrapSecret}
                    onChange={(e) => setBootstrapSecret(e.target.value)}
                    minLength={32}
                    required
                  />
                </>
              )}

              <input
                className="wasel-input"
                type="email"
                placeholder="البريد الإلكتروني"
                value={email}
                onChange={(e) => setEmail(e.target.value)}
                required
              />
              <input
                className="wasel-input"
                type="password"
                placeholder="كلمة المرور (8 أحرف على الأقل)"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                required
              />

              {mode === 'REGISTER' && (
                <>
                  <select
                    className="wasel-input"
                    value={registerRole}
                    onChange={(e) => setRegisterRole(e.target.value as any)}
                  >
                    <option value="CUSTOMER">زبون</option>
                    <option value="DRIVER">سائق توصيل</option>
                    <option value="RESTAURANT_OWNER">صاحب مطعم</option>
                  </select>
                  {registerRole === 'RESTAURANT_OWNER' && (
                    <>
                      <input
                        className="wasel-input"
                        placeholder="اسم المطعم"
                        value={restaurantName}
                        onChange={(e) => setRestaurantName(e.target.value)}
                        required
                      />
                      <input
                        className="wasel-input"
                        placeholder="عنوان المطعم في دمشق"
                        value={restaurantAddress}
                        onChange={(e) => setRestaurantAddress(e.target.value)}
                        required
                      />
                    </>
                  )}
                  <p className="wasel-badge">حسابات الاختبار لا تحتاج رمز تحقق أو رفع وثائق. السائق والمطعم ينتظران اعتماد الإدارة قبل التشغيل.</p>
                </>
              )}

              <button className="wasel-btn" type="submit" style={{ width: '100%' }}>
                {mode === 'LOGIN' ? 'دخول' : mode === 'REGISTER' ? 'تسجيل' : 'تفعيل المدير العام'}
              </button>
              {mode === 'LOGIN' && waselSupabaseDataSourceEnabled && (
                <button
                  className="wasel-btn wasel-btn-outline"
                  type="button"
                  style={{ width: '100%', marginTop: 8 }}
                  onClick={async () => {
                    setError(null);
                    setResetNotice(null);
                    if (!email.trim()) {
                      setError('أدخل بريدك الإلكتروني أولاً ثم اطلب رابط إعادة التعيين.');
                      return;
                    }
                    try {
                      await waselApi.requestPasswordReset(email);
                      setResetNotice('إذا كان البريد مسجلاً، سيصلك رابط إعادة تعيين كلمة المرور. افحص الوارد والرسائل غير المرغوبة.');
                    } catch (e: any) {
                      setError(e.message);
                    }
                  }}
                >
                  نسيت كلمة المرور؟
                </button>
              )}
              {resetNotice && <p className="wasel-badge">{resetNotice}</p>}
            </form>
          </section>
        ) : (
          (primaryRole === 'ADMIN' || primaryRole === 'SUPER_ADMIN') ? (
            <AdminWorkspace session={session} onLogout={handleLogout} />
          ) : (
          <>
            {(primaryRole === 'ADMIN' || primaryRole === 'SUPER_ADMIN') && adminKpis && (
              <section className="wasel-card">
                <h2>لوحة إدارة واصل</h2>
                <div className="wasel-grid">
                  <div className="wasel-card">
                    <div>قيمة مبيعات الطعام (GMV)</div>
                    <strong>{adminKpis.food_gmv}</strong>
                  </div>
                  <div className="wasel-card">
                    <div>أجور التوصيل المحققة (D)</div>
                    <strong>{adminKpis.total_delivery_fees}</strong>
                  </div>
                  <div className="wasel-card">
                    <div>إيراد عمولات المنصة (C على D فقط)</div>
                    <strong>{adminKpis.platform_commission_revenue}</strong>
                  </div>
                  <div className="wasel-card">
                    <div>نسبة العمولة الحالية</div>
                    <strong>
                      {adminKpis.commissionRatePercent !== null
                        ? `${adminKpis.commissionRatePercent}%`
                        : 'غير محددة بعد'}
                    </strong>
                  </div>
                </div>
                <div style={{ marginTop: 12, display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                  <input
                    className="wasel-input"
                    style={{ maxWidth: 200, marginBottom: 0 }}
                    placeholder="نسبة العمولة على D %"
                    value={commRateInput}
                    onChange={(e) => setCommRateInput(e.target.value)}
                  />
                  <input
                    className="wasel-input"
                    style={{ maxWidth: 300, marginBottom: 0 }}
                    placeholder="سبب التعديل (إلزامي)"
                    value={commReasonInput}
                    onChange={(e) => setCommReasonInput(e.target.value)}
                  />
                  <button
                    className="wasel-btn wasel-btn-secondary"
                    onClick={async () => {
                      try {
                        await waselApi.updateCommission(commRateInput || null, commReasonInput);
                        await loadPortalData(session);
                      } catch (e: any) {
                        setError(e.message);
                      }
                    }}
                  >
                    حفظ العمولة
                  </button>
                </div>
              </section>
            )}

            {(primaryRole === 'ADMIN' || primaryRole === 'SUPER_ADMIN') && (
              <section className="wasel-card">
                <h2>حد تنبيه انخفاض رصيد السائق</h2>
                <p>
                  الحالة الحالية: {adminSettings?.low_balance_warning_threshold == null
                    ? 'غير محدد — التحذير معطّل'
                    : adminSettings.low_balance_warning_threshold}
                </p>
                <p>
                  العملة الرسمية: {adminSettings?.official_currency_label ?? 'غير محددة بعد'}.
                  اترك الحد فارغاً حتى تعتمد العملة والمبلغ المناسب. التحذير لا يحظر السائق تلقائياً.
                </p>
                <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                  <input
                    className="wasel-input"
                    style={{ maxWidth: 260, marginBottom: 0 }}
                    inputMode="decimal"
                    placeholder="حد التنبيه — فارغ لتعطيله"
                    value={lowBalanceThresholdInput}
                    onChange={(e) => setLowBalanceThresholdInput(e.target.value)}
                  />
                  <button
                    className="wasel-btn wasel-btn-secondary"
                    onClick={async () => {
                      try {
                        const value = lowBalanceThresholdInput.trim();
                        if (value !== '' && !/^\d+(\.\d{1,2})?$/.test(value)) {
                          throw new Error('أدخل مبلغاً صحيحاً بمنزلتين عشريتين كحد أقصى.');
                        }
                        await waselApi.updateAdminSettings({
                          lowBalanceWarningThreshold: value === '' ? null : value,
                        });
                        await loadPortalData(session);
                      } catch (e: any) {
                        setError(e.message);
                      }
                    }}
                  >حفظ حد التنبيه</button>
                </div>
              </section>
            )}

            {(primaryRole === 'ADMIN' || primaryRole === 'SUPER_ADMIN') && (
              <section className="wasel-card">
                <h2>مناطق الخدمة في النبك</h2>
                <p>لا تُقبل طلبات التوصيل إلا إذا وقع عنوان الزبون داخل المضلع الجغرافي النشط للمنطقة.</p>
                <form
                  onSubmit={async (e) => {
                    e.preventDefault();
                    try {
                      await waselApi.createAdminServiceZone({
                        cityName: zoneCity,
                        nameAr: zoneName,
                        centerLat: Number(zoneCenterLat),
                        centerLng: Number(zoneCenterLng),
                        baseDeliveryFee: zoneBaseFee,
                        coveragePolygonGeoJson: zonePolygon,
                      });
                      setZoneName('');
                      setZoneBaseFee('');
                      setZoneCenterLat('');
                      setZoneCenterLng('');
                      setZonePolygon('');
                      await loadPortalData(session);
                    } catch (e: any) {
                      setError(e.message);
                    }
                  }}
                >
                  <div className="wasel-grid">
                    <input className="wasel-input" value={zoneCity} onChange={(e) => setZoneCity(e.target.value)} placeholder="المدينة" required />
                    <input className="wasel-input" value={zoneName} onChange={(e) => setZoneName(e.target.value)} placeholder="اسم المنطقة" required />
                    <input className="wasel-input" value={zoneBaseFee} onChange={(e) => setZoneBaseFee(e.target.value)} placeholder="أجرة التوصيل الأساسية (قيمة فقط)" inputMode="decimal" pattern="\\d+(\\.\\d{1,2})?" required />
                    <input className="wasel-input" value={zoneCenterLat} onChange={(e) => setZoneCenterLat(e.target.value)} placeholder="خط العرض لمركز المنطقة" type="number" step="any" required />
                    <input className="wasel-input" value={zoneCenterLng} onChange={(e) => setZoneCenterLng(e.target.value)} placeholder="خط الطول لمركز المنطقة" type="number" step="any" required />
                  </div>
                  <textarea
                    className="wasel-input"
                    rows={5}
                    value={zonePolygon}
                    onChange={(e) => setZonePolygon(e.target.value)}
                    placeholder='GeoJSON Polygon لحدود المنطقة — مثال: {"type":"Polygon","coordinates":[[[...]]]}'
                    required
                  />
                  <button className="wasel-btn wasel-btn-secondary" type="submit">إضافة منطقة خدمة</button>
                </form>
                <div className="wasel-grid" style={{ marginTop: 16 }}>
                  {adminZones.map((zone) => (
                    <div className="wasel-card" key={zone.id}>
                      <strong>{zone.name_ar}</strong>
                      <p>{zone.city_name} — أجرة أساسية: {zone.base_delivery_fee}</p>
                      <span className="wasel-badge">{zone.is_active ? 'نشطة' : 'متوقفة'} — {zone.has_coverage_polygon ? 'حدود جغرافية مضبوطة' : 'بلا حدود'}</span>
                    </div>
                  ))}
                </div>
              </section>
            )}

            {(primaryRole === 'ADMIN' || primaryRole === 'SUPER_ADMIN') && (
              <section className="wasel-card">
                <h2>مراجعة واعتماد السائقين ({adminDrivers.filter((d) => !d.is_verified).length} بانتظار الاعتماد)</h2>
                <p>تعيين المنطقة واعتماد الحساب يتمان هنا. التحقق من الهوية والمستندات ما زال يدوياً خارج المنصة في هذه النسخة.</p>
                {adminDrivers.map((driver) => (
                  <div className="wasel-card" key={driver.id}>
                    <strong>{driver.full_name}</strong>
                    <p>{driver.phone} — {driver.is_verified ? 'معتمد' : 'غير معتمد'} — {driver.is_online ? 'متصل' : 'غير متصل'}</p>
                    <div className="wasel-grid">
                      <select
                        className="wasel-input"
                        value={driverZoneSelections[driver.id] ?? driver.zone_id ?? ''}
                        onChange={(e) => setDriverZoneSelections((current) => ({ ...current, [driver.id]: e.target.value }))}
                      >
                        <option value="">اختر منطقة الخدمة</option>
                        {adminZones.filter((z) => z.is_active).map((zone) => (
                          <option key={zone.id} value={zone.id}>{zone.name_ar} — {zone.city_name}</option>
                        ))}
                      </select>
                      <input
                        className="wasel-input"
                        placeholder="سبب المراجعة (إلزامي)"
                        value={driverReviewReasons[driver.id] ?? ''}
                        onChange={(e) => setDriverReviewReasons((current) => ({ ...current, [driver.id]: e.target.value }))}
                      />
                    </div>
                    <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                      <button
                        className="wasel-btn"
                        onClick={async () => {
                          try {
                            await waselApi.reviewDriverVerification(
                              driver.id,
                              true,
                              driverZoneSelections[driver.id] ?? driver.zone_id ?? null,
                              driverReviewReasons[driver.id] ?? '',
                            );
                            await loadPortalData(session);
                          } catch (e: any) {
                            setError(e.message);
                          }
                        }}
                      >اعتماد السائق</button>
                      <button
                        className="wasel-btn wasel-btn-outline"
                        onClick={async () => {
                          try {
                            await waselApi.reviewDriverVerification(
                              driver.id,
                              false,
                              null,
                              driverReviewReasons[driver.id] ?? '',
                            );
                            await loadPortalData(session);
                          } catch (e: any) {
                            setError(e.message);
                          }
                        }}
                      >إلغاء الاعتماد</button>
                    </div>
                  </div>
                ))}
              </section>
            )}

            {(primaryRole === 'ADMIN' || primaryRole === 'SUPER_ADMIN') && (
              <section className="wasel-card">
                <h2>طلبات انضمام المطاعم ({adminRestaurants.filter((r) => r.status === 'PENDING_REVIEW').length} قيد المراجعة)</h2>
                {adminRestaurants.filter((r) => r.status === 'PENDING_REVIEW').length === 0 ? (
                  <p>لا توجد طلبات مطاعم تنتظر المراجعة.</p>
                ) : (
                  adminRestaurants.filter((r) => r.status === 'PENDING_REVIEW').map((restaurant) => (
                    <div className="wasel-card" key={restaurant.id}>
                      <strong>{restaurant.name_ar}</strong>
                      <p>{restaurant.description_ar}</p>
                      <p>المالك: {restaurant.owner_name} — {restaurant.owner_phone} — {restaurant.owner_email}</p>
                      <p>العنوان: {restaurant.address_text}</p>
                      <p>منطقة الخدمة: {restaurant.zone_name_ar}</p>
                      <p>الحد الأدنى: {restaurant.min_order_amount} | أجرة التوصيل: {restaurant.delivery_fee} | يتحملها: {restaurant.delivery_fee_paid_by === 'CUSTOMER' ? 'الزبون' : 'المطعم'}</p>
                      <input
                        className="wasel-input"
                        placeholder="سبب القرار (إلزامي)"
                        value={restaurantReviewReasons[restaurant.id] ?? ''}
                        onChange={(e) => setRestaurantReviewReasons((current) => ({ ...current, [restaurant.id]: e.target.value }))}
                      />
                      <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                        <button
                          className="wasel-btn"
                          onClick={async () => {
                            try {
                              const reason = restaurantReviewReasons[restaurant.id] ?? '';
                              if (reason.trim().length < 3) throw new Error('أدخل سبب اعتماد واضحاً.');
                              await waselApi.reviewAdminRestaurant(restaurant.id, 'ACTIVE', reason);
                              await loadPortalData(session);
                            } catch (e: any) {
                              setError(e.message);
                            }
                          }}
                        >اعتماد المطعم</button>
                        <button
                          className="wasel-btn wasel-btn-outline"
                          onClick={async () => {
                            try {
                              const reason = restaurantReviewReasons[restaurant.id] ?? '';
                              if (reason.trim().length < 3) throw new Error('أدخل سبب الرفض أو الإيقاف.');
                              await waselApi.reviewAdminRestaurant(restaurant.id, 'SUSPENDED', reason);
                              await loadPortalData(session);
                            } catch (e: any) {
                              setError(e.message);
                            }
                          }}
                        >رفض الطلب</button>
                      </div>
                    </div>
                  ))
                )}
              </section>
            )}

            {(primaryRole === 'ADMIN' || primaryRole === 'SUPER_ADMIN') && (
              <section className="wasel-card">
                <h2>مستحقات التوصيل على المطاعم ({adminReceivables.length} غير مسددة)</h2>
                {adminReceivables.length === 0 ? (
                  <p>لا توجد ذمم توصيل غير مسددة حالياً.</p>
                ) : (
                  adminReceivables.map((receivable) => (
                    <div className="wasel-card" key={receivable.id}>
                      <strong>{receivable.restaurant_name} — {receivable.driver_name}</strong>
                      <p>رقم الطلب: {receivable.order_number} | المستحق للسائق: {receivable.amount_d}</p>
                      <p>{receivable.driver_phone}</p>
                      <div className="wasel-grid">
                        <input
                          className="wasel-input"
                          placeholder="رقم مرجع التحصيل"
                          value={settlementReferences[receivable.id] ?? ''}
                          onChange={(e) => setSettlementReferences((current) => ({ ...current, [receivable.id]: e.target.value }))}
                        />
                        <input
                          className="wasel-input"
                          placeholder="ملاحظات التسوية"
                          value={settlementNotes[receivable.id] ?? ''}
                          onChange={(e) => setSettlementNotes((current) => ({ ...current, [receivable.id]: e.target.value }))}
                        />
                      </div>
                      <button
                        className="wasel-btn wasel-btn-secondary"
                        onClick={async () => {
                          try {
                            const referenceNumber = settlementReferences[receivable.id] ?? '';
                            const notes = settlementNotes[receivable.id] ?? '';
                            if (!referenceNumber.trim() || !notes.trim()) {
                              throw new Error('رقم المرجع وملاحظات التسوية إلزاميان.');
                            }
                            await waselApi.recordAdminSettlement({
                              restaurantId: receivable.restaurant_id,
                              driverId: receivable.driver_id,
                              receivableIds: [receivable.id],
                              referenceNumber,
                              notes,
                            });
                            await loadPortalData(session);
                          } catch (e: any) {
                            setError(e.message);
                          }
                        }}
                      >تأكيد استلام المبلغ وإغلاق الذمة</button>
                    </div>
                  ))
                )}
              </section>
            )}

            {(primaryRole === 'ADMIN' || primaryRole === 'SUPER_ADMIN') && (
              <section className="wasel-card">
                <h2>طلبات شحن أرصدة السائقين ({adminTopups.filter((t) => t.status === 'PENDING').length} بانتظار المراجعة)</h2>
                {adminTopups.filter((t) => t.status === 'PENDING').length === 0 ? (
                  <p>لا توجد طلبات شحن معلّقة.</p>
                ) : (
                  adminTopups.filter((t) => t.status === 'PENDING').map((topup) => (
                    <div className="wasel-card" key={topup.id}>
                      <strong>{topup.driver_name}</strong>
                      <p>{topup.driver_phone} — {topup.driver_email}</p>
                      <p>المبلغ المطلوب: {topup.amount}</p>
                      <p>طريقة الشحن: {topup.method === 'CASH_AT_OFFICE' ? 'نقداً لدى مسؤول المنصة' : 'تحويل مالي'}</p>
                      <p>رقم الإثبات: {topup.proof_reference || 'غير متوفر'}</p>
                      {topup.proof_file_url && (
                        <p>
                          <a href={topup.proof_file_url} target="_blank" rel="noreferrer">فتح ملف إثبات التحويل</a>
                        </p>
                      )}
                      <input
                        className="wasel-input"
                        placeholder="سبب اعتماد / رفض الشحن (إلزامي)"
                        value={topupReviewReasons[topup.id] ?? ''}
                        onChange={(e) => setTopupReviewReasons((current) => ({ ...current, [topup.id]: e.target.value }))}
                      />
                      <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                        <button
                          className="wasel-btn"
                          onClick={async () => {
                            try {
                              const reason = topupReviewReasons[topup.id] ?? '';
                              if (reason.trim().length < 3) throw new Error('أدخل سبب اعتماد واضحاً.');
                              await waselApi.reviewAdminTopup(topup.id, true, reason);
                              await loadPortalData(session);
                            } catch (e: any) {
                              setError(e.message);
                            }
                          }}
                        >اعتماد الشحن وإضافة الرصيد</button>
                        <button
                          className="wasel-btn wasel-btn-outline"
                          onClick={async () => {
                            try {
                              const reason = topupReviewReasons[topup.id] ?? '';
                              if (reason.trim().length < 3) throw new Error('أدخل سبب رفض واضحاً.');
                              await waselApi.reviewAdminTopup(topup.id, false, reason);
                              await loadPortalData(session);
                            } catch (e: any) {
                              setError(e.message);
                            }
                          }}
                        >رفض الطلب</button>
                      </div>
                    </div>
                  ))
                )}
              </section>
            )}

            {primaryRole === 'DRIVER' && driverData && (
              <section className="wasel-card">
                <h2>لوحة السائق والمحفظة المسبقة</h2>
                <div className="wasel-grid">
                  <div className="wasel-card">
                    <div>الرصيد المسبق (P)</div>
                    <strong>{driverData.wallet?.prepaid_balance_p ?? '0.00'}</strong>
                  </div>
                  <div className="wasel-card">
                    <div>النقد المحصل</div>
                    <strong>{driverData.wallet?.total_cash_collected ?? '0.00'}</strong>
                  </div>
                  <div className="wasel-card">
                    <div>العمولات المخصومة</div>
                    <strong>{driverData.wallet?.total_commissions_deducted ?? '0.00'}</strong>
                  </div>
                  <div className="wasel-card">
                    <div>ذمم التوصيل لدى المطاعم (Case B)</div>
                    <strong>{driverData.receivables.filter((r) => r.status === 'UNPAID').length} غير مسددة</strong>
                  </div>
                </div>
              </section>
            )}

            <section className="wasel-card">
              <h2>المطاعم النشطة ({restaurants.length})</h2>
              {restaurants.length === 0 ? (
                <p>لا توجد مطاعم مفعّلة في قاعدة البيانات بعد.</p>
              ) : (
                <div className="wasel-grid">
                  {restaurants.map((r) => (
                    <div key={r.id} className="wasel-card">
                      <strong>{r.name_ar}</strong>
                      <p>{r.description_ar}</p>
                      <span className="wasel-badge">
                        التوصيل: {r.delivery_fee} ({r.delivery_fee_paid_by === 'CUSTOMER' ? 'على الزبون' : 'على المطعم'})
                      </span>
                    </div>
                  ))}
                </div>
              )}
            </section>

            <section className="wasel-card">
              <h2>الطلبات ({orders.length})</h2>
              {orders.length === 0 ? (
                <p>لا توجد طلبات حالياً.</p>
              ) : (
                orders.map((o) => (
                  <div key={o.id} className="wasel-card">
                    <strong>{o.order_number}</strong> — <span className="wasel-badge">{o.status}</span>
                    <div>الطعام (F): {o.food_amount_f} | التوصيل (D): {o.delivery_fee_d} | المستحق: {o.total_customer_due}</div>
                    {(primaryRole === 'DRIVER' || primaryRole === 'ADMIN' || primaryRole === 'SUPER_ADMIN') &&
                      o.status === 'DELIVERED' &&
                      !o.is_commission_deducted && (
                        <p className="wasel-alert-error">
                          العمولة معلّقة: لم تكن نسبة العمولة مضبوطة عند إكمال هذا الطلب، ولم يُسجّل أي خصم.
                        </p>
                      )}
                  </div>
                ))
              )}
            </section>
          </>
          )
        )}
      </main>
    </div>
  );
}
