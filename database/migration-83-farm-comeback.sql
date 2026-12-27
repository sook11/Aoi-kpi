-- 505: ดึงคนกลับมาเล่นฟาร์ม — เก็บด่วน / ของขวัญต้อนรับกลับ + ภารกิจ 7 วัน / แจ้งเตือนพนักงานวันละครั้ง
create table if not exists public.farm_comeback (
  employee_id uuid primary key references public.employees(id) on delete cascade,
  gift_at timestamptz, gift_pet text,
  day_n int not null default 0 check (day_n between 0 and 7), last_claim date, final_pet text,
  last_play date, push_on boolean not null default true, last_push date, pushes int not null default 0);
alter table public.farm_comeback enable row level security;
revoke all on public.farm_comeback from anon, authenticated;

insert into app_settings(key, value) values ('farm_event', '{"on": false, "nudge": false, "end": "2027-01-31"}'::jsonb) on conflict (key) do nothing;

create or replace function public.farm_event_on() returns boolean language sql stable security definer set search_path to 'public' as $$
  select coalesce((select (value->>'on')::boolean and public.farm_today() <= (value->>'end')::date from app_settings where key = 'farm_event'), false) $$;

-- จำวันที่เล่นล่าสุด (ปลูก/เก็บ/ตกปลา ด้วยตัวเอง) — พลาดก็ไม่ทำให้การเล่นล้ม
create or replace function public.farm_played() returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if new.employee_id = public.game_me_id() then
    insert into farm_comeback as f (employee_id, last_play) values (new.employee_id, public.farm_today())
      on conflict (employee_id) do update set last_play = excluded.last_play, pushes = 0 where f.last_play is distinct from excluded.last_play;
  end if;
  return null;
exception when others then raise warning 'farm_played: %', sqlerrm; return null;
end $$;
drop trigger if exists farm_played_plots on public.farm_plots;
create trigger farm_played_plots after insert or update of crop on public.farm_plots for each row execute function public.farm_played();
drop trigger if exists farm_played_fish on public.fish_catches;
create trigger farm_played_fish after insert on public.fish_catches for each row execute function public.farm_played();

create or replace function public.farm_quick() returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare e uuid := public.game_me_id(); c farm_comeback; ev jsonb; td date := public.farm_today();
begin
  if e is null then return null; end if;
  select * into c from farm_comeback where employee_id = e;
  if public.farm_event_on() then
    select jsonb_build_object('end', value->>'end') into ev from app_settings where key = 'farm_event';
    ev := ev || jsonb_build_object('gift', c.gift_at is null, 'day', coalesce(c.day_n, 0), 'today', coalesce(c.last_claim = td, false),
      'played', coalesce(c.last_play = td, false), 'coins', '[200,300,400,500,600,800,0]'::jsonb);
  end if;
  return jsonb_build_object(
    'ripe', (select count(*) from farm_plots where employee_id = e and crop is not null and ready_at <= now()),
    'crops', (select coalesce(jsonb_object_agg(crop, n), '{}') from (select crop, count(*) n from farm_plots where employee_id = e and crop is not null and ready_at <= now() group by 1) x),
    'animals', (select count(*) from farm_animals where employee_id = e and ready_at <= now()),
    'farm', exists (select 1 from farm_profile where employee_id = e), 'push', coalesce(c.push_on, true), 'event', ev);
end $$;

create or replace function public.farm_quick_collect(p_replant boolean default false) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare e uuid := public.farm_me(); L jsonb; x record; i int; h int := 0; a int := 0; pl int := 0; left_n int; full_b boolean := false; m0 int; m1 int; why text;
begin
  perform public.farm_gate();
  select coalesce(jsonb_agg(jsonb_build_object('s', slot, 'c', crop) order by slot), '[]') into L from farm_plots where employee_id = e and crop is not null and ready_at <= now();
  m0 := public.farm_coins(e);
  for i in 1..4 loop
    begin h := h + public.farm_harvest(null); exception when raise_exception then full_b := true; end;
    if p_replant then
      for x in select (v->>'s')::int s, v->>'c' c from jsonb_array_elements(L) v join farm_plots p on p.employee_id = e and p.slot = (v->>'s')::int and p.crop is null loop
        begin perform public.farm_plant(x.s, x.c); pl := pl + 1; L := (select coalesce(jsonb_agg(v), '[]') from jsonb_array_elements(L) v where (v->>'s')::int <> x.s);
        exception when raise_exception then why := sqlerrm; end;
      end loop;
    end if;
    select count(*) into left_n from farm_plots where employee_id = e and crop is not null and ready_at <= now();
    exit when left_n = 0 or not p_replant;
  end loop;
  begin a := public.farm_collect(null); exception when raise_exception then full_b := true; end;
  select count(*) into left_n from farm_plots where employee_id = e and crop is not null and ready_at <= now();
  m1 := public.farm_coins(e);
  return jsonb_build_object('got', h, 'animals', a, 'planted', pl, 'left', left_n, 'full', left_n > 0 or (full_b and h + a = 0), 'spent', greatest(m0 - m1, 0), 'why', why);
