-- 87: เพิ่มปีกบิน 12 แบบในรายการอุปกรณ์บิน (ใช้ farm_fly_buy ตัวเดิม)
create or replace function public.farm_fly_cat() returns jsonb language sql immutable as $f$
select '{
 "fly_paras":{"n":"ร่มลอยลม","coins":5000,"cost":{"r_dew":5,"r_seed":3}},
 "fly_cloud":{"n":"เมฆวิเศษ","coins":12000,"cost":{"r_firefly":10,"r_dew":8}},
 "fly_wings":{"n":"ปีกบิน","coins":20000,"cost":{"r_star":3,"r_firefly":8},"free":["back_angel","back_bat"]},
 "fly_sword":{"n":"ดาบบิน","coins":25000,"cost":{"r_crystal":8,"r_gold":4}},
 "fly_crane":{"n":"นกกระเรียน","coins":35000,"cost":{"r_star":5,"r_goldcarrot":8}},
 "fly_dragon":{"n":"มังกรหยก","coins":60000,"cost":{"r_star":8,"r_crystal":10,"r_gold":6}},
 "fly_wg_sakura":{"n":"ปีกซากุระ","coins":22000,"cost":{"r_dew":8,"r_firefly":8}},
 "fly_wg_night":{"n":"ปีกราตรี","coins":25000,"cost":{"r_crystal":6,"r_star":3}},
 "fly_wg_fairy":{"n":"ปีกผีเสื้อราชินี","coins":25000,"cost":{"r_firefly":12,"r_dew":10}},
 "fly_wg_bat":{"n":"ปีกมังกรเพลิง","coins":30000,"cost":{"r_crystal":8,"r_gold":4}},
 "fly_wg_phoenix":{"n":"ปีกหงส์ไฟ","coins":35000,"cost":{"r_star":5,"r_gold":5}},
 "fly_wg_ice":{"n":"ปีกคริสตัลน้ำแข็ง","coins":35000,"cost":{"r_crystal":12,"r_dew":10}},
 "fly_wg_ivory":{"n":"ปีกเทพงาช้าง","coins":28000,"cost":{"r_star":4,"r_firefly":6}},
 "fly_wg_macaw":{"n":"ปีกมาคอว์ฟ้า","coins":24000,"cost":{"r_firefly":10,"r_seed":4}},
 "fly_wg_sapphire":{"n":"ปีกไพลิน","coins":30000,"cost":{"r_crystal":9,"r_star":3}},
 "fly_wg_sky":{"n":"ปีกเมฆาคราม","coins":32000,"cost":{"r_star":4,"r_dew":10}},
 "fly_wg_raven":{"n":"ปีกอีกาดำ","coins":38000,"cost":{"r_star":6,"r_gold":5}},
 "fly_wg_star":{"n":"ปีกทางช้างเผือก","coins":45000,"cost":{"r_star":8,"r_crystal":8}}
}'::jsonb $f$;
