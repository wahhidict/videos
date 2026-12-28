-- Clearly labelled WASEL demo seed data for Damascus (approximate central-city test pins only). No real customers,
-- orders, balances, payments, or personal data are created.
INSERT INTO public.users
  (id,full_name,email,phone,password_hash,is_active,is_verified,two_factor_enabled,two_factor_secret_enc,created_at,updated_at)
VALUES
  (gen_random_uuid(),'مدير مطبخ الشام','restaurant1@wasel-demo.test','demo-owner-01',NULL,true,true,false,NULL,now(),now()),
  (gen_random_uuid(),'مدير برغر هاوس','restaurant2@wasel-demo.test','demo-owner-02',NULL,true,true,false,NULL,now(),now()),
  (gen_random_uuid(),'مدير بيت الشاورما','restaurant3@wasel-demo.test','demo-owner-03',NULL,true,true,false,NULL,now(),now()),
  (gen_random_uuid(),'مدير بيتزا تايم','restaurant4@wasel-demo.test','demo-owner-04',NULL,true,true,false,NULL,now(),now()),
  (gen_random_uuid(),'مدير فلافل وحمص','restaurant5@wasel-demo.test','demo-owner-05',NULL,true,true,false,NULL,now(),now())
ON CONFLICT (email) DO NOTHING;

INSERT INTO public.user_roles(user_id,role_id)
SELECT u.id,r.id FROM public.users u CROSS JOIN public.roles r
WHERE u.email IN ('restaurant1@wasel-demo.test','restaurant2@wasel-demo.test',
                  'restaurant3@wasel-demo.test','restaurant4@wasel-demo.test',
                  'restaurant5@wasel-demo.test')
  AND r.code='RESTAURANT_OWNER'
ON CONFLICT DO NOTHING;

INSERT INTO public.restaurants
  (id,owner_user_id,zone_id,name_ar,description_ar,address_text,location,
   status,is_temporarily_closed,working_hours_json,holiday_notes,
   min_order_amount,delivery_fee,delivery_fee_paid_by,created_at)
SELECT gen_random_uuid(),u.id,z.id,v.restaurant_name,v.description,v.address,
       ST_SetSRID(ST_MakePoint(36.2765 + v.lng_offset,33.5138 + v.lat_offset),4326)::geography,
       'ACTIVE',false,
       '{"daily":{"open":"09:00","close":"23:00"},"note":"ساعات عمل تجريبية"}'::jsonb,
       'بيانات تجريبية — يمكن تعديلها لاحقاً',v.minimum,5000,'RESTAURANT',now()
FROM (VALUES
 ('restaurant1@wasel-demo.test','مطبخ الشام','مأكولات شامية ووجبات بيتية — مطعم تجريبي ضمن واصل.','دمشق، موقع تجريبي',15000,0.000,0.000),
 ('restaurant2@wasel-demo.test','برغر هاوس دمشق','برغر وسندويشات طازجة — مطعم تجريبي ضمن واصل.','دمشق، موقع تجريبي',18000,0.002,0.001),
 ('restaurant3@wasel-demo.test','بيت الشاورما','شاورما ومشاوي وسندويشات — مطعم تجريبي ضمن واصل.','دمشق، موقع تجريبي',16000,-0.002,0.001),
 ('restaurant4@wasel-demo.test','بيتزا تايم','بيتزا مخبوزة طازجة — مطعم تجريبي ضمن واصل.','دمشق، موقع تجريبي',20000,0.001,-0.002),
 ('restaurant5@wasel-demo.test','فلافل وحمص','فطور ومأكولات شعبية — مطعم تجريبي ضمن واصل.','دمشق، موقع تجريبي',10000,-0.001,-0.002)
) AS v(email,restaurant_name,description,address,minimum,lng_offset,lat_offset)
JOIN public.users u ON u.email=v.email
JOIN public.service_zones z ON z.id='a8577721-f6f7-4272-92f1-e51b9f610cb6'
WHERE NOT EXISTS (SELECT 1 FROM public.restaurants r WHERE r.owner_user_id=u.id);

INSERT INTO public.categories(id,restaurant_id,name_ar,sort_order)
SELECT gen_random_uuid(),r.id,v.category, v.sort_order
FROM (VALUES
 ('restaurant1@wasel-demo.test','وجبات شامية',1),('restaurant1@wasel-demo.test','مشروبات ومقبلات',2),
 ('restaurant2@wasel-demo.test','البرغر',1),('restaurant2@wasel-demo.test','الجوانب',2),
 ('restaurant3@wasel-demo.test','الشاورما',1),('restaurant3@wasel-demo.test','المشاوي',2),
 ('restaurant4@wasel-demo.test','البيتزا',1),('restaurant4@wasel-demo.test','الإضافات',2),
 ('restaurant5@wasel-demo.test','الفطور الشعبي',1),('restaurant5@wasel-demo.test','المقبلات',2)
) AS v(email,category,sort_order)
JOIN public.users u ON u.email=v.email
JOIN public.restaurants r ON r.owner_user_id=u.id
WHERE NOT EXISTS (SELECT 1 FROM public.categories c WHERE c.restaurant_id=r.id AND c.name_ar=v.category);

