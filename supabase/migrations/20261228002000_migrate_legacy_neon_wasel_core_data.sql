BEGIN;

INSERT INTO public.users
  (id,full_name,email,phone,password_hash,is_active,is_verified,two_factor_enabled,two_factor_secret_enc,created_at,updated_at)
VALUES
  ('719fdaad-34ff-4e0e-b1bb-4b328a73874e','wahedldaa','wheed.asa@gmail.com','+963945333924',NULL,true,true,false,NULL,'2026-12-02T17:44:16.9272Z','2026-12-02T17:44:16.9272Z'),
  ('149cf522-cbaf-4b02-94ae-651cdd1cd2cc','مالك','malik.bob@gmail.com','0957708570',NULL,true,false,false,NULL,'2026-12-02T19:59:38.775841Z','2026-12-02T19:59:38.775841Z'),
  ('aecf867d-0cad-4087-8b43-d001741ce0b7','mhd','mhd.asa@gmail.com','0957708577',NULL,true,false,false,NULL,'2026-12-02T20:05:14.847693Z','2026-12-02T20:05:14.847693Z'),
  ('d6f51c5d-f303-48d8-b1f7-33cb37a243df','mhd','mhd@gmail.com','0957708576',NULL,true,false,false,NULL,'2026-12-03T16:28:35.855986Z','2026-12-03T16:28:35.855986Z'),
  ('b5d382e9-1788-4fc8-8898-1770970ac541','mhd','mhh@gmail.com','0957708579',NULL,true,false,false,NULL,'2026-12-03T18:36:08.56912Z','2026-12-03T18:36:08.56912Z'),
  ('ccfc3b47-7975-4e02-b0e5-58711590cbba','جا','alaakhsy5@gmail.com','0991267631',NULL,true,false,false,NULL,'2026-12-03T19:42:26.322818Z','2026-12-03T19:42:26.322818Z'),
  ('3050983c-ba30-4783-b151-1f4651f91ec4','bar','bar@gmail.com','0945333925',NULL,true,false,false,NULL,'2026-12-04T01:40:35.565976Z','2026-12-04T01:40:35.565976Z'),
  ('af1aff34-fa8e-4558-b579-77842030be9e','ممدوح','mm@gmail.com','099448866',NULL,true,false,false,NULL,'2026-12-04T03:39:00.276234Z','2026-12-04T03:39:00.276234Z')
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.user_roles(user_id,role_id,assigned_at) VALUES
 ('719fdaad-34ff-4e0e-b1bb-4b328a73874e',6,'2026-12-02T17:44:16.9272Z'),
 ('149cf522-cbaf-4b02-94ae-651cdd1cd2cc',1,'2026-12-02T19:59:38.775841Z'),
 ('aecf867d-0cad-4087-8b43-d001741ce0b7',3,'2026-12-02T20:05:14.847693Z'),
 ('d6f51c5d-f303-48d8-b1f7-33cb37a243df',3,'2026-12-03T16:28:35.855986Z'),
 ('b5d382e9-1788-4fc8-8898-1770970ac541',3,'2026-12-03T18:36:08.56912Z'),
 ('ccfc3b47-7975-4e02-b0e5-58711590cbba',3,'2026-12-03T19:42:26.322818Z'),
 ('3050983c-ba30-4783-b151-1f4651f91ec4',3,'2026-12-04T01:40:35.565976Z'),
 ('af1aff34-fa8e-4558-b579-77842030be9e',1,'2026-12-04T03:39:00.276234Z')
ON CONFLICT (user_id,role_id) DO NOTHING;

INSERT INTO public.service_zones
 (id,city_name,name_ar,center_point,coverage_polygon,base_delivery_fee,is_active,created_at)
VALUES
 ('f999aca7-22b3-4951-a2f5-2330301cfb86','النبك','لنبك – كامل المدينة',public.st_geogfromtext('SRID=4326;POINT(36.72848 34.02403)'),public.st_geogfromtext('SRID=4326;POLYGON((36.708 34.02,36.712 34.01,36.721 34.006,36.735 34.008,36.745 34.014,36.752 34.024,36.748 34.034,36.738 34.041,36.723 34.04,36.712 34.033,36.708 34.02))'),50.00,true,'2026-12-02T20:09:11.928237Z'),
 ('e074c0b9-2f29-40fa-b5d8-e8009788ea85','دمشق','دمشق',public.st_geogfromtext('SRID=4326;POINT(36.2852340454 33.5092243693)'),public.st_geogfromtext('SRID=4326;POLYGON((36.30714106081126 33.56407843477194,36.33495465363433 33.562111817106654,36.35109763634682 33.54388316177847,36.35012570393809 33.53289349763679,36.35209232160332 33.51435110302094,36.34310206980467 33.492437363193744,36.320120342779546 33.47298620994559,36.31660892006556 33.46069053504016,36.297504634431334 33.46349998923307,36.236820432317074 33.48906601888166,36.214344802370704 33.4764234763623,36.20900683949401 33.486537510197934,36.23033101886142 33.50522141763429,36.206478331709604 33.514912993140115,36.19074539038746 33.51322732098407,36.18315986523555 33.531488770989995,36.221628573499856 33.549457141833614,36.25151387606451 33.55031211111503,36.30714106081126 33.56407843477194))'),5000.00,true,'2026-12-04T01:32:48.188219Z')
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.restaurants
 (id,owner_user_id,zone_id,name_ar,description_ar,address_text,location,logo_url,cover_image_url,status,is_temporarily_closed,working_hours_json,holiday_notes,min_order_amount,delivery_fee,delivery_fee_paid_by,created_at,deleted_at,deleted_by_user_id)
