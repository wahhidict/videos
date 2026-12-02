# حالة نقل المصدر — واصل

**الفرع:** `wasel-delivery`  
**الحالة:** نقل المصدر الأساسي مكتمل؛ استكمال المنتج قيد العمل.

## ما تم نقله
- واجهة React + Vite إلى `apps/web`.
- خادم NestJS إلى `backend`.
- مخطط PostgreSQL وملفات seed إلى `database`.
- محرك المال إلى `shared`.
- اختبارات المجال إلى `tests`.
- Docker Compose وDockerfile وأداة النسخ الاحتياطي إلى `infrastructure`.
- هيكل Flutter أولي إلى `apps/mobile`.

## ما لم يكتمل
- هيكل Flutter الحالي لا يحتوي مجلد Android الأصلي ولا ينفذ مصادقة حقيقية أو اتصال API.
- تطبيق Kotlin/Jetpack Compose من ZIP لا يطابق القرار التقني، ولذلك لم يوضع في مسار التطبيق النشط. النسخة الأصلية محفوظة منفصلة.
- لم يثبت بعد نجاح بناء React أو NestJS أو تشغيل قاعدة PostgreSQL.
- لم يتم إنشاء APK.
- لم تُكمل اختبارات API أو التكامل أو E2E.
- Dockerfile يستخدم `npm install` مؤقتاً بسبب غياب lockfile؛ يجب إنشاء lockfiles واعتمادها قبل الإنتاج.

## تحقق الاستيراد
- GitHub Actions run: [46892464422](https://github.com/wahhidict/videos/actions/runs/46892464422) — ناجح.
- Commit النقل: `2fb7528`.
- اختبارات محرك المجال: 4 ناجحة، 0 فشل.

لا تعتبر هذه المرحلة تطبيقاً جاهزاً للتثبيت أو البيع. 