WITH menu(email,category,product,description,price) AS (
 VALUES
 ('restaurant1@wasel-demo.test','وجبات شامية','شاورما دجاج','شاورما دجاج مع الثوم والمخلل',22000),
 ('restaurant1@wasel-demo.test','وجبات شامية','كبسة دجاج','أرز متبل مع الدجاج',35000),
 ('restaurant1@wasel-demo.test','وجبات شامية','فتة حمص','حمص ولبن وخبز مقرمش',18000),
 ('restaurant1@wasel-demo.test','مشروبات ومقبلات','بطاطا مقلية','بطاطا مقرمشة',10000),
 ('restaurant2@wasel-demo.test','البرغر','كلاسيك برغر','برغر لحم مع الخضار والصوص',28000),
 ('restaurant2@wasel-demo.test','البرغر','تشيز برغر','برغر لحم مع الجبنة',32000),
 ('restaurant2@wasel-demo.test','البرغر','دبل برغر','قطعتا لحم مع الجبنة',42000),
 ('restaurant2@wasel-demo.test','الجوانب','بطاطا بالجبنة','بطاطا مع صوص الجبنة',14000),
 ('restaurant3@wasel-demo.test','الشاورما','عربي دجاج','شاورما دجاج مع البطاطا والثوم',26000),
 ('restaurant3@wasel-demo.test','الشاورما','صحن شاورما','صحن شاورما دجاج مع المقبلات',34000),
 ('restaurant3@wasel-demo.test','الشاورما','سندويش شاورما لحم','لحم مع الطحينة والمخلل',30000),
 ('restaurant3@wasel-demo.test','المشاوي','بروستد دجاج','قطع دجاج مقرمشة',38000),
 ('restaurant4@wasel-demo.test','البيتزا','بيتزا مارغريتا','جبنة موزاريلا وصلصة طماطم',30000),
 ('restaurant4@wasel-demo.test','البيتزا','بيتزا بيبروني','بيتزا بالبيبروني والجبنة',38000),
 ('restaurant4@wasel-demo.test','البيتزا','بيتزا خضار','خضار طازجة وموزاريلا',32000),
 ('restaurant4@wasel-demo.test','الإضافات','خبز بالثوم','خبز محمص مع الثوم والجبنة',12000),
 ('restaurant5@wasel-demo.test','الفطور الشعبي','سندويش فلافل','فلافل مع الخضار والطحينة',9000),
 ('restaurant5@wasel-demo.test','الفطور الشعبي','صحن حمص','حمص بزيت الزيتون',14000),
 ('restaurant5@wasel-demo.test','الفطور الشعبي','مسبحة','حمص ساخن مع الطحينة',15000),
 ('restaurant5@wasel-demo.test','المقبلات','تبولة','بقدونس وبرغل وخضار طازجة',12000)
)
INSERT INTO public.products
  (id,restaurant_id,category_id,name_ar,description_ar,price,is_available,is_deleted,created_at)
SELECT gen_random_uuid(),r.id,c.id,m.product,m.description,m.price,true,false,now()
FROM menu m
JOIN public.users u ON u.email=m.email
JOIN public.restaurants r ON r.owner_user_id=u.id
JOIN public.categories c ON c.restaurant_id=r.id AND c.name_ar=m.category
WHERE NOT EXISTS (SELECT 1 FROM public.products p WHERE p.restaurant_id=r.id AND p.name_ar=m.product);

INSERT INTO public.promotions
  (id,restaurant_id,title_ar,details_ar,discount_label,starts_at,ends_at,status,created_by_user_id,created_at)
SELECT gen_random_uuid(),r.id,'عرض افتتاح تجريبي','عرض تجريبي لاختبار ظهور العروض داخل التطبيق.','10%',now()-interval '1 day',now()+interval '90 days','APPROVED',u.id,now()
FROM public.users u JOIN public.restaurants r ON r.owner_user_id=u.id
WHERE u.email LIKE 'restaurant%@wasel-demo.test'
  AND NOT EXISTS (SELECT 1 FROM public.promotions p WHERE p.restaurant_id=r.id AND p.title_ar='عرض افتتاح تجريبي');
