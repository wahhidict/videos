-- OpenStreetMap-derived Damascus place-name seed.
-- Source: Geofabrik Syria OSM extract, prepared 2026-12-27.
-- Licence: ODbL. Attribution: © OpenStreetMap contributors.
-- Search index intentionally omits OSM population tags because several values carry old reference years.
-- Nearby duplicate labels are collapsed, preferring polygonal area representations over point/line candidates.
-- Idempotent upsert keyed by OSM type and ID.

with source_rows(osm_type,osm_id,place_type,name,name_ar,name_en,address_parts,search_text,lon,lat) as (
  values
  ('N',4035515320,'city','الحجر الأسود','الحجر الأسود','Al-Hajar al-Aswad','{"place":"city"}'::jsonb,'الحجر الأسود Al-Hajar al-Aswad',36.30480580,33.45652810),
  ('N',4035515321,'city','السبينة','السبينة','As-Sabina','{"place":"city"}'::jsonb,'السبينة As-Sabina',36.28052580,33.44013840),
  ('N',3887032461,'city','السيدة زينب','السيدة زينب','As-Sayyida Zeinab','{"place":"city","alt_name":"الست زينب"}'::jsonb,'السيدة زينب As-Sayyida Zeinab الست زينب',36.33624880,33.44648970),
  ('R',15045342,'city','اليرموك','اليرموك','Al-Yarmuk','{"place":"city"}'::jsonb,'اليرموك Al-Yarmuk',36.30618904,33.47111805),
  ('N',573517691,'city','جرمانا','جرمانا','Jaramana','{"place":"city"}'::jsonb,'جرمانا Jaramana',36.34827830,33.48638930),
  ('N',573518113,'city','حرستا','حرستا','Harasta','{"place":"city"}'::jsonb,'حرستا Harasta',36.36680690,33.55770860),
  ('N',567045909,'city','داريا','داريا','Darayya','{"place":"city"}'::jsonb,'داريا Darayya',36.23884580,33.45879110),
  ('N',1091272140,'city','دمشق','دمشق','Damascus','{"place":"city","alt_name":"الشام"}'::jsonb,'دمشق Damascus الشام Dimashq',36.30958140,33.51306950),
  ('N',567044303,'city','دوما','دوما','Duma','{"place":"city"}'::jsonb,'دوما Duma',36.40129330,33.56966290),
  ('N',567045908,'city','معضمية الشام','معضمية الشام','Mu''adammiyat ash-Sham','{"place":"city"}'::jsonb,'معضمية الشام Mu''adammiyat ash-Sham',36.19831050,33.46158760),
  ('N',12506635861,'neighbourhood','البرامكة','البرامكة','Al Baramkeh','{"place":"neighbourhood"}'::jsonb,'البرامكة Al Baramkeh',36.28843310,33.50425810),
  ('W',1031981060,'neighbourhood','Almaksaken','المساكن',null,'{"place":"neighbourhood"}'::jsonb,'Almaksaken المساكن',36.41018647,33.57043785),
  ('W',318159422,'neighbourhood','حارة اليهود','حارة اليهود','Jewish Quarter','{"place":"neighbourhood"}'::jsonb,'حارة اليهود Jewish Quarter',36.31530418,33.50805260),
  ('N',5222296937,'neighbourhood','زقاق الطالع','زقاق الطالع',null,'{"place":"neighbourhood"}'::jsonb,'زقاق الطالع',36.29461170,33.49331620),
  ('N',1119950317,'quarter','أبو جرش','أبو جرش','Abu Jarash','{"place":"quarter"}'::jsonb,'أبو جرش Abu Jarash',36.31157720,33.53494280),
  ('N',12506635864,'quarter','باب توما','باب توما','Bab Touma','{"place":"quarter"}'::jsonb,'باب توما Bab Touma',36.31669790,33.51104610),
  ('N',5442654546,'suburb','العجمي','العجمي','Al Ajami','{"place":"suburb"}'::jsonb,'العجمي Al Ajami',36.36704780,33.55338450),
  ('N',5442654547,'suburb','حي-الزحلة','حي-الزحلة','Al-Zahle','{"place":"suburb"}'::jsonb,'حي-الزحلة Al-Zahle',36.37103290,33.55715260),
  ('N',3887032459,'town','أشرفية','أشرفية','Ashrafia','{"place":"town","alt_name":"أشرفية صحنايا"}'::jsonb,'أشرفية Ashrafia أشرفية صحنايا Ashrafiyat Sahnaya',36.23997510,33.43289620),
  ('N',567121569,'town','البحدلية','البحدلية','Al-Bahdaliya','{"place":"town","alt_name":"حوش البحدلية"}'::jsonb,'البحدلية Al-Bahdaliya حوش البحدلية',36.34941020,33.42263470),
  ('N',12170643968,'town','البويضة','البويضة','Al-Buwaida','{"place":"town"}'::jsonb,'البويضة Al-Buwaida',36.32076920,33.42580280),
  ('N',270711970,'town','التل','التل','At-Tall','{"place":"town"}'::jsonb,'التل At-Tall',36.31199840,33.60862260),
  ('N',12506635869,'town','القابون','القابون','Qaboun','{"place":"town"}'::jsonb,'القابون Qaboun',36.33427220,33.54386080),
  ('N',12506635862,'town','المزة','المزة','Al Mazzeh','{"place":"town"}'::jsonb,'المزة Al Mazzeh',36.24568660,33.50215500),
  ('N',12506635863,'town','الميدان','الميدان','Al Midan','{"place":"town"}'::jsonb,'الميدان Al Midan',36.29690890,33.49328750),
  ('N',567038363,'town','الهامة','الهامة','Al-Hama','{"place":"town"}'::jsonb,'الهامة Al-Hama',36.22370300,33.55776540),
  ('N',3887032462,'town','ببيلا','ببيلا','Babella','{"place":"town"}'::jsonb,'ببيلا Babella',36.33105080,33.46842200),
  ('N',12506635867,'town','برزة','برزة','Barzeh','{"place":"town"}'::jsonb,'برزة Barzeh',36.32266340,33.55712200),
  ('N',567039315,'town','جديدة الوادي','جديدة الوادي','Jadidat al-Wadi','{"place":"town"}'::jsonb,'جديدة الوادي Jadidat al-Wadi',36.19054260,33.57234550),
  ('N',12290359493,'town','جديدة عرطوز','جديدة عرطوز','Jadidat Artuz','{"place":"town"}'::jsonb,'جديدة عرطوز Jadidat Artuz',36.16297630,33.43845970),
  ('N',12297001525,'town','حوش صهيا','حوش صهيا','Hosh Sahya','{"place":"town"}'::jsonb,'حوش صهيا Hosh Sahya',36.33347650,33.42179900),
  ('N',12506635868,'town','دمر','دمر','Dummar','{"place":"town"}'::jsonb,'دمر Dummar',36.23711400,33.53876910),
  ('N',12506635870,'town','دويلعة','دويلعة','Dwelaa','{"place":"town"}'::jsonb,'دويلعة Dwelaa',36.32742480,33.50156510),
  ('N',12506635866,'town','ركن الدين','ركن الدين','Rukn Al Din','{"place":"town"}'::jsonb,'ركن الدين Rukn Al Din',36.29879600,33.54001400),
  ('N',12506635865,'town','ساروجة','ساروجة','Sarouja','{"place":"town"}'::jsonb,'ساروجة Sarouja',36.29826520,33.51730740),
  ('N',567045913,'town','صحنايا','صحنايا','Sahnaya','{"place":"town"}'::jsonb,'صحنايا Sahnaya',36.22596810,33.42260990),
  ('N',3748726097,'town','ضاحية حرستا','ضاحية حرستا','Dahiyat Harasta','{"place":"town"}'::jsonb,'ضاحية حرستا Dahiyat Harasta',36.35362730,33.58016120),
  ('N',12346363185,'town','ضاحية قدسيا السكنية الجديدة','ضاحية قدسيا السكنية الجديدة','Dahiyat Qudsaiya','{"place":"town"}'::jsonb,'ضاحية قدسيا السكنية الجديدة Dahiyat Qudsaiya',36.19198140,33.53864370),
  ('N',567043659,'town','عربين','عربين','Arbin','{"place":"town","alt_name":"عربيل"}'::jsonb,'عربين Arbin عربيل Arbil',36.36661120,33.53800790),
  ('N',567030702,'town','قدسيا','قدسيا','Qudsaiya','{"place":"town"}'::jsonb,'قدسيا Qudsaiya',36.21572070,33.54746460),
  ('N',573519273,'town','معربا','معربا','Ma''raba','{"place":"town"}'::jsonb,'معربا Ma''raba',36.29762620,33.57595280),
  ('N',567125800,'town','يلدا','يلدا','Yalda','{"place":"town"}'::jsonb,'يلدا Yalda',36.32166000,33.46525680)
),
normalized as (
  select osm_type,osm_id,place_type,name,name_ar,name_en,address_parts,search_text,
         st_setsrid(st_makepoint(lon,lat),4326) as geom
  from source_rows
)
insert into public.map_places(
  osm_type,osm_id,place_type,name,name_ar,name_en,address_parts,search_text,geom
)
select osm_type,osm_id,place_type,name,name_ar,name_en,address_parts,search_text,geom
from normalized
on conflict(osm_type,osm_id) do update set
  place_type=excluded.place_type,
  name=excluded.name,
  name_ar=excluded.name_ar,
  name_en=excluded.name_en,
  address_parts=excluded.address_parts,
  search_text=excluded.search_text,
  geom=excluded.geom,
  imported_at=now();