import React, { useEffect, useState } from 'react';
import { AuthSession, waselApi } from './api/client';

export function App() {
  const [session, setSession] = useState<AuthSession | null>(null);
  const [mode, setMode] = useState<'LOGIN' | 'REGISTER' | 'BOOTSTRAP'>('LOGIN');
  const [error, setError] = useState<string | null>(null);
  const [healthText, setHealthText] = useState<string>('جاري فحص اتصال الخادم...');

  // Form states
  const [fullName, setFullName] = useState('');
  const [email, setEmail] = useState('');
  const [phone, setPhone] = useState('');
  const [password, setPassword] = useState('');
  const [registerRole, setRegisterRole] = useState<'CUSTOMER' | 'DRIVER' | 'RESTAURANT_OWNER'>('CUSTOMER');

  // Role portal data
  const [restaurants, setRestaurants] = useState<any[]>([]);
  const [orders, setOrders] = useState<any[]>([]);
  const [driverData, setDriverData] = useState<{ wallet: any; transactions: any[]; receivables: any[] } | null>(null);
  const [adminKpis, setAdminKpis] = useState<any>(null);
  const [commRateInput, setCommRateInput] = useState('');
  const [commReasonInput, setCommReasonInput] = useState('');

  useEffect(() => {
    waselApi
      .health()
      .then((h) => setHealthText(`الخادم متصل (${h.database})`))
      .catch(() => setHealthText('تعذر الاتصال بخادم /api/v1 — تأكد من تشغيل PostgreSQL و NestJS'));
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
        setAdminKpis(await waselApi.getAdminKpis());
      }
    } catch (e: any) {
      setError(e.message);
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
        auth = await waselApi.register({ fullName, email, phone, password, role: registerRole });
      } else {
        auth = await waselApi.bootstrapSuperAdmin({ fullName, email, phone, password });
      }
      setSession(auth);
      await loadPortalData(auth);
    } catch (err: any) {
      setError(err.message);
    }
  }

  function handleLogout() {
    waselApi.setSession(null);
    setSession(null);
    setOrders([]);
    setDriverData(null);
    setAdminKpis(null);
  }

  const primaryRole = session?.roles?.[0] ?? null;

  return (
    <div className="wasel-shell">
      <header className="wasel-header">
        <div className="wasel-brand">
          <span>واصل | WASEL</span>
          <span className="wasel-badge">{healthText}</span>
        </div>
        {session && (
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

        {!session ? (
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
              {mode !== 'LOGIN' && (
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
                <select
                  className="wasel-input"
                  value={registerRole}
                  onChange={(e) => setRegisterRole(e.target.value as any)}
                >
                  <option value="CUSTOMER">زبون (Customer)</option>
                  <option value="DRIVER">سائق توصيل (Driver)</option>
                  <option value="RESTAURANT_OWNER">صاحب مطعم (Restaurant)</option>
                </select>
              )}

              <button className="wasel-btn" type="submit" style={{ width: '100%' }}>
                {mode === 'LOGIN' ? 'دخول' : mode === 'REGISTER' ? 'تسجيل' : 'إنشاء المدير العام'}
              </button>
            </form>
          </section>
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
        )}
      </main>
    </div>
  );
}