end $$;

create or replace function public.farm_pet_give(p_emp uuid, p_pet text, p_note text) returns void language plpgsql security definer set search_path to 'public' as $$
begin
  insert into farm_decor (employee_id, item, stored) values (p_emp, p_pet, public.farm_decor_used(p_emp) >= public.farm_decor_cap(p_emp));
end $$;

create or replace function public.farm_event_gift(p_pet text) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare e uuid := public.farm_me(); c farm_comeback;
begin
  if not public.farm_event_on() then raise exception 'กิจกรรมนี้ปิดแล้ว'; end if;
  if p_pet is null or p_pet not in ('dog','cat','bunny','guinea','pet_chick') then raise exception 'เลือกสัตว์เลี้ยงก่อน'; end if;
  insert into farm_comeback (employee_id) values (e) on conflict do nothing;
  select * into c from farm_comeback where employee_id = e for update;
  if c.gift_at is not null then raise exception 'รับของขวัญไปแล้ว'; end if;
  update farm_comeback set gift_at = now(), gift_pet = p_pet where employee_id = e;
  insert into farm_ledger (employee_id, delta, reason) values (e, 500, 'ของขวัญปีใหม่ ชวนกลับฟาร์ม');
  perform public.farm_pet_give(e, p_pet, '');
  return jsonb_build_object('pet', p_pet, 'coins', 500);
end $$;

create or replace function public.farm_event_day(p_pet text default null) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare e uuid := public.farm_me(); c farm_comeback; td date := public.farm_today(); n int; coins int; xp int;
begin
  if not public.farm_event_on() then raise exception 'กิจกรรมนี้ปิดแล้ว'; end if;
  select * into c from farm_comeback where employee_id = e for update;
  if not found or c.last_play is distinct from td then raise exception 'ปลูก เก็บผัก หรือตกปลาวันนี้ก่อน 1 ครั้ง'; end if;
  if c.last_claim = td then raise exception 'วันนี้รับไปแล้ว พรุ่งนี้มาใหม่นะ'; end if;
  if c.day_n >= 7 then raise exception 'รับครบ 7 วันแล้ว'; end if;
  n := c.day_n + 1;
  if n = 7 and (p_pet is null or p_pet not in ('husky','alpaca','whorse')) then raise exception 'เลือกสัตว์เลี้ยงรางวัลใหญ่ก่อน'; end if;
  coins := (array[200,300,400,500,600,800,0])[n]; xp := (array[20,20,30,30,40,60,100])[n];
  update farm_comeback set day_n = n, last_claim = td, final_pet = case when n = 7 then p_pet end where employee_id = e;
  if coins > 0 then insert into farm_ledger (employee_id, delta, reason) values (e, coins, 'ภารกิจกลับฟาร์ม วันที่ ' || n); end if;
  perform public.farm_add_xp(e, xp);
  if n = 7 then perform public.farm_pet_give(e, p_pet, ''); end if;
  return jsonb_build_object('day', n, 'coins', coins, 'xp', xp, 'pet', case when n = 7 then p_pet end);
end $$;

create or replace function public.farm_push_set(p_on boolean) returns void language plpgsql security definer set search_path to 'public' as $$
declare e uuid := public.game_me_id();
begin
  if e is null then raise exception 'ต้องเป็นพนักงานในระบบ'; end if;
  insert into farm_comeback (employee_id, push_on) values (e, coalesce(p_on, true)) on conflict (employee_id) do update set push_on = excluded.push_on;
end $$;