VALUES
 ('b21bc8db-16ca-4dfd-ad90-96bafb4e6a23','aecf867d-0cad-4087-8b43-d001741ce0b7','f999aca7-22b3-4951-a2f5-2330301cfb86','اليوان','مشاوي','نبك نص الشارع',public.st_geogfromtext('SRID=4326;POINT(36.72848 34.02403)'),NULL,NULL,'SUSPENDED',true,'{}'::jsonb,NULL,500.00,50.00,'CUSTOMER','2026-12-02T20:10:51.662237Z','2026-12-04T03:16:37.895613Z','719fdaad-34ff-4e0e-b1bb-4b328a73874e'),
 ('4b58a0c7-f905-4318-a103-68ac25f5bca7','3050983c-ba30-4783-b151-1f4651f91ec4','e074c0b9-2f29-40fa-b5d8-e8009788ea85','bar','مشاوي','دمشق فحامة جانب نبيل نفيسة',public.st_geogfromtext('SRID=4326;POINT(36.2844276 33.4794022)'),NULL,NULL,'ACTIVE',false,'{}'::jsonb,NULL,50000.00,15000.00,'CUSTOMER','2026-12-04T01:41:52.317995Z',NULL,NULL)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.customer_profiles(user_id,default_zone_id,notes) VALUES
 ('149cf522-cbaf-4b02-94ae-651cdd1cd2cc',NULL,NULL),
 ('af1aff34-fa8e-4558-b579-77842030be9e',NULL,NULL)
ON CONFLICT (user_id) DO NOTHING;

INSERT INTO public.categories(id,restaurant_id,name_ar,sort_order)
VALUES ('b295db73-6c98-4dd1-a46d-7553c88b9a9c','4b58a0c7-f905-4318-a103-68ac25f5bca7','مشوي',0)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.products(id,restaurant_id,category_id,name_ar,description_ar,price,is_available,is_deleted,created_at)
VALUES ('cba26cd8-46e5-43d9-91a3-b8220ab2bbbc','4b58a0c7-f905-4318-a103-68ac25f5bca7','b295db73-6c98-4dd1-a46d-7553c88b9a9c','فروج','فروج مع مايونيز',70000,true,false,'2026-12-04T01:44:00.204393Z')
ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS private.neon_legacy_order_archive (
 order_id uuid PRIMARY KEY, order_number text NOT NULL, original_order jsonb NOT NULL,
 order_items jsonb NOT NULL DEFAULT '[]'::jsonb, status_history jsonb NOT NULL DEFAULT '[]'::jsonb,
 archived_at timestamptz NOT NULL DEFAULT now(), archive_reason text NOT NULL
);
REVOKE ALL ON private.neon_legacy_order_archive FROM PUBLIC, anon, authenticated;
GRANT SELECT,INSERT,UPDATE,DELETE ON private.neon_legacy_order_archive TO service_role;

INSERT INTO private.neon_legacy_order_archive
 (order_id,order_number,original_order,order_items,status_history,archived_at,archive_reason)
