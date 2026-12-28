-- Two pre-provisioned demo profiles. Their credentials are created only when
-- the owner completes Supabase Auth signup using these reserved demo emails.
INSERT INTO public.users
  (id,full_name,email,phone,password_hash,is_active,is_verified,two_factor_enabled,two_factor_secret_enc,created_at,updated_at)
VALUES
  (gen_random_uuid(),'سائق واصل التجريبي','driver@wasel-demo.test','demo-driver-01',NULL,true,true,false,NULL,now(),now()),
  (gen_random_uuid(),'زبون واصل التجريبي','customer@wasel-demo.test','demo-customer-01',NULL,true,true,false,NULL,now(),now())
ON CONFLICT (email) DO NOTHING;

INSERT INTO public.user_roles(user_id,role_id)
SELECT u.id,r.id FROM public.users u
JOIN public.roles r ON r.code = CASE u.email
  WHEN 'driver@wasel-demo.test' THEN 'DRIVER'
  ELSE 'CUSTOMER' END
WHERE u.email IN ('driver@wasel-demo.test','customer@wasel-demo.test')
ON CONFLICT DO NOTHING;

INSERT INTO public.customer_profiles(user_id)
SELECT id FROM public.users WHERE email='customer@wasel-demo.test'
ON CONFLICT (user_id) DO NOTHING;

INSERT INTO public.driver_profiles
  (user_id,zone_id,national_id_hash,is_online,is_available_for_dispatch,rating_avg)
SELECT u.id,z.id,encode(extensions.digest('WASEL_DEMO_DRIVER','sha256'),'hex'),false,true,5.0
FROM public.users u CROSS JOIN public.service_zones z
WHERE u.email='driver@wasel-demo.test'
  AND z.id='a8577721-f6f7-4272-92f1-e51b9f610cb6'
ON CONFLICT (user_id) DO NOTHING;

INSERT INTO public.driver_wallets
  (driver_id,prepaid_balance_p,total_cash_collected,total_commissions_deducted,updated_at)
SELECT id,0,0,0,now() FROM public.users WHERE email='driver@wasel-demo.test'
ON CONFLICT (driver_id) DO NOTHING;

-- Add realistic selectable extras for demo menu items.
INSERT INTO public.product_options(product_id,option_name_ar,extra_price)
SELECT p.id,v.option_name,v.extra
FROM (VALUES
 ('restaurant1@wasel-demo.test','شاورما دجاج','حجم كبير',5000),
 ('restaurant2@wasel-demo.test','كلاسيك برغر','إضافة جبنة',3000),
 ('restaurant3@wasel-demo.test','عربي دجاج','زيادة ثوم',1000),
 ('restaurant4@wasel-demo.test','بيتزا مارغريتا','حجم كبير',10000),
 ('restaurant5@wasel-demo.test','سندويش فلافل','زيادة فلافل',3000)
) v(email,product_name,option_name,extra)
JOIN public.users u ON u.email=v.email
JOIN public.restaurants r ON r.owner_user_id=u.id
JOIN public.products p ON p.restaurant_id=r.id AND p.name_ar=v.product_name
WHERE NOT EXISTS (SELECT 1 FROM public.product_options o
                  WHERE o.product_id=p.id AND o.option_name_ar=v.option_name);
