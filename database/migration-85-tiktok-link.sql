-- 85: ติ่งต๊อง โพสต์ด้วยลิงก์ TikTok (media_type = tiktok, media_path = <uid>/tiktok/<เลขคลิป>)
alter table public.posts drop constraint posts_media_type_check;
alter table public.posts add constraint posts_media_type_check check (media_type = any (array['video','image','tiktok']));
alter table public.posts add constraint posts_tiktok_path_check check (media_type <> 'tiktok' or media_path ~ '^[0-9a-f-]{36}/tiktok/[0-9]{8,25}$');
create table if not exists public.tt_link_req (req bigint primary key, employee_id uuid not null references public.employees(id) on delete cascade, at timestamptz not null default now());
alter table public.tt_link_req enable row level security;
revoke all on public.tt_link_req from anon, authenticated;
create or replace function public.tt_link_start(p_url text) returns bigint language plpgsql security definer set search_path to 'public' as $f$
declare e uuid := public.my_employee_id(); u text := btrim(coalesce(p_url, '')); r bigint;
begin
  if e is null then raise exception 'ต้องเป็นพนักงานในระบบจึงโพสต์ได้'; end if;
  if length(u) > 300 or u !~ '^https://((www|m|vt|vm)\.)?tiktok\.com/[A-Za-z0-9@._/?=&%-]+$' then raise exception 'ใส่ลิงก์จาก TikTok เท่านั้น'; end if;
  delete from tt_link_req where at < now() - interval '1 hour';
  if (select count(*) from tt_link_req where employee_id = e and at > now() - interval '1 minute') >= 6 then raise exception 'ลองถี่เกินไป รอสักครู่'; end if;
  r := net.http_get(url := 'https://www.tiktok.com/oembed', params := jsonb_build_object('url', u), timeout_milliseconds := 8000);
  insert into tt_link_req (req, employee_id) values (r, e);
  return r;
end $f$;
create or replace function public.tt_link_result(p_req bigint) returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare e uuid := public.my_employee_id(); x record; j jsonb; id text;
begin
  if e is null or not exists (select 1 from tt_link_req where req = p_req and employee_id = e) then raise exception 'ไม่พบคำขอ'; end if;
  select status_code, content, timed_out, error_msg into x from net._http_response where net._http_response.id = p_req;
  if not found then return jsonb_build_object('wait', true); end if;
  if x.status_code is distinct from 200 then return jsonb_build_object('ok', false); end if;
  begin j := x.content::jsonb; exception when others then return jsonb_build_object('ok', false); end;
  id := coalesce(substring(j->>'html' from 'data-video-id="([0-9]{8,25})"'), substring(j->>'embed_product_id' from '^[0-9]{8,25}$'), substring(j->>'html' from '/(?:video|photo|player/v1)/([0-9]{8,25})'));
  if id is null then return jsonb_build_object('ok', false); end if;
  return jsonb_build_object('ok', true, 'id', id, 'title', left(coalesce(j->>'title', ''), 300), 'by', left(coalesce(j->>'author_name', ''), 80));
end $f$;
revoke all on function public.tt_link_start(text), public.tt_link_result(bigint) from public, anon;
grant execute on function public.tt_link_start(text), public.tt_link_result(bigint) to authenticated;
