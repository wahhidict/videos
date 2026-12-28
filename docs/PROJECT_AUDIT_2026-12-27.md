# تدقيق مشروع واصل — 27 ديسمبر 2026

## نطاق التدقيق
- المستودع: `wahhidict/videos`
- فرع العمل الوحيد: `wasel-delivery`
- آخر commit مفحوص: `67efa084d1ff85e47e939e7e1a5d89a5bd73bb4d`
- قاعدة البيانات: Neon project `wasel-db`، project id `orange-shadow-62654585`
- فرع Neon المفحوص: `production`، branch id `br-patient-sun-bj99hxq4`
- لم يتم تعديل بيانات Neon أو تطبيق أي migration أثناء هذا التدقيق.

## ملخص التكاملات
- GitHub متصل والمستودع والفرع قابلان للقراءة.
- Neon متصل؛ المشروع `wasel-db` في `aws-eu-west-2` وعلى خطة Free.
- تكامل Supabase يعيد قائمة مشاريع فارغة. لا يوجد مشروع Supabase ظاهر مرتبط بواصل؛ وهذا لا يغير قرار استخدام Neon.
- لم يُعثر في دليل تكاملات ChatGPT على تكامل خرائط مخصص لـ Mapbox أو OpenStreetMap. مزود الخريطة الذي سيُستخدم داخل WASEL هو SDK/API للتطبيق وليس شرطاً أن يكون ChatGPT plugin.

## حالة قاعدة Neon الفعلية
- الفرع `production` حالته `ready`.
- PostgreSQL 18 وPostGIS 3.6.4 وpgcrypto مثبتة.
- المخطط العام يحتوي 40 جدولاً/عرضاً، منها جداول واصل الأساسية.
- عدد الصفوف التي فُحصت دون قراءة بيانات شخصية: users=8، restaurants=2، orders=2، driver_profiles=0، driver_locations=0، service_zones=2، order_status_history=8، wallet_transactions=0، financial_ledger=0.
- الطلبان الحاليان في حالة READY.
- مناطق الخدمة الحالية تتضمن دمشق والنبك؛ يجب مراجعة قرار تفعيل المدن قبل التشغيل التجاري، وعدم حذف بيانات أي منطقة.
- لا يوجد جدول لتتبع migrations في قاعدة Neon؛ لذلك لا يمكن إثبات تاريخ تطبيق كل ملف migration من سجل migration رسمي.

## مطابقة migrations مع المخطط الفعلي
الاستنتاج أدناه مبني على وجود الأعمدة والقيود والفهارس الفعلية، وليس على سجل migrations:

- 001: البنية الأساسية موجودة.
- 002: آثارها موجودة (حالة DRIVER_ACCEPTED وعمود deliveries.accepted_at).
- 003: عمود order_status_history.changed_by_user_id يقبل NULL.
- 004: platform_settings.low_balance_warning_threshold يقبل NULL.
- 005: deleted_at وdeleted_by_user_id وفهرس المطاعم غير المحذوفة موجودة.
- 006: غير مكتملة/غير مطبقة؛ الفهرس الفريد `uq_financial_ledger_one_reversal_per_original` غير موجود.
- 007: غير مطبقة؛ جدول `order_idempotency_keys` غير موجود، بينما خادم NestJS يعتمد عليه عند إنشاء الطلب.
- 008: فهرس `idx_product_images_product_sort` غير موجود.

**مانع إطلاق:** لا تنشر نسخة API التي تتطلب migration 007 على قاعدة Neon الحالية قبل أخذ نسخة احتياطية قابلة للاستعادة، والتحقق من الفروقات، ثم تطبيق migrations 006 و007 و008 بالترتيب. migration 006 fail-closed ويجب عدم تجاوز أي خطأ يظهر فيها. لا تعِد تشغيل migration 001 على القاعدة الحالية.

