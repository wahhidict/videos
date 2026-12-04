# دليل النشر والتشغيل الإنتاجي — واصل | WASEL

## 1. المتطلبات المسبقة
- Docker & Docker Compose v2 (أو Node.js 22+ و PostgreSQL 16 + PostGIS 3.4+).
- متغيرات البيئة المضبوطة من `.env.example` إلى `.env`.

## 2. التشغيل عبر Docker Compose
1. انسخ `backend/.env.example` إلى `backend/.env` (أو `.env` لملف Compose) واضبط كلمات المرور ومفاتيح JWT القوية:
   - `POSTGRES_PASSWORD`
   - `JWT_ACCESS_SECRET` و `JWT_REFRESH_SECRET`
   - `CORS_ORIGIN` (رابط واجهة الويب الفعلية)
2. شغّل قاعدة البيانات والخادم:
   ```bash
   docker compose -f infrastructure/docker-compose.yml up -d --build
   ```
   يقوم Postgres عند إنشاء volume جديد بتطبيق ملفات SQL الموجودة في `database/migrations` بالترتيب الأبجدي، من `001_initial_wasel_schema.sql` حتى `007_order_idempotency.sql`. لا تُعاد هذه الخطوة تلقائياً عند استخدام volume قديم.
3. تحقق من الصحة:
   ```bash
   curl http://localhost:3000/api/v1/health
   ```

4. إذا كانت قاعدة البيانات موجودة من نسخة أقدم، خذ نسخة احتياطية قابلة للاستعادة وتحقق من آخر migration مطبقة قبل تنفيذ أي ملف. إذا كانت القاعدة عند المخطط 001 فقط، طبّق الملفات 002 إلى 007 بالترتيب:
   ```bash
   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f database/migrations/002_driver_offer_acceptance.sql
   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f database/migrations/003_system_order_history_actor.sql
   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f database/migrations/004_optional_low_balance_threshold.sql
   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f database/migrations/005_restaurant_soft_delete.sql
   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f database/migrations/006_financial_ledger_reversal_guard.sql
   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f database/migrations/007_order_idempotency.sql
   ```
   إذا كانت القاعدة عند migration 006، طبّق 007 فقط. لا تعِد تطبيق أي migration سبق تنفيذها، ولا تشغّل الملفات عشوائياً أو على قاعدة الإنتاج دون نسخة احتياطية ومراجعة حالة المخطط. لا تعِد تطبيق migrations على قاعدة جديدة أنشأ Docker جميع ملفاتها تلقائياً.

## 3. تهيئة أول مدير عام (Super Admin Bootstrap)
النظام الإنتاجي يبدأ بـ 0 مستخدمين. لإنشاء أول حساب `SUPER_ADMIN`:
- أنشئ قيمة سرية عشوائية لا تقل عن 32 بايت في `BOOTSTRAP_ADMIN_SECRET` ضمن بيئة الخادم.
- استخدم نموذج "تهيئة أول مدير" في واجهة الويب، أو استدعِ `POST /api/v1/auth/bootstrap-admin` مع ترويسة `x-bootstrap-admin-secret` التي تطابق سر الخادم.
- لا توجد شاشة تهيئة المدير الأول في تطبيق Flutter؛ لا تضع السر داخل تطبيق الهاتف أو المتصفح كقيمة ثابتة.
- بمجرد وجود مستخدم واحد في جدول `users`، يرفض الخادم أي طلب لاحق على `bootstrap-admin` برمز `403 Forbidden`.

## 4. تشغيل واجهة الويب (React + TypeScript + PWA)
```bash
cd apps/web
npm install
npm run build
```
أو للتطوير المحلي مع Proxy إلى المنفذ `3000`:
```bash
npm run dev
```

## 5. الخرائط والمسافات والتكاملات الخارجية

### عرض الخرائط داخل تطبيق Flutter
- عرض الخريطة واختيار الموقع في تطبيق الهاتف يستخدمان OpenStreetMap عبر `flutter_map`، ولا يحتاجان إلى مفتاح Google Maps.
- يظهر إسناد `© OpenStreetMap contributors` داخل الخريطة.
- يمكن تغيير مزود البلاطات وقت بناء التطبيق عبر `--dart-define=MAP_TILE_URL=...`.
- خوادم البلاطات العامة لـ OpenStreetMap ليست خدمة إنتاجية غير محدودة؛ اختر مزود بلاطات مناسباً لحجم التشغيل والتزم بشروطه وإسناده.

