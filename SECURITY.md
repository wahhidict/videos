# التصميم الأمني — واصل | WASEL

1. **تجزئة كلمات المرور**: Argon2id في خادم NestJS (`argon2.argon2id`) وPBKDF2WithHmacSHA256 مع Salt عشوائي في طبقة الأندرويد المحلية.
2. **المصادقة وتدوير الرموز**:
   - JWT Access Token قصير الأمد (15 دقيقة) + Refresh Token (14 يوماً) محفوظ بتجزئة SHA-256 في جدول `refresh_sessions` ويُبطل عند كل تدوير (`revoked_at`).
3. **التحكم في الصلاحيات في الخادم (Backend RBAC & Ownership)**:
   - الحارس العام `JwtRbacGuard` يطبق التحقق على كل المسارات ما عدا المسارات الموسومة صراحة بـ `@Public()`.
   - التحقق من `@Roles(...)` و `@Permissions(...)` لموظفي المطاعم.
   - التحقق من عزل المطاعم `assertRestaurantIsolation` لمنع أي مطعم أو موظف من قراءة أو تعديل طلبات/قوائم مطعم آخر.
   - التسجيل العام محصور في `CUSTOMER` و `DRIVER` و `RESTAURANT_OWNER` فقط؛ ويُمنع إنشاء `ADMIN` أو `SUPER_ADMIN` عبر `/auth/register`.
   - مسار `bootstrap-admin` يُغلق تلقائياً فور وجود مستخدم واحد في النظام.
4. **الحماية من الهجمات**:
   - تحديد معدل المحاولات الفاشلة لتسجيل الدخول (5 محاولات -> قفل 5 دقائق).
   - تفعيل `Helmet`، وتقييد `CORS`، وتفعيل `ValidationPipe({ whitelist: true, forbidNonWhitelisted: true })`.
   - استعلامات SQL معلمة بالكامل (`$1, $2...`) لمنع SQL Injection، وفلتر أخطاء مركزي يمنع تسريب Stack Traces.
5. **سجل التدقيق غير القابل للتعديل**: كل تعديل عمولة أو إعدادات منصة أو شحن محفظة أو تسوية يوثق في `audit_logs` مع السبب وهوية المنفذ.