## الخرائط والموقع
- تطبيق Flutter يحتوي `WaselLocationPicker` مبنياً بـ `flutter_map` و`geolocator`.
- طبقة الخريطة الافتراضية تستخدم بلاطات OpenStreetMap العامة، مع إمكانية تغييرها عبر `MAP_TILE_URL`.
- البحث والعنوان العكسي يستخدمان Photon (Komoot).
- لوحة الإدارة تعرض مواقع المطاعم وتسمح بتعديل موقع المطعم.
- NestJS يحتوي `EnvDrivenMapsAdapter` لحساب المسافة؛ التطبيق الفعلي الوحيد في المحول هو Google Distance Matrix عند `MAPS_PROVIDER=GOOGLE` ومفتاح `MAPS_API_KEY`.
- لا يوجد تنفيذ OSRM/Mapbox في المحول، ولا يوجد بث حي لموقع السائق.
- جدول `driver_locations` موجود لكنه فارغ، ولا يوجد endpoint موثق في DriverController لاستقبال GPS مستمر.
- شاشة تتبع الطلب تحدث حالة الطلب كل 15 ثانية؛ هذا ليس تتبعاً جغرافياً حياً.
- لا يتم اختيار مزود خرائط مدفوع أو تثبيته الآن. القرار مؤجل حتى مقارنة التغطية في سوريا، سياسة الاستخدام، حدود المجاني، التسعير، geocoding، routing وETA.

## المصادقة والأمان في المصدر
- تطبيق Flutter الحالي يستخدم `flutter_secure_storage` لاستعادة الجلسة وتخزينها؛ بعض الوثائق القديمة التي تقول إن الجلسة في الذاكرة فقط أصبحت متقادمة.
- الخادم يستخدم Argon2id لتجزئة كلمات المرور، JWT access لمدة 15 دقيقة وrefresh لمدة 14 يوماً مع تخزين hash لجلسات refresh.
- `helmet` وCORS محدد وValidationPipe مفعّلة في main.ts.
- محدد محاولات تسجيل الدخول الحالي داخل الذاكرة؛ يجب مراجعته لتشغيل متعدد النسخ/الحاويات قبل الإنتاج.
- لا يوجد تحقق حي من عنوان API أو خدمة الاستضافة ضمن هذا التدقيق؛ عنوان Flutter الافتراضي في المصدر هو `https://videos.ethiodeploy.app/api/v1`.

## Cloudinary
- تكامل Cloudinary موجود في Backend وFlutter، مع توقيع رفع من الخادم، تحديد 8 MiB، وصيغ JPEG/PNG/WebP، والتحقق من رد الرفع ثم قراءة المورد عبر Admin API قبل حفظ الرابط.
- لا يمكن من GitHub/Neon إثبات أن أسرار Cloudinary موجودة في EthioDeploy أو أن API أعيد نشره أو أن رفعاً حقيقياً نجح.
- مفتاح API المخصص بدور Media Library User لا يمنح تلقائياً وصولاً لكل الملفات؛ يلزم منح صلاحيات مجلد مناسبة للمفتاح. لأن الكود يستعلم عن المورد عبر Admin API بعد الرفع، يجب التأكد من أن المفتاح يستطيع الرفع وقراءة موارد مجلد `wasel/products`. لا ترسل API Secret إلى المحادثة أو GitHub.
- يجب التأكد من أن Cloudinary product environment يعمل بوضع Dynamic Folders إذا كان `asset_folder` مستخدماً؛ في وضع Legacy Fixed Folder يستخدم `folder` بدلاً منه.
- لا تُسجل ميزة الصور كمكتملة قبل رفع صورة فعلية واختبار ظهورها عند الزبون.

