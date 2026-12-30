-- 89: นักผจญภัยในฟาร์ม (อาชีพ สกิล เลเวล ด่าน รดน้ำ ไล่สัตว์กินผัก)
create table if not exists public.farm_hero (
  employee_id uuid primary key,
  cls text check (cls in ('sword','bow','mage','druid')),
  xp int not null default 0, stage int not null default 0,
  skills jsonb not null default '{}'::jsonb,
  last_stage timestamptz, day date, day_coins int not null default 0, day_drops int not null default 0,
  updated_at timestamptz not null default now());
alter table public.farm_hero enable row level security;
revoke all on public.farm_hero from anon, authenticated;
alter table public.farm_plots add column if not exists watered_for timestamptz;

create or replace function public.farm_hero_lv(p_xp int) returns int language sql immutable set search_path to 'public' as $$
  select least(60, floor((1 + sqrt(1 + 4 * greatest(coalesce(p_xp,0), 0) / 25.0)) / 2)::int) $$;

create or replace function public.farm_hero_get() returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare e uuid := public.farm_me(); h farm_hero;
begin
  insert into farm_hero(employee_id) values (e) on conflict do nothing;
  select * into h from farm_hero where employee_id = e;
  return jsonb_build_object('cls', h.cls, 'xp', h.xp, 'stage', h.stage, 'skills', h.skills,
    'water', coalesce((select jsonb_object_agg(slot, ready_at) from farm_plots where employee_id = e and crop is not null and watered_for = ready_at), '{}'::jsonb));
end $$;

