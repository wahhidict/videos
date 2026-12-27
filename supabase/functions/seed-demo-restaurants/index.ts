import { createClient } from "npm:@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const RUN_KEY = "wsl-demo-seed-2026-12-27-8f4c2d91a7e63b05c9d8127f4a6e3b90";
const ZONE_ID = "a8577721-f6f7-4272-92f1-e51b9f610cb6";

const restaurants = [
  { email:"restaurant1@wasel-demo.test", password:"WslDemo!2026-A1", owner:"مدير مطبخ الشام", name:"مطبخ الشام", desc:"مأكولات شامية ووجبات بيتية — بيانات تجريبية لواصل.", address:"النبك، وسط المدينة", min:15000, fee:5000, categories:[{name:"الوجبات الشامية",items:[["شاورما دجاج","شاورما دجاج طازجة مع الثوم والمخلل",22000],["كبسة دجاج","أرز متبل مع الدجاج",35000],["فتة حمص","حمص ولبن وخبز مقرمش",18000]]},{name:"المقبلات",items:[["بطاطا مقلية","بطاطا مقرمشة",10000]]}]},
  { email:"restaurant2@wasel-demo.test", password:"WslDemo!2026-B2", owner:"مدير برغر هاوس", name:"برغر هاوس النبك", desc:"برغر طازج وسندويشات — بيانات تجريبية لواصل.", address:"النبك، الشارع العام", min:18000, fee:5000, categories:[{name:"البرغر",items:[["كلاسيك برغر","برغر لحم مع الخضار والصوص",28000],["تشيز برغر","برغر لحم مع الجبنة",32000],["دبل برغر","قطعتا لحم مع الجبنة",42000]]},{name:"الجوانب",items:[["بطاطا بالجبنة","بطاطا مع صوص الجبنة",14000]]}]},
  { email:"restaurant3@wasel-demo.test", password:"WslDemo!2026-C3", owner:"مدير بيت الشاورما", name:"بيت الشاورما", desc:"شاورما ومشاوي وسندويشات — بيانات تجريبية لواصل.", address:"النبك، السوق", min:16000, fee:5000, categories:[{name:"الشاورما",items:[["عربي دجاج","شاورما دجاج مع البطاطا والثوم",26000],["صحن شاورما","صحن شاورما دجاج مع المقبلات",34000],["سندويش شاورما لحم","لحم مع الطحينة والمخلل",30000]]},{name:"المشاوي",items:[["بروستد دجاج","قطع دجاج مقرمشة",38000]]}]},
  { email:"restaurant4@wasel-demo.test", password:"WslDemo!2026-D4", owner:"مدير بيتزا تايم", name:"بيتزا تايم", desc:"بيتزا مخبوزة طازجة — بيانات تجريبية لواصل.", address:"النبك، الحي الشرقي", min:20000, fee:5000, categories:[{name:"البيتزا",items:[["مارغريتا","جبنة وموزاريلا وصلصة طماطم",30000],["بيبروني","بيتزا بالبيبروني والجبنة",38000],["بيتزا خضار","خضار طازجة وموزاريلا",32000]]},{name:"بيتزا خاصة",items:[["أربع أجبان","مزيج من أربعة أنواع جبنة",42000]]}]},
  { email:"restaurant5@wasel-demo.test", password:"WslDemo!2026-E5", owner:"مدير فلافل وحمص", name:"فلافل وحمص", desc:"فطور ومأكولات شعبية — بيانات تجريبية لواصل.", address:"النبك، ساحة البلدة", min:10000, fee:5000, categories:[{name:"الفطور الشعبي",items:[["سندويش فلافل","فلافل مع الخضار والطحينة",9000],["صحن حمص","حمص بزيت الزيتون",14000],["مسبحة","حمص ساخن مع الطحينة",15000]]},{name:"أطباق شعبية",items:[["فول مدمس","فول مع الليمون وزيت الزيتون",13000]]}]}
];

Deno.serve(async (req) => {
  if (req.method !== "GET") return new Response("Method not allowed", {status:405});
  const supplied = new URL(req.url).searchParams.get("key") ?? "";
  if (supplied !== RUN_KEY) return new Response("Not found", {status:404});
  const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY, {auth:{autoRefreshToken:false,persistSession:false}});
  const created = [];
  try {
    const {data: listed, error:listError} = await admin.auth.admin.listUsers({page:1,perPage:1000});
    if (listError) throw listError;
    for (const item of restaurants) {
      let authUser = listed.users.find(u => u.email?.toLowerCase() === item.email.toLowerCase());
      if (!authUser) {
        const {data, error} = await admin.auth.admin.createUser({
          email:item.email, password:item.password, email_confirm:true,
          user_metadata:{full_name:item.owner, demo_account:true, app:"WASEL"}
        });
        if (error) throw new Error("Auth create "+item.email+": "+error.message);
        authUser = data.user;
      }
      const userId = authUser.id;
      const {error:roleDeleteError} = await admin.from("user_roles").delete().eq("user_id",userId).eq("role_id",1);
      if (roleDeleteError) throw roleDeleteError;
      const {error:roleError} = await admin.from("user_roles").upsert({user_id:userId,role_id:3},{onConflict:"user_id,role_id"});
      if (roleError) throw roleError;

      let {data:existingRestaurant,error:findError} = await admin.from("restaurants").select("id").eq("owner_user_id",userId).maybeSingle();
      if (findError) throw findError;
      let restaurantId = existingRestaurant?.id;
      if (!restaurantId) {
        const {data:restaurant,error:restaurantError} = await admin.from("restaurants").insert({
          owner_user_id:userId,zone_id:ZONE_ID,name_ar:item.name,description_ar:item.desc,
          address_text:item.address,location:"SRID=4326;POINT(36.733 34.020)",
          status:"ACTIVE",is_temporarily_closed:false,
          working_hours_json:{daily:{open:"09:00",close:"23:00"},note:"ساعات تجريبية"},
          holiday_notes:"بيانات تجريبية",min_order_amount:item.min,delivery_fee:item.fee,
          delivery_fee_paid_by:"RESTAURANT"
        }).select("id").single();
        if (restaurantError) throw new Error("Restaurant "+item.name+": "+restaurantError.message);
        restaurantId = restaurant.id;
      }
      const {count:existingProducts,error:countError} = await admin.from("products").select("id",{count:"exact",head:true}).eq("restaurant_id",restaurantId);
      if (countError) throw countError;
      let productCount = existingProducts ?? 0;
      if (productCount === 0) {
        for (const category of item.categories) {
          const {data:cat,error:catError} = await admin.from("categories").insert({restaurant_id:restaurantId,name_ar:category.name,sort_order:0}).select("id").single();
          if (catError) throw catError;
          const rows = category.items.map(([name,description,price])=>({
            restaurant_id:restaurantId,category_id:cat.id,name_ar:name,description_ar:description,
            price,is_available:true,is_deleted:false
          }));
          const {data:inserted,error:productError} = await admin.from("products").insert(rows).select("id");
          if (productError) throw productError;
          productCount += inserted?.length ?? rows.length;
        }
      }
      created.push({restaurant:item.name,owner:item.owner,email:item.email,restaurant_id:restaurantId,products:productCount});
    }
    return Response.json({ok:true,zone_id:ZONE_ID,restaurants:created},{headers:{"Cache-Control":"no-store"}});
  } catch (e) {
    return Response.json({ok:false,partial:created,error:String(e)},{status:500,headers:{"Cache-Control":"no-store"}});
  }
});