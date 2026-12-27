# توثيق قاعدة البيانات — واصل | WASEL

يوجد المخطط الرسمي الكامل في `database/migrations/001_initial_wasel_schema.sql` (PostgreSQL 16 + PostGIS).

## المبادئ المعمارية
1. **دقة مالية مطلقة**: جميع الأعمدة المالية من نوع `NUMERIC(14,2)` وأعمدة النسب `NUMERIC(5,2)`. لا يُسمح بأي نوع `FLOAT`/`DOUBLE` للمال.
2. **معاملات `SERIALIZABLE`**: عمليات إنشاء الطلب، تحديث الحالة، التسليم، خصم العمولة، مراجعة الشحن، والتسويات المالية تُنفذ داخل `BEGIN ISOLATION LEVEL SERIALIZABLE` مع أقفال `FOR UPDATE`.
3. **عدم قابلية التعديل (Append-Only Immutability)**:
   - يحتوي جدولا `financial_ledger` و `audit_logs` على مشغلي قاعدة بيانات `trg_immutable_financial_ledger` و `trg_immutable_audit_logs` لمنع أي `UPDATE` أو `DELETE` مباشرة.
   - أي تصحيح مالي يتم حصراً عبر قيد عكسي (`REVERSAL`) يشير إلى `reversal_of_ledger_id`.
4. **لقطات الطلب غير القابلة للتغيير (Immutable Order Snapshots)**:
   - يحفظ `order_items` كلاً من `product_name_snapshot`، `unit_price_snapshot`، و`selected_options_snapshot` لحظة إنشاء الطلب، بحيث لا تتأثر الفواتير التاريخية بأي تعديل لاحق في قائمة المطعم.
5. **عزل بيئة الاختبار**:
   - ملف `database/seeds/test_only_seed.sql` معزول تماماً ولا يُدرج في مجلد الهجرات `migrations/` ولا يُشغّل في الإنتاج.
