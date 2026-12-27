# سجل تقدم مشروع واصل

**آخر تحديث:** 27 ديسمبر 2026  
**مستودع العمل:** `wahhidict/videos`  
**فرع التشغيل الأساسي:** `wasel-delivery`  
**فرع توحيد Supabase الجاري:** `wasel-supabase-unification`  
**الفرع الأصلي المحفوظ دون تعديل:** `vibe/motion-studio-ai-pro-4e7d27`


## 0A. تحديث تنفيذي — توحيد Supabase وخرائط دمشق (27 ديسمبر 2026)

> هذا القسم هو الحالة الأحدث ويعلو على أي وصف تاريخي لاحق في هذا السجل. لم يتم دمج فرع التوحيد أو قطع التطبيق إلى Supabase بعد.

### المستودع والفروع
- مستودع العمل: wahhidict/videos.
- فرع التشغيل الأساسي wasel-delivery لم يُعدّل في هذه المرحلة.
- فرع التوحيد wasel-supabase-unification، آخر commit عند التحديث: 5f50d76f9fff19f958ae357ec87a40acc999684c.
- PR #3 مفتوح كـDraft باتجاه wasel-delivery، ولم يُدمج. لم يتم لمس main أو الفرع الافتراضي.
- رابط PR: https://github.com/wahhidict/videos/pull/3

### Supabase live
- المشروع wasel-storage، id tvylfueqtysgwroeoanm، حالته ACTIVE_HEALTHY.
- طبّقت migrations 001–009، 010–014، 016–017، 018–019، 020–022، 023، 024، و025 وفق سجل المشروع؛ يوجد gap في أرقام المصدر التاريخية، لذا يجب مطابقة ملفات المصدر وسجل migrations قبل أي reset/إعادة تشغيل.
- 40 جدولاً عاماً مرجعياً/تطبيقياً (38 جدول WASEL أساسي + map_places وmap_road_edges) و42 RLS policies.
- كل الجداول الأساسية مفعّل عليها RLS. جداول الإدارة/المال/السجلات/الجلسات/الرسم الطرقي التي لا تحتاج وصول العميل بقيت default-deny. map_places فقط حصل على SELECT عام لأنه بيانات OSM مرجعية؛ map_road_edges لا يملك وصول عميل.
- RPC البحث والعكس الجغرافي يعملان SECURITY INVOKER، وتم اختبارهُما كـanon ببيانات عربية مؤقتة ثم rollback.
- RPC التوجيه wasel_map_route محصور بـservice_role. اختبار pgRouting اصطناعي نجح ثم rollback؛ جدول الطرق الحقيقي ما زال فارغاً.
- Auth claim آمن: لا يوجد ربط حساب مميز بالبريد وحده؛ المطالبة تتطلب بريداً مؤكداً ورمز دعوة أحادي الاستخدام مخزناً hash. لا يوجد Auth invitation issuer أو واجهة claim منشورة بعد.
- Edge Functions المنشورة حالياً: صفر. ملف demo seeder القديم الذي احتوى كلمات مرور تجريبية ثابتة وبيانات النبك حُذف من فرع التوحيد؛ حسابات المطاعم/السائق/العميل الموجودة هي application profiles وليست حسابات Auth بكلمات مرور.

### خرائط دمشق وOSM
- MapLibre هو اتجاه العرض المستهدف؛ OpenStreetMap مصدر البيانات، وSupabase Storage هدف استضافة ملفات الخرائط. لا Google Maps/Mapbox/Photon/OSRM-hosted services في التصميم النهائي.
- Workflow 52047251639 اكتمل بنجاح؛ artifact 17950513762 بحجم 7.63 MB ZIP.
- مخرجات الـartifact: 119 مضلع علاقة إدارية للمراجعة، 55 معلم/مكان، 21,879 طريقاً LineString، 503 عناصر عنوان، و6,093 amenity.
- تم العثور على relation 7328462 باسم محافظة دمشق، admin_level=4، هندسته MultiPolygon صحيحة وحدودها: 36.1971499,33.4586056 إلى 36.3559115,33.5718338. هذا مرشح حدود محافظة وليس مضلع توصيل معتمداً؛ لا تعتمد coverage تلقائياً.
- لم تُستورد الطرق أو الأماكن إلى Supabase بعد، ولم يُبنَ PMTiles أو يُرفع إلى Storage. لا يوجد MapLibre في Flutter بعد؛ شاشة اختيار الموقع لا تزال على flutter_map/Photon/بلاطات OSM العامة.