create or replace function public.farm_hero_class(p_cls text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare e uuid := public.farm_me();
begin
  if p_cls is null or p_cls not in ('sword','bow','mage','druid') then raise exception 'ไม่มีอาชีพนี้'; end if;
  insert into farm_hero(employee_id) values (e) on conflict do nothing;
  update farm_hero set cls = p_cls, skills = case when skills ? p_cls then skills else skills || jsonb_build_object(p_cls, '[1,0,0,0]'::jsonb) end, updated_at = now() where employee_id = e;
  return public.farm_hero_get();
end $$;

create or replace function public.farm_hero_skill(p_i int) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare e uuid := public.farm_me(); h farm_hero; k jsonb; used int; need int[] := array[1,3,6,10]; lv int;
begin
  if p_i is null or p_i not between 0 and 3 then raise exception 'ไม่มีสกิลนี้'; end if;
  select * into h from farm_hero where employee_id = e for update;
  if h.cls is null then raise exception 'เลือกอาชีพก่อน'; end if;
  k := h.skills->h.cls; lv := public.farm_hero_lv(h.xp);
  select sum(v::int) into used from jsonb_array_elements_text(k) v;
  if lv < need[p_i + 1] then raise exception 'ปลดล็อกเลเวล %', need[p_i + 1]; end if;
  if (k->>p_i)::int >= 5 then raise exception 'สกิลเต็มขั้นแล้ว'; end if;
  if used >= lv then raise exception 'แต้มสกิลไม่พอ — ผ่านด่านเพื่อเก็บเลเวล'; end if;
  update farm_hero set skills = jsonb_set(skills, array[h.cls, p_i::text], to_jsonb((k->>p_i)::int + 1)), updated_at = now() where employee_id = e;
  return public.farm_hero_get();
end $$;

/* รางวัลคิดที่เซิร์ฟเวอร์ทั้งหมด: ผ่านทีละด่าน ห่างกันอย่างน้อย 12 วิ เหรียญรวมไม่เกิน 1,000/วัน ของหายากจากบอสไม่เกิน 3/วัน */
create or replace function public.farm_hero_stage(p_stage int) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare e uuid := public.farm_me(); h farm_hero; g int; c int; td date := public.farm_today(); dr text; boss boolean;
begin
  select * into h from farm_hero where employee_id = e for update;
  if h.cls is null then raise exception 'เลือกอาชีพก่อน'; end if;
  if p_stage is null or p_stage < 1 or p_stage > h.stage + 1 then raise exception 'ยังไม่ถึงด่านนี้'; end if;
  if h.last_stage is not null and h.last_stage > now() - interval '12 seconds' then raise exception 'เร็วเกินไป ลองใหม่อีกครั้ง'; end if;
  if h.day is distinct from td then h.day := td; h.day_coins := 0; h.day_drops := 0; end if;
  boss := p_stage % 5 = 0;
  g := (5 + least(11, p_stage)) * (3 + least(40, p_stage)) + case when boss then 40 + 4 * least(40, p_stage) else 0 end;
  c := least(1000 - h.day_coins, 10 + 2 * least(25, p_stage) + case when boss then 60 else 0 end); c := greatest(0, c);
  if boss and h.day_drops < 3 then
    dr := (array['r_dew','r_seed','r_firefly','r_star','r_crystal','r_gold'])[1 + floor(random() * 6)::int];
    perform public.farm_add_item(e, dr, 1); h.day_drops := h.day_drops + 1;
  end if;
  if c > 0 then insert into farm_ledger (employee_id, delta, reason) values (e, c, 'ปกป้องฟาร์ม ด่าน ' || p_stage); end if;
  update farm_hero set xp = xp + g, stage = greatest(stage, p_stage), last_stage = now(), day = h.day, day_coins = h.day_coins + c, day_drops = h.day_drops, updated_at = now() where employee_id = e returning * into h;
  return jsonb_build_object('xp', h.xp, 'stage', h.stage, 'gain', g, 'coins', c, 'drop', dr);
end $$;

create or replace function public.farm_hero_water(p_slot int) returns timestamptz language plpgsql security definer set search_path to 'public' as $$
declare e uuid := public.farm_me(); x farm_plots; r timestamptz;
begin
  select * into x from farm_plots where employee_id = e and slot = p_slot and crop is not null for update;
  if not found then raise exception 'แปลงนี้ยังไม่ได้ปลูก'; end if;
  if x.ready_at <= now() then raise exception 'สุกแล้ว เก็บได้เลย'; end if;
  if x.watered_for = x.ready_at then raise exception 'รดน้ำแปลงนี้แล้ว'; end if;
  r := now() + (x.ready_at - now()) * 0.85;
  update farm_plots set ready_at = r, watered_for = r where employee_id = e and slot = p_slot;
  return r;
end $$;

/* ไล่สัตว์ป่าที่มากินผักด้วยอาวุธของตัวเอง ไม่ใช้ขวาน ได้เนื้อ 1 ชิ้น (ล่าด้วยขวานได้ 2) */
create or replace function public.farm_hero_hunt(p_id bigint) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare e uuid := public.farm_me(); w farm_wild; meat text; n int := 1;
begin
  if not exists (select 1 from farm_hero where employee_id = e and cls is not null) then raise exception 'เลือกอาชีพก่อน'; end if;
  select * into w from farm_wild where id = p_id and employee_id = e for update;
  if not found or w.state <> 'come' then raise exception 'สัตว์ตัวนี้หนีไปแล้ว'; end if;
  if w.spawn_at > now() or w.eat_at <= now() then raise exception 'ช้าไป! สัตว์กินผักแล้ววิ่งหนีเข้าป่า'; end if;
  meat := case when w.animal = 'deer' then 'm_venison' else 'm_mutton' end;
  update farm_wild set state = 'hunted' where id = w.id;
  if public.farm_barn_used(e) >= public.farm_barn_cap(e) then n := 0; else perform public.farm_add_item(e, meat, n); end if;
  perform public.farm_add_xp(e, 8);
  return jsonb_build_object('meat', meat, 'n', n);
end $$;
revoke all on function public.farm_hero_get(), public.farm_hero_class(text), public.farm_hero_skill(int), public.farm_hero_stage(int), public.farm_hero_water(int), public.farm_hero_hunt(bigint) from public, anon;
grant execute on function public.farm_hero_get(), public.farm_hero_class(text), public.farm_hero_skill(int), public.farm_hero_stage(int), public.farm_hero_water(int), public.farm_hero_hunt(bigint) to authenticated;
