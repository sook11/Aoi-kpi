-- 86: อุปกรณ์บินในเมืองใหม่ ต้องซื้อด้วยเหรียญ หรือแลกด้วยของหายาก (เก็บสิทธิ์ใน emp_avatar.unlocked คีย์ fly_*)
create or replace function public.farm_fly_cat() returns jsonb language sql immutable as $f$
select '{
 "fly_paras":{"n":"ร่มลอยลม","coins":5000,"cost":{"r_dew":5,"r_seed":3}},
 "fly_cloud":{"n":"เมฆวิเศษ","coins":12000,"cost":{"r_firefly":10,"r_dew":8}},
 "fly_wings":{"n":"ปีกบิน","coins":20000,"cost":{"r_star":3,"r_firefly":8},"free":["back_angel","back_bat"]},
 "fly_sword":{"n":"ดาบบิน","coins":25000,"cost":{"r_crystal":8,"r_gold":4}},
 "fly_crane":{"n":"นกกระเรียน","coins":35000,"cost":{"r_star":5,"r_goldcarrot":8}},
 "fly_dragon":{"n":"มังกรหยก","coins":60000,"cost":{"r_star":8,"r_crystal":10,"r_gold":6}}
}'::jsonb $f$;
create or replace function public.farm_fly_buy(p_key text, p_way text) returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare e uuid := public.farm_me(); s jsonb := public.farm_fly_cat()->p_key; u text[]; k text; v jsonb; have int; nm text;
begin
  if s is null then raise exception 'ไม่มีอุปกรณ์ชิ้นนี้'; end if;
  insert into emp_avatar(employee_id) values (e) on conflict do nothing;
  select unlocked into u from emp_avatar where employee_id = e for update;
  if p_key = any(coalesce(u,'{}')) then raise exception 'มีอุปกรณ์ชิ้นนี้แล้ว'; end if;
  if s ? 'free' and exists (select 1 from jsonb_array_elements_text(s->'free') f where f = any(coalesce(u,'{}'))) then raise exception 'ใช้ได้อยู่แล้ว ไม่ต้องซื้อ'; end if;
  if p_way = 'coin' then
    perform public.farm_spend(e, (s->>'coins')::int, 'ซื้ออุปกรณ์บิน ' || (s->>'n'));
  elsif p_way = 'item' then
    for k, v in select * from jsonb_each(s->'cost') loop
      select qty into have from farm_items where employee_id = e and item = k for update;
      if coalesce(have,0) < (v#>>'{}')::int then
        nm := coalesce(public.farm_cat()->'products'->k->>'n', k);
        raise exception 'ของหายากยังไม่พอ — ต้องใช้ % อีก % ชิ้น', nm, (v#>>'{}')::int - coalesce(have,0); end if;
    end loop;
    for k, v in select * from jsonb_each(s->'cost') loop
      update farm_items set qty = qty - (v#>>'{}')::int where employee_id = e and item = k; end loop;
  else raise exception 'เลือกวิธีจ่ายไม่ถูกต้อง'; end if;
  update emp_avatar set unlocked = array_append(coalesce(unlocked,'{}'), p_key), updated_at = now() where employee_id = e;
  return public.avatar_me() || jsonb_build_object('coins', public.farm_coins(e));
end $f$;
revoke all on function public.farm_fly_cat(), public.farm_fly_buy(text,text) from public, anon;
grant execute on function public.farm_fly_cat(), public.farm_fly_buy(text,text) to authenticated;