### ما لا يزال يمنع قطع التطبيق
- Flutter وReact ما زالا يستخدمان NestJS/Neon في المسار الحالي؛ Supabase demo catalogue غير ظاهر في APK الحالي.
- لا توجد Edge Functions إنتاجية بعد، ولا نقل Auth أو business RPCs أو Realtime للعميل.
- Storage buckets خاصة وموجودة، لكن اختبار upload/read end-to-end ودمج Flutter المباشر لم يكتمل.
- لم تُنقل بيانات Neon إلى Supabase ولم تُجرَ reconciliation أو rollback rehearsal. Neon وNestJS لا يزالان authoritative.
- لا يوجد APK جديد ناتج عن هذا الفرع، ولا Release signed.
- لا تغيير على ثوابت المال: شحن السائق مسبقاً، top-up تسجله الإدارة، عمولة المنصة على أجرة التوصيل فقط بعد إتمام الطلب، والمطعم يدفع أجرة السائق كاملة.

### آخر إجراءات التحقق
- تشغيل OSM corrected extraction نجح.
- Supabase security advisor بعد hardening: 12 public tables + private invite table default-deny بلا policies؛ spatial_ref_sys وPostGIS platform-managed findings لا تزال قائمة؛ ثلاثة PostGIS st_estimatedextent SECURITY DEFINER overloads ما زالت تحذيرات منصة. Map lookup RPC لم تعد تظهر كـSECURITY DEFINER.
- التوجيه التجريبي والبحث العربي التجريبي تم rollback لهما؛ لا توجد صفوف اختبار متبقية في جداول الخرائط.


## 0. موثوقية إنشاء الطلبات — 5 ديسمبر 2026

