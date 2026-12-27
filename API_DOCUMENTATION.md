# توثيق واجهة البرمجة — WASEL REST API (`/api/v1`)

جميع المسارات المحمية تتطلب الترويسة:
`Authorization: Bearer <accessToken>`

## الصحة والمصادقة (`/api/v1/health`, `/api/v1/auth`)
- `GET /api/v1/health` — فحص الخادم وتنفيذ `SELECT 1` على PostgreSQL.
- `POST /api/v1/auth/bootstrap-admin` — إنشاء أول `SUPER_ADMIN` (يعمل فقط إذا كان جدول `users` فارغاً).
- `POST /api/v1/auth/register` — تسجيل مستخدم عام (`CUSTOMER` | `DRIVER` | `RESTAURANT_OWNER`).
- `POST /api/v1/auth/login` — تسجيل الدخول واستلام `accessToken` + `refreshToken`.
- `POST /api/v1/auth/refresh` — تدوير `refreshToken`.
- `POST /api/v1/auth/password-reset/request` — طلب OTP لإعادة تعيين كلمة المرور (يتطلب إعداد مزود OTP حقيقي).
- `GET /api/v1/auth/me` — بيانات الجلسة الحالية والأدوار.

## المطاعم والقوائم (`/api/v1/restaurants`)
- `GET /api/v1/restaurants` — قائمة المطاعم النشطة.
- `GET /api/v1/restaurants/:id/menu` — الأصناف والفئات لمطعم محدد.
- `POST /api/v1/restaurants/:id/products` — إضافة صنف (مالك/موظف نفس المطعم بصلاحية `MENU_MANAGE`).
- `PATCH /api/v1/restaurants/:id/products/:productId/availability` — تحديث التوفر.
- `POST /api/v1/restaurants/:id/promotions` — رفع مسودة عرض ترويجي للمراجعة الإدارية (`PENDING_APPROVAL`).

## الطلبات والتوصيل (`/api/v1/orders`)
- `GET /api/v1/orders` — عرض الطلبات حسب دور المستخدم وعزل نطاقه.
- `POST /api/v1/orders` — إنشاء طلب للزبون داخل معاملة `SERIALIZABLE` مع حفظ لقطة الأسعار.
- `PATCH /api/v1/orders/:id/status` — انتقال الحالة وفق آلة الحالات الصارمة (رفض المطعم يتطلب `reason` إلزامي).
- `POST /api/v1/orders/:id/assign-driver` — إسناد سائق مع تحديد مهلة القبول من `platform_settings.driver_offer_timeout_seconds`.
- `POST /api/v1/orders/:id/complete-delivery` — إغلاق التوصيل، مطابقة النقد المحصل، خصم `C` من المحفظة المسبقة `P`، وتسجيل `driver_receivables` في الحالة B.

## السائق (`/api/v1/driver`)
- `GET /api/v1/driver/wallet` — الرصيد `P` والحركات والذمم.
- `PATCH /api/v1/driver/online-status` — تفعيل/إيقاف الاتصال (دون أي حظر تلقائي عند انخفاض الرصيد).
- `POST /api/v1/driver/topup-requests` — طلب شحن مرفق بمرجع الإثبات.

## الإدارة (`/api/v1/admin`)
- `GET /api/v1/admin/kpis` — مؤشرات تفصل بين `food_gmv` و `platform_commission_revenue`.
- `PATCH /api/v1/admin/commission` — تحديث نسبة العمولة على `D` مع سبب إلزامي وتسجيل في `commission_history` و`audit_logs`.
- `PATCH /api/v1/admin/topups/:id/review` — اعتماد أو رفض طلب شحن السائق.
- `POST /api/v1/admin/settlements` — توثيق تسوية يدوية لذمم المطعم (`driver_receivables`) برقم مرجع.
- `POST /api/v1/admin/ledger/:id/reverse` — تسجيل قيد عكسي (`REVERSAL`) في `financial_ledger`.
- `GET /api/v1/admin/settings` & `PATCH /api/v1/admin/settings` — ضبط العملة، حد التنبيه، مهلة عرض السائق، والسياسات.
- `GET /api/v1/admin/audit-logs` — عرض سجل التدقيق غير القابل للتعديل.