## CI وAPK
- تشغيل Flutter رقم 47560759429: كل خطوات التنسيق والتحليل والاختبارات وبناء Debug APK ورفع artifact وحفظ ملفات Android المولدة انتهت بنجاح.
- تشغيل الجودة رقم 47560759464: بناء الويب وNestJS واختبارات المجال وPostGIS وAPI scenarios انتهت بنجاح.
- لم تُرجع واجهة artifacts أي artifact متاح من التشغيل القديم؛ وثائق المشروع تسجل أن artifact السابق انتهت صلاحيته في 16 ديسمبر 2026.
- النجاح في CI لا يثبت اتصال API الإنتاجي أو نجاح التطبيق على هاتف حقيقي.
- لا يوجد إثبات على APK Release موقع.

## خطوات الإغلاق بالترتيب
1. أخذ نسخة احتياطية قابلة للاستعادة من Neon والتحقق من استعادتها/سلامتها.
2. تطبيق migrations 006 ثم 007 ثم 008 بعد مطابقة المخطط، ثم إعادة فحص الفهارس والجداول.
3. التحقق من إعدادات EthioDeploy وHealth endpoint وCORS وDATABASE_URL دون كشف الأسرار.
4. تهيئة Cloudinary role/folder permissions والتحقق من Dynamic/Fixed folder mode ثم تجربة رفع فعلية.
5. مراجعة حماية تسجيل الدخول ومحدد المعدل وتهيئة أول SUPER_ADMIN.
6. إكمال GPS السائق، endpoint استقبال الموقع، سياسات الاحتفاظ، صلاحيات كشف الموقع، ثم تتبع حي للزبون والإدارة.
7. اختيار مزود الخرائط بعد مقارنة الخيارات؛ لا تفعيل Google أو أي خدمة مدفوعة قبل موافقة المالك.
8. اختبار دورة الطلب والمال للحالتين CUSTOMER وRESTAURANT، وجميع الأدوار على قاعدة Neon الحقيقية.
9. بناء APK مع عنوان API الإنتاجي، إعداد توقيع Release، وتجربة التثبيت والتحديث على هاتف فعلي.
10. تحديث README وPROGRESS وMIGRATION_STATUS بعد كل تحقق فعلي.

## ضوابط لا تتغير
- التعديل على فرع `wasel-delivery` فقط؛ لا تلمس `main` ولا فرع Motion Studio الأصلي.
- لا تغيّر منطق العمولة أو المحفظة: العمولة من أجرة التوصيل فقط، تُخصم بعد اكتمال الطلب من رصيد السائق المسبق، والنسبة يحددها المدير.
- لا تحذف أو تعيد تهيئة بيانات Neon.
- لا تضع أسراراً في Git أو تطبيق Flutter أو المحادثة.
- لا تعاود تشغيل التصوير الآلي من المحاكي.


---

# ملحق تحديث — توحيد Supabase وخرائط دمشق (27 ديسمبر 2026)

> هذا الملحق أحدث من التدقيق الأصلي أعلاه، ويصحح المعلومات القديمة التي وصفت Neon بأنه الوجهة الوحيدة أو قالت إن Supabase غير متصل.

## المستودع والبيئة
- فرع التشغيل الأساسي: `wasel-delivery`، بقي دون تعديل في مرحلة التوحيد.
- فرع التوحيد: `wasel-supabase-unification`.
- PR #3 مفتوح كـDraft باتجاه `wasel-delivery` ولم يُدمج.
- Supabase project `wasel-storage`، id `tvylfueqtysgwroeoanm`، ACTIVE_HEALTHY.
- Neon production لا يزال المصدر التشغيلي authoritative حتى اكتمال النسخ والمطابقة والقطع والرجوع.