- أضيفت حماية Idempotency إلى `POST /orders`: UUID v4 إلزامي في الترويسة، وبصمة SHA-256 للمدخلات، وإعادة الاستجابة الأصلية عند تكرار المفتاح والطلب.
- أضيف جدول `order_idempotency_keys` عبر migration 007؛ لا تطبق على قاعدة الإنتاج قبل backup وفحص migration status.
- تطبيق Flutter يحتفظ بالمفتاح وبصمة الطلب في التخزين الآمن المشفر حتى وصول استجابة ناجحة، بما يسمح بإعادة المحاولة بعد انقطاع الشبكة أو إعادة تشغيل التطبيق.
- أضيفت إعادة محاولة معاملات PostgreSQL المحدودة لأخطاء serialization failure وdeadlock فقط، بحد افتراضي 3 ومحكوم بين 1 و5.
- نجح تشغيل الجودة [47451251781](https://github.com/wahhidict/videos/actions/runs/47451251781): 21/21 اختبار مجال، وبناء React وNestJS، واختبارات migrations وPostGIS وAPI E2E.
- اختبارات Flutter الخاصة بمفتاح منع التكرار بعد انقطاع الاتصال وإعادة تشغيل التطبيق نجحت في التشغيل [47451251794](https://github.com/wahhidict/videos/actions/runs/47451251794)؛ بناء APK ما زال قيد التنفيذ وقت تحديث هذا السجل.
- توحدت الوثائق على أن دمشق هي مدينة التشغيل الأولى، مع قابلية إضافة النبك ومدن أخرى لاحقاً.

## 1. تأسيس وحماية المصدر

- [x] تأكد الاتصال بالمستودع وصلاحيات القراءة والكتابة.
- [x] إنشاء فرع `wasel-delivery` من فرع Motion Studio.
- [x] نقل مصدر WASEL من حزمة ZIP إلى فرع العمل، واستبدال شجرة Motion Studio داخل فرع العمل فقط.
- [x] الحفاظ على الفرع الأصلي دون حذف أو تعديل.
- [x] إضافة وثائق مواصفات المنتج وتدقيق المصدر وسجل التقدم.

## 2. التحقق الآلي الموثق

بوابة الويب والخادم ومحرك المجال:
- GitHub Actions run [46906149706](https://github.com/wahhidict/videos/actions/runs/46906149706) — **نجاح**.
- اختبارات المجال: **10/10 ناجحة، 0 فشل**.
- بناء React/Vite: **نجاح**.
- بناء NestJS: **نجاح**، ويشمل التحقق الجغرافي، انتهاء عروض السائق تلقائياً، صلاحيات تأكيد التسليم، ومراجعة الإضافات المدفوعة.

تطبيق الهاتف:
- GitHub Actions run [46904906467](https://github.com/wahhidict/videos/actions/runs/46904906467):
  - إنشاء Android wrapper: نجاح.
  - تنزيل الاعتماديات: نجاح.
  - تنسيق Dart: نجاح.
  - `flutter analyze --no-fatal-infos`: نجاح.
  - اختبارات Flutter: نجاح.
  - بناء Debug APK: نجاح.
  - رفع artifact: نجاح.
  - artifact `wasel-android-debug`، المعرّف `15617546893`، الحجم **71,889,251 بايت**.
- نجحت جميع خطوات التشغيل، بما فيها بناء APK ورفع artifact وحفظ Android wrapper و`pubspec.lock` على فرع `wasel-delivery`.
- رابط التشغيل الكامل: [46904906467](https://github.com/wahhidict/videos/actions/runs/46904906467).

## 3. الوظائف التي أضيفت

### الزبون
- تسجيل الدخول وإنشاء الحساب.
- عرض المطاعم النشطة وفتح القائمة.
- تحديد الكميات والإضافات المدفوعة، وحساب قيمة السلة مع الإضافات.
- إرسال الطلب مع عنوان التسليم ورقم الهاتف والإحداثيات يدوياً.
- عرض حالات الطلب بالعربية، وإلغاء الطلبات المسموح بإلغائها مع سبب.
- تعبئة المبلغ المتوقع من الزبون تلقائياً عند تأكيد التسليم من واجهة السائق، وفق من يتحمل أجرة التوصيل.

### المطعم
- تقديم طلب انضمام مع معلومات المطعم والمنطقة والعنوان وأجرة التوصيل.
- إبقاء المطعم غير منشور حتى اعتماد الإدارة.
- متابعة حالة الطلب.
- بعد الاعتماد: إنشاء الأقسام والأصناف والإضافات وتغيير توفر الصنف.
- قبول الطلب ورفضه مع سبب، بدء التحضير وتأكيد الجاهزية.

### السائق
- تسجيل الحساب وانتظار الاعتماد وربط منطقة خدمة.
- الاتصال لاستقبال عروض التوصيل.
- قبول عرض التوصيل أو رفضه مع سبب.
- تأكيد الاستلام، بدء التوصيل، وإنهاء التسليم والتحصيل النقدي.
- عرض رصيد العمولات المسبق ومستحقات التوصيل على المطاعم.
- تقديم طلب شحن رصيد بمبلغ رقمي صحيح وطريقة الشحن ورقم الإثبات.
- عرض سجل طلبات الشحن وحالة المراجعة.

### الإدارة
- إنشاء مناطق الخدمة بحدود GeoJSON.
- مراجعة طلبات المطاعم واعتمادها أو رفضها مع توثيق السبب.
- اعتماد السائق وتحديد منطقة خدمته.
- إسناد الطلب إلى سائق متصل ومتوافق مع المنطقة.
- ضبط نسبة العمولة وإدارة إعدادات المنصة والتسويات.
- مراجعة طلبات شحن رصيد السائقين وإضافة الرصيد عند الموافقة فقط.
- عرض ذمم أجور التوصيل على المطاعم وإقفالها بتسوية موثقة برقم مرجع وملاحظات.

## 4. ثوابت المال والحالات

- لا عمولة على قيمة الطعام F.
- العمولة من أجرة التوصيل D فقط، والنسبة تبقى غير مضبوطة حتى يحددها المالك.
- تخصم العمولة من رصيد السائق المسبق المخصص للعمولات فقط.
- عند عدم ضبط النسبة، يكتمل الطلب دون خصم عمولة، وتظهر الحالة كمعلّقة الإعداد.
- حد تحذير انخفاض الرصيد غير مضبوط افتراضياً؛ لا يظهر تحذير حتى تحدد الإدارة مبلغاً واضحاً بعد اعتماد العملة. وعند ضبطه فهو تحذير فقط ولا يحظر السائق.
- إذا تحمل المطعم أجرة التوصيل، تسجل D مستحقاً للسائق حتى تثبت التسوية الفعلية.
- لا دفع إلكتروني للزبائن في MVP.
- أضيفت حالة `DRIVER_ACCEPTED` للفصل بين قبول عرض السائق واستلام الطعام.
- لا يُسمح للسائق بالظهور متاحاً لطلب آخر أثناء وجود طلب نشط.
- الإضافات المدفوعة تُسعّر وتُتحقق على الخادم قبل حفظ الطلب.
- الإدارة لا تستطيع إنهاء التسليم أو تسجيل التحصيل نيابة عن السائق.

## 5. قاعدة البيانات والنشر — ما لم يثبت بعد

- migration 002 تضيف حالة `DRIVER_ACCEPTED` ووقت قبول العرض.
- migration 003 تسمح بتسجيل انتهاء عرض السائق كحدث نظام بلا نسبة الحدث خطأً إلى مستخدم.
- عند قاعدة جديدة، ملفات SQL في `database/migrations` تُحمّل عبر Docker entrypoint بالترتيب.
- عند وجود قاعدة بيانات/volume قديم، يجب تطبيق migrations الناقصة بالترتيب يدوياً بعد نسخة احتياطية؛ لم تُطبّق على قاعدة تشغيل حقيقية في هذه الجلسة.
- لا يوجد حالياً خادم API إنتاجي منشور أو قاعدة بيانات حية مرتبطة بالتطبيق.
- الـ APK المرفوع يستخدم عنوان API تجريبياً `https://api.example.invalid/api/v1`؛ لذلك لا يستطيع تسجيل الدخول الحقيقي قبل إعادة بنائه بعنوان خادم حقيقي.
- الجلسة في تطبيق Flutter محفوظة في الذاكرة فقط؛ التخزين الآمن عبر Android Keystore لم يكتمل.
- لا يوجد APK Release موقع، ولا اختبار على هاتف فعلي، ولا خرائط أو موقع حي أو OTP أو Push مفعّلة.
- عنوان الزبون وإحداثياته تدخل يدوياً؛ اختيار الخريطة وتحديد الموقع الحي غير مكتملين.
- اختبارات CI الحالية ليست اختبارات E2E مع PostgreSQL حي؛ يلزم إجراء ذلك قبل الإطلاق.

## 6. الخطوات التالية

- [x] بناء Debug APK ورفع artifact.
- [x] حفظ Android wrapper و`pubspec.lock` في الفرع من تشغيل سابق.
- [ ] التحقق من نجاح التشغيل الجديد الذي يصلح خطوة stash في GitHub Actions.
- [ ] تطبيق migrations الناقصة 002 و003 و004 على قاعدة التشغيل الفعلية بعد إنشاء/اختيار بيئة PostgreSQL.
- [ ] إعداد خادم API بعنوان HTTPS حقيقي وإعادة بناء APK بذلك العنوان.
- [ ] تخزين الجلسة بشكل آمن في الهاتف.
- [ ] إكمال العناوين المحفوظة وتحديد موقع الزبون على الخريطة.
- [ ] اختبارات API وتكامل مع قاعدة PostgreSQL حقيقية لجميع الأدوار.
- [ ] اختبارات E2E لدورة الطلب كاملة للحالتين الماليتين A وB.
- [ ] إعداد توقيع Android Release، واختبار التثبيت على هاتف فعلي، ثم مراجعة الأمان والنشر.

## قاعدة التوثيق

لا تسجل ميزة أو بيئة تشغيل على أنها مكتملة إلا بعد اختبارها الفعلي. نجاح build وحده لا يثبت أن الخادم أو قاعدة البيانات منشوران أو أن التدفقات تعمل على هاتف فعلي.


### MapLibre and PMTiles follow-up (27 December 2026)
- PMTiles archive artifact 17950598859 was successfully built and verified; 7.2 MiB archive, 8 vector layers, zoom 8–16.
- A self-hosted glyph generator script now fetches 11 Noto Sans Regular Latin/Arabic PBF ranges from a pinned MapLibre demotiles commit.
- Light and dark map styles use the same Noto Sans Regular font stack and Supabase Storage glyph path.
- The PMTiles workflow optionally uploads archive, styles and glyphs to Supabase Storage when GitHub Actions secrets SUPABASE_URL and SUPABASE_SECRET_KEY are present; otherwise the artifact remains downloadable.
- MapLibre Flutter dependency was resolved and Android debug build succeeded. Minimum SDK set to API 24; location-picker integration remains gated on uploaded map assets and on-device visual QA.


- The latest PMTiles archive is verified (artifact 17951532722) and the self-hosted glyph bundle contains 11 Noto Sans Regular PBF ranges plus the SIL OFL license. The Supabase Storage upload was skipped because SUPABASE_SECRET_KEY is not configured in GitHub Actions.
- MapLibre Flutter dependency, Dart analysis, tests and Android debug build passed. The app map screen is not yet migrated; existing Photon/OSM raster map remains active.
- Supabase Auth has zero users and map tables have zero imported OSM rows. Demo records remain application profiles only.


- Supabase migration source files now mirror the exact live migration-history timestamps, including the previously missing Auth/restaurant/promotion migrations.
- Fixed an authenticated RLS gap for promotions: approved active promotions are now visible to signed-in customers; restaurant members/admins can read their workflow records. Smoke test returned 5 rows.