### حساب المسافات والمسارات على الخادم
- محول المسافات الحالي في NestJS منفصل عن عرض الخريطة، ويدعم حالياً `MAPS_PROVIDER=GOOGLE` مع `MAPS_API_KEY=...` فقط.
- اختيار الموقع والتحقق من وقوع الطلب داخل مضلع منطقة الخدمة يعتمدان على PostGIS ولا يحتاجان إلى مفتاح Google.
- لا تضبط `MAPS_PROVIDER=OSM` حالياً؛ محول المسافات لا يطبق OSRM أو مزود توجيه آخر بعد. إذا فُعّل حساب المسافة/المسار لاحقاً، يجب تهيئة مزود مدعوم أو إضافة محول توجيه مناسب.

### بقية التكاملات
تتطلب الخدمات التالية مفاتيح حقيقية في `.env` (وإلا تعيد `503 INTEGRATION_NOT_CONFIGURED` بوضوح):
- **رسائل OTP**: `OTP_PROVIDER=...` و `OTP_API_KEY=...` و `OTP_GATEWAY_URL=...`
- **إشعارات Push**: `FCM_SERVER_KEY=...`

## 6. النسخ الاحتياطي والاستعادة
```bash
export DATABASE_URL="postgres://wasel:PASSWORD@localhost:5432/wasel_prod"
./infrastructure/backup_restore.sh backup backups/wasel_$(date +%F).dump
./infrastructure/backup_restore.sh restore backups/wasel_2026-12-01.dump
```

## تهيئة أول مدير بأمان

قبل تشغيل الخادم لأول مرة، أنشئ قيمة عشوائية سرية لا تقل عن 32 بايت واضبطها في `BOOTSTRAP_ADMIN_SECRET` ضمن `backend/.env` أو بيئة الحاوية. أنشئ حساب المدير الأول عبر `POST /api/v1/auth/bootstrap-admin` مع إرسال السر في ترويسة `x-bootstrap-admin-secret`. لا ترسل هذا السر في تطبيق الهاتف أو تضعه داخل شيفرة الواجهة، ولا تحفظ قيمته في Git. احتفظ به كسرّ خادمي خارج المستودع؛ تظل عملية التهيئة مغلقة بعد إنشاء أول مستخدم بسبب فحص قاعدة البيانات، لكن متغير البيئة ما زال مطلوباً بواسطة Docker Compose.


## إعداد تحذير رصيد السائق

يبدأ `low_balance_warning_threshold` بقيمة `NULL`؛ لا توجد عتبة رقمية افتراضية لأن العملة لم تُعتمد بعد. من لوحة الإدارة يمكن ترك الحقل فارغاً لتعطيل التحذير، أو تعيين مبلغ بعد اعتماد العملة. التحذير لا يحظر السائق تلقائياً ولا يمنع اتصاله أو استلامه للطلبات.


## 7. إعادة المحاولة الآمنة ومنع تكرار الطلبات

- يتطلب `POST /api/v1/orders` ترويسة `Idempotency-Key` بقيمة UUID v4؛ الطلبات التي لا ترسلها تُرفض برسالة تحقق واضحة.
- Flutter يخزن المفتاح وبصمة جسم الطلب في `flutter_secure_storage` حتى ينجح الطلب، ثم يمسح السجل المحلي. لا تحذف السجل عند timeout أو فشل الشبكة.
- الخادم يخزن البصمة والاستجابة في `order_idempotency_keys` ضمن نفس معاملة إنشاء الطلب. المفتاح نفسه مع جسم مطابق يعيد نفس الاستجابة، ومع جسم مختلف يعيد `409 Conflict`.
- `DatabaseService.withSerializableTx` يعيد تنفيذ callback كاملة حتى 3 مرات افتراضياً عند أخطاء PostgreSQL `40001` أو `40P01` فقط. يمكن ضبط `DB_TX_MAX_ATTEMPTS` بين 1 و5.
- يجب ألا تحتوي callback على أي أثر خارجي غير قابل للتكرار (مثل إرسال SMS/Push أو استدعاء مزود دفع). نفّذ الآثار الخارجية بعد نجاح commit أو عبر outbox موثوق.
- بعد نشر هذا الإصدار، يجب تطبيق migration 007 قبل نشر Backend الذي يشترط ترويسة Idempotency-Key.