## Supabase live catalog
- 40 public application/reference tables: 38 WASEL core tables + map_places + map_road_edges.
- 42 public RLS policies.
- map_places public SELECT only لأنه OSM reference data؛ map_road_edges remains default-deny to clients.
- 12 public tables plus private.auth_claim_invites have RLS enabled without policies by design (internal/admin/financial/session/ledger/graph surfaces). These are intentionally default-deny.
- Supabase security advisor still flags platform-managed spatial_ref_sys, PostGIS extension placement, and three PostGIS st_estimatedextent SECURITY DEFINER overloads. No platform-owned PostGIS objects were modified.
- Damascus place-search and reverse-lookup RPCs are SECURITY INVOKER and were smoke-tested as anon using a temporary Arabic feature, then rolled back.
- Damascus routing RPC remains service_role-only and was smoke-tested with a temporary two-edge graph, then rolled back.
- The auth profile-claim flow requires a verified email and one-time hashed invitation. The invitation issuer/client onboarding is not deployed.
- Zero Supabase Edge Functions are deployed. The obsolete demo seed function containing hard-coded demo passwords and stale Nabk fixtures was deleted from the unification branch.

## Damascus OSM pipeline
- Corrected extraction run 52047251639 succeeded; expanded candidate run 52047785775 succeeded.
- Latest expanded artifact 17951326633 contains 21,879 road LineString ways, 168,836 building raw features, 9,573 landuse/leisure/natural raw features, 665 water features, 6,093 amenities, 503 addresses, 55 places and 119 administrative relation polygons for review.
- OSM relation 7328462 (`محافظة دمشق`, admin_level 4) is a valid MultiPolygon candidate used only to clip the basemap. It is not the approved WASEL delivery coverage polygon.
- A Tippecanoe + PMTiles build workflow and Arabic-first WASEL MapLibre style template have been added. The archive build has not yet been confirmed complete and no map archive/glyph files have been uploaded to Supabase Storage.
- Public-read bucket `wasel-map-assets` was created for static OSM map files, max 100 MiB per object; no objects uploaded yet.
- Flutter still uses flutter_map, Photon and public OSM raster tiles. MapLibre is not yet integrated.

## Current release gates
- Do not disable NestJS/Neon or change API_BASE_URL until Supabase Auth, Edge Functions/RPCs, Storage, Realtime, full data reconciliation, financial balance reconciliation, client acceptance tests and rollback rehearsal all pass.
- Demo catalogue records exist in Supabase but are not Supabase Auth users and are not visible in the current APK.
- No production data was copied/deleted and no financial rules were changed.


## Addendum — MapLibre dependency and PMTiles build
- MapLibre Flutter 0.5.0 resolved and compiled in Android CI; Flutter analysis/tests passed and debug APK build succeeded.
- MapLibre requires Flutter 3.47+/Dart 3.13+ and Android API 24; CI stable is 3.50.4 and mobile minSdk is now 24.
- PMTiles artifact 17950598859 contains a verified 7.2 MiB archive with roads, buildings, landuse, water, amenities, addresses, places and administrative boundaries.
- Arabic glyphs are self-hosted from pinned Noto Sans Regular PBF ranges; optional GitHub Actions upload publishes map assets to Supabase Storage when the repository secrets are configured.
- The Flutter map widget itself is not migrated yet; no external runtime provider has been removed from the current location picker.


## Addendum — asset publication and mobile constraints
- Added Noto Sans Regular glyph PBFs for Latin/Arabic plus the upstream SIL OFL 1.1 license file.
- PMTiles upload workflow now needs only the GitHub Actions secret SUPABASE_SECRET_KEY; the Supabase URL is configured in the workflow.
- Flutter SDK constraints are explicit (Dart >=3.13, Flutter >=3.47), MapLibre minimum Android SDK is 24, and PR workflow commits the resolved pubspec.lock back to the PR branch.
- Current Supabase Storage bucket exists but has zero map objects until the repository secret is added.


## Addendum — Supabase migration source integrity
- All migration versions recorded by Supabase are now represented by timestamp-matched files under supabase/migrations.
- Core migrations 001–009 are mirrored from database/migrations; NestJS retains its original migration directory.
- Missing historical Auth/restaurant/promotion migration sources were reconstructed from the live database. The reconstructed Auth trigger source is hardened against email-only identity linking.
- Migration 027 adds authenticated approved-promotion visibility; authenticated-role smoke test returned the five approved demo promotions.
