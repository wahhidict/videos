-- Relocate clearly synthetic WASEL demo fixtures from Al-Nabk to Damascus.
-- The central-city point is an approximate visual/test anchor, NOT a verified service boundary.
update public.service_zones
set city_name = 'دمشق',
    name_ar = 'دمشق - نطاق اختبار تجريبي',
    center_point = ST_SetSRID(ST_MakePoint(36.2765, 33.5138),4326)::geography
where id = 'a8577721-f6f7-4272-92f1-e51b9f610cb6';

update public.restaurants r
set location = ST_SetSRID(
      ST_MakePoint(
        36.2765 + (ST_X(r.location::geometry) - 36.733),
        33.5138 + (ST_Y(r.location::geometry) - 34.020)
      ),4326
    )::geography,
    address_text = 'دمشق، موقع تجريبي',
    name_ar = case when r.name_ar = 'برغر هاوس النبك' then 'برغر هاوس دمشق' else r.name_ar end
from public.users u
where r.owner_user_id = u.id
  and u.email in (
    'restaurant1@wasel-demo.test','restaurant2@wasel-demo.test',
    'restaurant3@wasel-demo.test','restaurant4@wasel-demo.test',
    'restaurant5@wasel-demo.test'
  );

comment on column public.service_zones.coverage_polygon is
  'Service boundary must be explicitly configured and verified before production activation; demo center points are not boundaries.';