VALUES
 ('415b78fe-c39f-4186-b423-2dd74026cec3','WSL-658988-110',
  '{"id":"415b78fe-c39f-4186-b423-2dd74026cec3","order_number":"WSL-658988-110","customer_id":"af1aff34-fa8e-4558-b579-77842030be9e","restaurant_id":"4b58a0c7-f905-4318-a103-68ac25f5bca7","driver_id":null,"zone_id":"e074c0b9-2f29-40fa-b5d8-e8009788ea85","delivery_address_text":"جانب هداك","delivery_wkt":"POINT(36.2870809 33.4809517)","customer_phone":"0945333928","delivery_notes":null,"status":"READY","food_amount_f":"70000.00","delivery_fee_d":"15000.00","delivery_fee_paid_by":"CUSTOMER","total_customer_due":"85000.00","cash_collected_from_customer":"0.00","commission_amount_c":"0.00","commission_rate_snapshot":null,"is_commission_deducted":false,"is_delivery_completed":false,"prep_minutes_estimate":null,"rejection_or_cancel_reason":null,"created_at":"2026-12-04T03:40:58.911672Z","updated_at":"2026-12-04T05:12:40.577Z","delivered_at":null}'::jsonb,
  '[{"id":"a829ec5b-dba4-4d20-8db9-c4c07c605eaa","order_id":"415b78fe-c39f-4186-b423-2dd74026cec3","quantity":1,"item_notes":"","line_total":70000,"product_id":"cba26cd8-46e5-43d9-91a3-b8220ab2bbbc","unit_price_snapshot":70000,"product_name_snapshot":"فروج","selected_options_snapshot":[]}]'::jsonb,
  '[{"id":"b3401784-6258-4278-a714-cc2928e079c7","note":"تم إنشاء الطلب من الزبون","order_id":"415b78fe-c39f-4186-b423-2dd74026cec3","to_status":"PENDING","created_at":"2026-12-04T03:40:58.911672Z","from_status":null,"changed_by_user_id":"af1aff34-fa8e-4558-b579-77842030be9e"},{"id":"bb93b1c8-557f-46c3-b345-e52c9a7081dd","note":null,"order_id":"415b78fe-c39f-4186-b423-2dd74026cec3","to_status":"ACCEPTED","created_at":"2026-12-04T05:11:42.61077Z","from_status":"PENDING","changed_by_user_id":"3050983c-ba30-4783-b151-1f4651f91ec4"},{"id":"2966a5bd-e37d-425e-9a9b-d6cdc9633d93","note":null,"order_id":"415b78fe-c39f-4186-b423-2dd74026cec3","to_status":"PREPARING","created_at":"2026-12-04T05:12:08.214364Z","from_status":"ACCEPTED","changed_by_user_id":"3050983c-ba30-4783-b151-1f4651f91ec4"},{"id":"9dbce8de-4ef6-47ef-ae9e-14aec17fbcfd","note":null,"order_id":"415b78fe-c39f-4186-b423-2dd74026cec3","to_status":"READY","created_at":"2026-12-04T05:12:40.577Z","from_status":"PREPARING","changed_by_user_id":"3050983c-ba30-4783-b151-1f4651f91ec4"}]'::jsonb,
  now(),'أرشيف من Neon: الطلب قديم وحالته READY منذ 2026-12-04، ولا يجوز إعادته إلى طابور التوصيل الحالي تلقائياً.'),
 ('af977387-f0c2-4bad-b2cd-4ac1f0c3f400','WSL-167999-553',
  '{"id":"af977387-f0c2-4bad-b2cd-4ac1f0c3f400","order_number":"WSL-167999-553","customer_id":"af1aff34-fa8e-4558-b579-77842030be9e","restaurant_id":"4b58a0c7-f905-4318-a103-68ac25f5bca7","driver_id":null,"zone_id":"e074c0b9-2f29-40fa-b5d8-e8009788ea85","delivery_address_text":"ميدان","delivery_wkt":"POINT(36.2844285 33.4793917)","customer_phone":"0945333925","delivery_notes":null,"status":"READY","food_amount_f":"70000.00","delivery_fee_d":"15000.00","delivery_fee_paid_by":"CUSTOMER","total_customer_due":"85000.00","cash_collected_from_customer":"0.00","commission_amount_c":"0.00","commission_rate_snapshot":null,"is_commission_deducted":false,"is_delivery_completed":false,"prep_minutes_estimate":null,"rejection_or_cancel_reason":null,"created_at":"2026-12-04T19:06:07.919564Z","updated_at":"2026-12-04T20:48:43.111325Z","delivered_at":null}'::jsonb,
  '[{"id":"9aa9ecc5-93ba-42eb-8482-9078c1724fc7","order_id":"af977387-f0c2-4bad-b2cd-4ac1f0c3f400","quantity":1,"item_notes":"","line_total":70000,"product_id":"cba26cd8-46e5-43d9-91a3-b8220ab2bbbc","selected_options_snapshot":[],"unit_price_snapshot":70000,"product_name_snapshot":"فروج"}]'::jsonb,
  '[{"id":"945b1aa9-d524-4c77-ab98-d7f550e75aa8","note":"تم إنشاء الطلب من الزبون","order_id":"af977387-f0c2-4bad-b2cd-4ac1f0c3f400","to_status":"PENDING","created_at":"2026-12-04T19:06:07.919564Z","from_status":null,"changed_by_user_id":"af1aff34-fa8e-4558-b579-77842030be9e"},{"id":"684f8ae0-3c1b-47c9-99ba-c225a002377e","note":null,"order_id":"af977387-f0c2-4bad-b2cd-4ac1f0c3f400","to_status":"ACCEPTED","created_at":"2026-12-04T19:24:22.076464Z","from_status":"PENDING","changed_by_user_id":"3050983c-ba30-4783-b151-1f4651f91ec4"},{"id":"59bb2e6e-6d0f-4d7e-9147-f40c0c869efc","note":null,"order_id":"af977387-f0c2-4bad-b2cd-4ac1f0c3f400","to_status":"PREPARING","created_at":"2026-12-04T20:48:10.942223Z","from_status":"ACCEPTED","changed_by_user_id":"3050983c-ba30-4783-b151-1f4651f91ec4"},{"id":"18601195-39cf-4494-b6e3-822231b49b3a","note":null,"order_id":"af977387-f0c2-4bad-b2cd-4ac1f0c3f400","to_status":"READY","created_at":"2026-12-04T20:48:43.111325Z","from_status":"PREPARING","changed_by_user_id":"3050983c-ba30-4783-b151-1f4651f91ec4"}]'::jsonb,
  now(),'أرشيف من Neon: الطلب قديم وحالته READY منذ 2026-12-04، ولا يجوز إعادته إلى طابور التوصيل الحالي تلقائياً.')
