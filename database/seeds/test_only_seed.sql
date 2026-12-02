-- ============================================================================
-- WASEL (واصل) — TEST ENVIRONMENT ONLY SEED
-- DO NOT RUN IN PRODUCTION! Never seed default admin passwords in production.
-- ============================================================================

INSERT INTO service_zones (id, city_name, name_ar, center_point, base_delivery_fee, is_active)
VALUES (
    '11111111-1111-1111-1111-111111111111',
    'النبك',
    'وسط المدينة - ساحة الساعة [بيئة اختبار]',
    ST_SetSRID(ST_MakePoint(36.7285, 34.0247), 4326)::geography,
    8000.00,
    TRUE
)
ON CONFLICT (id) DO NOTHING;