-- แจ้งเตือนพนักงาน: กะที่ทำงานกลางวันส่ง 20:xx (เลิกงานแล้ว) · คนอื่นส่ง 17:xx · วันละไม่เกิน 1 ครั้ง · ส่ง 5 ครั้งแล้วยังไม่กลับมาเล่น = หยุดส่ง
create or replace function public.farm_nudge(p_dry boolean default false) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare r record; td date := public.farm_today(); hr int := extract(hour from now() at time zone 'Asia/Bangkok')::int; cfg jsonb; ds text; crops int; anim int; t text; b text; n int := 0; out jsonb := '[]';
begin
  select value into cfg from app_settings where key = 'farm_event';
  if not p_dry and (not coalesce((cfg->>'nudge')::boolean, false) or hr not in (17, 20)) then return '{"n":0}'; end if;
  ds := public.farm_rot_day(td);
  for r in select e.id, e.shift, c.gift_at, c.day_n, c.last_claim, coalesce(c.pushes, 0) pushes from employees e left join farm_comeback c on c.employee_id = e.id
     where e.active and not coalesce(e.is_guest, false) and e.role <> 'admin' and coalesce(c.push_on, true) and coalesce(c.pushes, 0) < 5
       and (c.last_push is null or c.last_push < td) and (c.last_play is null or c.last_play < td)
       and exists (select 1 from push_subscriptions s where s.employee_id = e.id)
       and exists (select 1 from farm_profile p where p.employee_id = e.id) loop
    if not p_dry and (coalesce(r.shift, 'D') = 'D' or r.shift = ds) <> (hr = 20) then continue; end if;
    select count(*) into crops from farm_plots where employee_id = r.id and crop is not null and ready_at <= now();
    select count(*) into anim from farm_animals where employee_id = r.id and ready_at <= now();
    t := null;
    if public.farm_event_on() and r.gift_at is null then t := '🎁 เลือกสัตว์เลี้ยงฟรี 1 ตัว'; b := 'ของขวัญปีใหม่จาก AOI Farm' || case when crops > 0 then ' · มีผักสุกรอเก็บ ' || crops || ' แปลง' else '' end;
    elsif crops > 0 then t := '🌾 ผักสุกแล้ว ' || crops || ' แปลง'; b := 'กดเก็บทีเดียวหมด ใช้เวลาไม่ถึง 10 วินาที' || case when public.farm_event_on() and coalesce(r.day_n, 0) < 7 then ' · รับรางวัลวันที่ ' || coalesce(r.day_n, 0) + 1 else '' end;
    elsif anim > 0 then t := '🐔 สัตว์มีผลผลิตรอ ' || anim || ' ตัว'; b := 'แวะเก็บไข่ นม และขนกันหน่อย'; end if;
    if t is null then continue; end if;
    n := n + 1;
    if p_dry then out := out || jsonb_build_object('t', t, 'b', b, 'shift', r.shift); continue; end if;
    insert into notify_direct (employee_id, title, body, url, tag) values (r.id, t, b, './#farm', 'farm-nudge');
    insert into farm_comeback as f (employee_id, last_push, pushes) values (r.id, td, 1) on conflict (employee_id) do update set last_push = td, pushes = f.pushes + 1;
  end loop;
  return jsonb_build_object('n', n, 'list', out);
end $$;

revoke all on function public.farm_event_on(), public.farm_played(), public.farm_quick(), public.farm_quick_collect(boolean), public.farm_pet_give(uuid,text,text), public.farm_event_gift(text), public.farm_event_day(text), public.farm_push_set(boolean), public.farm_nudge(boolean) from public, anon, authenticated;
grant execute on function public.farm_quick(), public.farm_quick_collect(boolean), public.farm_event_gift(text), public.farm_event_day(text), public.farm_push_set(boolean) to authenticated;

-- ยุ้งเต็ม: ขายผักสุก/ผลผลิตสัตว์ที่เหลือครึ่งราคา แล้วปลูกซ้ำ
create or replace function public.farm_quick_sell(p_replant boolean default false) returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare e uuid := public.farm_me(); cat jsonb := public.farm_cat(); y int := coalesce((cat->>'crop_yield')::int, 2); L jsonb; coins int; cx int; ac int; ax int; x record; n int; an int; pl int := 0; why text; m0 int; m1 int;
begin
  perform public.farm_gate();
  select coalesce(jsonb_agg(jsonb_build_object('s', slot, 'c', crop) order by slot), '[]'), count(*), coalesce(sum(y * (public.farm_item_price(crop) / 2)), 0), coalesce(sum((cat->'crops'->crop->>'xp')::int), 0)
    into L, n, coins, cx from farm_plots where employee_id = e and crop is not null and ready_at <= now();
  select count(*), coalesce(sum(public.farm_item_price(cat->'animals'->animal->>'prod') / 2), 0), coalesce(sum((cat->'animals'->animal->>'xp')::int), 0)
    into an, ac, ax from farm_animals where employee_id = e and ready_at <= now();
  if n + an = 0 then return jsonb_build_object('sold', 0, 'animals', 0, 'coins', 0, 'planted', 0, 'spent', 0); end if;
  update farm_plots set crop = null, ready_at = null where employee_id = e and crop is not null and ready_at <= now();
  update farm_animals set ready_at = null where employee_id = e and ready_at <= now();
  if coins + ac > 0 then insert into farm_ledger (employee_id, delta, reason) values (e, coins + ac, 'ขายผลผลิตล้นยุ้ง (ครึ่งราคา)'); end if;
  if cx + ax > 0 then perform public.farm_add_xp(e, cx + ax); end if;
  m0 := public.farm_coins(e);
  if p_replant then
    for x in select (v->>'s')::int s, v->>'c' c from jsonb_array_elements(L) v loop
      begin perform public.farm_plant(x.s, x.c); pl := pl + 1; exception when raise_exception then why := sqlerrm; end;
    end loop;
  end if;
  m1 := public.farm_coins(e);
  return jsonb_build_object('sold', n, 'animals', an, 'coins', coins + ac, 'planted', pl, 'spent', greatest(m0 - m1, 0), 'why', why);
end $$;
revoke all on function public.farm_quick_sell(boolean) from public, anon, authenticated;
grant execute on function public.farm_quick_sell(boolean) to authenticated;

-- เปิดใช้งาน 27 ธ.ค. 2569
-- update app_settings set value = value || '{"on":true,"nudge":true}' where key='farm_event';
-- select cron.schedule('aoi-farm-nudge', '5 10,13 * * *', 'select public.farm_nudge()');  -- 17:05 และ 20:05 เวลาไทย
