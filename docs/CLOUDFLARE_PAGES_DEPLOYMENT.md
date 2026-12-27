# نشر واجهة واصل على Cloudflare Pages

هذا الدليل مخصص لفرع `wasel-delivery` فقط. لا تغيّر default branch للمستودع ولا تربط فرع Motion Studio.

## إعدادات المشروع

من Cloudflare Dashboard افتح **Workers & Pages → Create application → Pages → Connect to Git**، ثم اربط GitHub واختر المستودع `wahhidict/videos`.

عند إعداد المشروع استخدم:

| الحقل | القيمة |
|---|---|
| Project name | `wasel-admin` (أو اسم متاح تختاره) |
| Production branch | `wasel-delivery` |
| Framework preset | `None` أو `Vite` |
| Root directory | `/` (جذر المستودع) |
| Build command | `npm install --no-audit --no-fund && npm run build:web` |
| Build output directory | `apps/web/dist` |
| Build variable | `NODE_VERSION=22` |

لا تضبط `VITE_API_BASE_URL` إلزامياً؛ البناء الإنتاجي يستخدم افتراضياً:
`https://videos.ethiodeploy.app/api/v1`
ويمكن تجاوزه لاحقاً بمتغير `VITE_API_BASE_URL` إن تغير عنوان API.

## بعد أول نشر

1. انسخ عنوان المشروع الذي ينتهي بـ `.pages.dev`.
2. في EthioDeploy، افتح خدمة API ثم Environment Variables.
3. أضف أو حدّث `CORS_ORIGIN` ليكون عنوان الواجهة الدقيق فقط، مثال:
   `https://wasel-admin.pages.dev`
   لا تستخدم `*`؛ إعداد CORS في الخادم يستخدم credentials.
4. احفظ متغير البيئة وأعد تشغيل/نشر خدمة API.
5. افتح عنوان Pages واختبر تسجيل دخول المدير. لا تشارك كلمات المرور أو access/refresh tokens في المحادثة.

## ملاحظات

- قاعدة البيانات تبقى على Neon، وAPI يبقى على EthioDeploy؛ Cloudflare يستضيف ملفات React الثابتة فقط.
- لا توجد تغييرات على فرع Motion Studio الأصلي.
- Cloudflare Pages يدعم ربط GitHub والنشر تلقائياً، وتختلف إعدادات الجذر ومجلد الإخراج للمشاريع متعددة التطبيقات.