ON CONFLICT (order_id) DO NOTHING;

INSERT INTO public.audit_logs
 (id,actor_user_id,action_type,entity_type,entity_id,previous_value,new_value,reason,request_reference,created_at)
VALUES
 ('757dfd3e-9bcd-467c-a1b6-85bba29524f0','719fdaad-34ff-4e0e-b1bb-4b328a73874e','SUPER_ADMIN_BOOTSTRAPPED','users','719fdaad-34ff-4e0e-b1bb-4b328a73874e',NULL,'SUPER_ADMIN','Initial production bootstrap','bootstrap','2026-12-02T17:44:16.9272Z'),
 ('20b1ac1a-4a8d-4541-9bc7-32b9ebb010d5','719fdaad-34ff-4e0e-b1bb-4b328a73874e','SERVICE_ZONE_CREATED','service_zones','f999aca7-22b3-4951-a2f5-2330301cfb86',NULL,'{"id":"f999aca7-22b3-4951-a2f5-2330301cfb86","city_name":"النبك","name_ar":"لنبك – كامل المدينة","base_delivery_fee":"50.00","is_active":true,"centerLat":34.02403,"centerLng":36.72848}','إنشاء منطقة خدمة بحدود جغرافية','zone-create-1796242151982','2026-12-02T20:09:11.928237Z'),
 ('eb95da20-05b9-4a3b-8277-b1cc7d87af52','719fdaad-34ff-4e0e-b1bb-4b328a73874e','RESTAURANT_APPLICATION_REVIEWED','restaurants','b21bc8db-16ca-4dfd-ad90-96bafb4e6a23','PENDING_REVIEW','SUSPENDED','يرجى استكمال بيانات المطعم ومراجعة الطلب مجدداً.','restaurant-review-1796244093189','2026-12-02T20:41:33.143743Z'),
 ('45c6eba2-0bdd-408b-b50c-c672f559a639','719fdaad-34ff-4e0e-b1bb-4b328a73874e','SERVICE_ZONE_CREATED','service_zones','e074c0b9-2f29-40fa-b5d8-e8009788ea85',NULL,'{"id":"e074c0b9-2f29-40fa-b5d8-e8009788ea85","city_name":"دمشق","name_ar":"دمشق","base_delivery_fee":"5000.00","is_active":true,"centerLat":33.5092243693,"centerLng":36.2852340454}','إنشاء منطقة خدمة بحدود جغرافية','zone-create-1796347968249','2026-12-04T01:32:48.188219Z'),
 ('1a27a8b8-78e4-40fe-aaa8-3986271c49de','719fdaad-34ff-4e0e-b1bb-4b328a73874e','RESTAURANT_APPLICATION_REVIEWED','restaurants','4b58a0c7-f905-4318-a103-68ac25f5bca7','PENDING_REVIEW','ACTIVE','ضمن المنطقة','restaurant-review-1796348592059','2026-12-04T01:43:11.991794Z'),
 ('02b00ee4-52a1-46bf-9193-4def370ded70','719fdaad-34ff-4e0e-b1bb-4b328a73874e','RESTAURANT_SOFT_DELETED','RESTAURANT','b21bc8db-16ca-4dfd-ad90-96bafb4e6a23','{"status":"SUSPENDED"}','{"deleted":true}','غير مطابق للمعايير','restaurant-delete-1796354197967','2026-12-04T03:16:37.895613Z')
ON CONFLICT (id) DO NOTHING;

COMMIT;