-- 84: ปลาทอง + นางเงือก ออกได้ทุกวัน เบ็ดทุกระดับ + การันตี · นางเงือกขาย 10,000 (ใช้แล้ว 2026-12-27)
create or replace function public.fish_need(p_kind text, p_rod int) returns int language sql immutable set search_path to 'public' as $f$
  select case when p_kind = 'mermaid' then 80 - 10 * (least(greatest(p_rod, 1), 6) - 1) else 40 - 5 * (least(greatest(p_rod, 1), 6) - 1) end $f$;
create or replace function public.fish_casts_today(p_emp uuid) returns int language sql stable security definer set search_path to 'public' as $f$
  select count(*)::int from fish_catches where employee_id = p_emp and created_at >= (public.farm_today()::timestamp at time zone 'Asia/Bangkok') $f$;
revoke all on function public.fish_casts_today(uuid) from public, anon, authenticated;
-- นางเงือก: รอบใหม่ทุกวัน (คอลัมน์ week เก็บวันที่ของรอบ)
create or replace function public.fish_mweek() returns date language sql stable as $f$ select public.farm_today() $f$;
do $do$
declare d text; o text;
  procedure_missing text := 'ไม่พบข้อความที่จะแก้: ';
begin
  d := pg_get_functiondef('public.farm_cat'::regproc);
  if position('"fish_gold_chance": 0.004' in d) = 0 or position('"fish_mermaid_chance": 0.004' in d) = 0 or position('เบ็ดเดียวที่ตกนางเงือกได้' in d) = 0 then raise exception '%cat', procedure_missing; end if;
  d := replace(replace(replace(d, '"fish_gold_chance": 0.004', '"fish_gold_chance": 0.02'), '"fish_mermaid_chance": 0.004', '"fish_mermaid_chance": 0.006'), 'เบ็ดเดียวที่ตกนางเงือกได้', 'ตกปลาทองและนางเงือกง่ายที่สุด'); d := replace(d, '"sell": 40000', '"sell": 10000');
  execute d;

  d := pg_get_functiondef('public.fish_cast'::regproc);
  o := d; d := replace(d, 'blessed boolean := false;', 'blessed boolean := false; ct int; lk numeric;'); if o = d then raise exception '%1', procedure_missing; end if;
  o := d; d := replace(d, '  -- นางเงือก: เฉพาะเบ็ดเทพ (ระดับ 6) · ทั้งบริษัทสัปดาห์ละ 1 ตัว', '  -- นางเงือก: เบ็ดทุกระดับ เบ็ดดีง่ายกว่า · ทั้งบริษัทวันละ 1 ตัว · ครบจำนวนครั้งของวันแล้วออกแน่'||chr(10)||'  ct := public.fish_casts_today(e) + 1; lk := greatest(luck, 1);'); if o = d then raise exception '%2', procedure_missing; end if;
  o := d; d := replace(d, $a$0.004) * coalesce((b->>'gm')::numeric, 1) * luck;$a$, $a$0.006) * coalesce((b->>'gm')::numeric, 1) * (1 + 0.4 * (p.rod - 1)) * lk;$a$); if o = d then raise exception '%3', procedure_missing; end if;
  o := d; d := replace(d, 'if p.rod >= 6 and not exists (select 1 from fish_mermaid where week = public.fish_mweek()) and random() < mch then', $a$if not exists (select 1 from fish_mermaid where week = public.fish_mweek()) and (random() < mch or ct >= public.fish_need('mermaid', p.rod)) then$a$); if o = d then raise exception '%4', procedure_missing; end if;
  o := d; d := replace(d, '0.0025) * coalesce((b->>''gm'')::numeric, 1) * (1 + 0.08 * (p.rod - 1)) * luck;', '0.02) * coalesce((b->>''gm'')::numeric, 1) * (1 + 0.25 * (p.rod - 1)) * lk;'); if o = d then raise exception '%5', procedure_missing; end if;
  o := d; d := replace(d, 'where day = public.farm_today()) and random() < gch then', $a$where day = public.farm_today()) and (random() < gch or ct >= public.fish_need('gold', p.rod)) then$a$); if o = d then raise exception '%6', procedure_missing; end if;
  o := d; d := replace(d, $a$'zone', (c->'rods'->(p.rod::text)->>'zone')::numeric,$a$, $a$'zone', (c->'rods'->(p.rod::text)->>'zone')::numeric + case when k in ('f_goldday', 'f_mermaid') then 0.10 else 0 end, 'casts', ct,$a$); if o = d then raise exception '%7', procedure_missing; end if;
  execute d;

  d := pg_get_functiondef('public.fish_info'::regproc);
  o := d; d := replace(d, $a$'gold', public.fish_gold_status(),$a$, $a$'gold', public.fish_gold_status(), 'pity', jsonb_build_object('casts', public.fish_casts_today(e), 'gold', public.fish_need('gold', p.rod), 'mermaid', public.fish_need('mermaid', p.rod)),$a$); if o = d then raise exception '%8', procedure_missing; end if;
  execute d;

  d := pg_get_functiondef('public.fish_mermaid_announce'::regproc);
  o := d; d := replace(replace(replace(d, 'นางเงือกมีสัปดาห์ละ 1 ตัวทั้งบริษัท · สัปดาห์หน้ามาลุ้นใหม่ด้วยเบ็ดเทพ ⚡', 'นางเงือกมีวันละ 1 ตัวทั้งบริษัท · พรุ่งนี้มาลุ้นใหม่'), 'ทั้งบริษัทมีสัปดาห์ละ 1 ตัวเท่านั้น', 'ทั้งบริษัทมีวันละ 1 ตัว'), 'interval ''2 days''', 'interval ''12 hours'''); if o = d then raise exception '%9', procedure_missing; end if;
  execute d;
end $do$;
