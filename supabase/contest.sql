-- Azure Horizon 주간 낚시 대회 (Supabase)
-- 사용법: ranking.sql을 먼저 실행한 다음, SQL Editor > New query 에 이 파일 내용을 모두 붙여 넣고 Run 을 누르세요.
-- 여러 번 실행해도 기록은 지워지지 않습니다. 실행하기 전까지 게임에는 "대회 서버를 준비하고 있습니다"라고 나옵니다.
-- 물고기의 크기는 도전할 때 서버가 정하고, 게임은 잡았는지만 알립니다.

create table if not exists public.cup_players (
  week date not null, uid uuid not null, nick text not null, title text not null default '', cm numeric(9,1), at timestamptz, tries int not null default 0, primary key (week, uid));
create index if not exists cup_players_order on public.cup_players (week, cm desc nulls last, at);
create table if not exists public.cup_tries (
  id uuid primary key default gen_random_uuid(), week date not null, day date not null, uid uuid not null, cm numeric(9,1) not null, at timestamptz not null default clock_timestamp(), win boolean);
create index if not exists cup_tries_who on public.cup_tries (uid, day);
alter table public.cup_players enable row level security;
alter table public.cup_tries enable row level security;
revoke all on public.cup_players, public.cup_tries from anon, authenticated;

-- 한국 시각 새벽 5시에 날이 바뀌고, 월요일 새벽 5시에 새 대회가 열림
create or replace function public.cup_day() returns date language sql volatile set search_path = '' as $$ select ((clock_timestamp() at time zone 'Asia/Seoul') - interval '5 hours')::date $$;
create or replace function public.cup_week(d date) returns date language sql immutable set search_path = '' as $$ select d - (extract(isodow from d)::int - 1) $$;
create or replace function public.cup_ends(w date) returns bigint language sql stable set search_path = '' as $$ select (extract(epoch from ((w + 7) + time '05:00') at time zone 'Asia/Seoul') * 1000)::bigint $$;
-- 대상 어종: 20주마다 한 바퀴 (참다랑어, 비단잉어, 백상아리, 철갑상어, 엘라스모사우루스, 돌문어, 카리브디스, 가물치, 돗돔, 범고래, 푸른바다거북, 덩클레오스테우스, 황다랑어, 악어거북, 아스피도켈론, 연어, 대왕오징어, 잉어, 모사사우루스, 크라켄)
create or replace function public.cup_fish(w date) returns text language sql immutable set search_path = '' as $$
  select 'fish_' || (array[43,10,53,21,63,31,72,18,51,52,32,61,40,20,71,19,49,9,64,76])[1 + (((w - date '2026-12-28') / 7) % 20 + 20) % 20] $$;
-- 순위 보상 (진주). 게임의 CUP.prize와 같은 값
create or replace function public.cup_prize(p_place bigint, p_total bigint, p_tries int) returns int language sql immutable set search_path = '' as $$
  select case when p_place <= 3 then 20 when p_place <= ceil(p_total * 0.1) then 15 when p_place <= ceil(p_total * 0.5) then 10 when p_tries >= 5 then 5 else 0 end $$;

-- 한 주의 순위: 참가자 수, 내 순위, 상위 10명
create or replace function public.cup_board(p_uid uuid, w date) returns jsonb language sql stable security definer set search_path = '' as $$
  with me as (select p.cm, p.at, p.tries from public.cup_players p where p.week = w and p.uid = p_uid)
  select jsonb_build_object('fish', public.cup_fish(w), 'total', (select count(*) from public.cup_players p where p.week = w and p.cm is not null),
    'tries', coalesce((select tries from me), 0),
    'me', (select jsonb_build_object('cm', m.cm, 'place', 1 + (select count(*) from public.cup_players p where p.week = w and (p.cm > m.cm or (p.cm = m.cm and p.at < m.at)))) from me m where m.cm is not null),
    'top', coalesce((select jsonb_agg(jsonb_build_object('place', t.n, 'nick', t.nick, 'title', t.title, 'cm', t.cm, 'me', t.uid = p_uid) order by t.n) from (
      select row_number() over (order by p.cm desc, p.at) as n, p.nick, p.title, p.cm, p.uid from public.cup_players p where p.week = w and p.cm is not null order by p.cm desc, p.at limit 10) t), '[]'::jsonb));
$$;

-- 이번 주 대회와 지난주 결과
create or replace function public.cup_info(p_uid uuid) returns json language plpgsql volatile security definer set search_path = '' as $$
declare v_day date := public.cup_day(); w date := public.cup_week(v_day); b jsonb := public.cup_board(p_uid, w); l jsonb := public.cup_board(p_uid, w - 7);
begin
  b := b || jsonb_build_object('week', w, 'ends', public.cup_ends(w), 'now', (extract(epoch from clock_timestamp()) * 1000)::bigint,
    'left', greatest(0, 3 - (select count(*) from public.cup_tries t where t.uid = p_uid and t.day = v_day)));
  if (l->>'tries')::int > 0 then
    b := b || jsonb_build_object('last', jsonb_build_object('week', w - 7, 'fish', l->'fish', 'total', l->'total', 'me', l->'me',
      'pearl', public.cup_prize(coalesce((l->'me'->>'place')::bigint, 1000000000), (l->>'total')::bigint, (l->>'tries')::int)));
  end if;
  return b::json;
end $$;

-- 도전 시작: 하루 3번. 크기는 여기서 정해짐
create or replace function public.cup_start(p_uid uuid, p_nick text, p_title text default '') returns json language plpgsql volatile security definer set search_path = '' as $$
declare
  v_day date := public.cup_day(); w date := public.cup_week(v_day); v_fish text := public.cup_fish(w); v_nick text := left(btrim(regexp_replace(coalesce(p_nick, ''), '[[:cntrl:]<>]', '', 'g')), 10);
  f public.rank_fish; r numeric := random() * 100; k numeric; v_cm numeric; v_id uuid; v_left int;
begin
  if p_uid is null then return json_build_object('error', 'bad'); end if;
  select * into f from public.rank_fish where id = v_fish; if not found then return json_build_object('error', 'fish'); end if;
  insert into public.cup_players as p (week, uid, nick, title) values (w, p_uid, coalesce(nullif(v_nick, ''), '선장'), case when p_title ~ '^[a-z0-9]{0,12}$' then p_title else '' end)
    on conflict (week, uid) do update set nick = excluded.nick, title = excluded.title;
  perform 1 from public.cup_players where week = w and uid = p_uid for update; -- 동시에 여러 번 시작하는 것 막기
  v_left := 3 - (select count(*) from public.cup_tries t where t.uid = p_uid and t.day = v_day);
  if v_left <= 0 then return json_build_object('error', 'limit'); end if;
  -- 크기 등급 C, B, A, S, SS, SSS의 확률과 범위
  k := case when r < 25 then random() * 0.30 when r < 53 then 0.30 + random() * 0.25 when r < 77 then 0.55 + random() * 0.20 when r < 91 then 0.75 + random() * 0.13 when r < 97.5 then 0.88 + random() * 0.08 else 0.96 + random() * 0.04 end;
  v_cm := round(f.min_cm + (f.max_cm - f.min_cm) * k, 1);
  insert into public.cup_tries (week, day, uid, cm) values (w, v_day, p_uid, v_cm) returning id into v_id;
  update public.cup_players set tries = tries + 1 where week = w and uid = p_uid;
  delete from public.cup_tries where uid = p_uid and day < v_day - 14;
  return json_build_object('id', v_id, 'fish', v_fish, 'cm', v_cm, 'left', v_left - 1);
end $$;

-- 도전 끝: 잡았으면 그 크기를 기록. 너무 빠르거나(5초) 너무 늦은(20분) 결과는 받지 않음
create or replace function public.cup_finish(p_uid uuid, p_id uuid, p_win boolean) returns json language plpgsql volatile security definer set search_path = '' as $$
declare t public.cup_tries; v_now timestamptz := clock_timestamp(); v_win boolean;
begin
  select * into t from public.cup_tries where id = p_id and uid = p_uid for update;
  if not found or t.win is not null then return json_build_object('error', 'bad'); end if;
  v_win := coalesce(p_win, false) and v_now between t.at + interval '5 seconds' and t.at + interval '20 minutes';
  update public.cup_tries set win = v_win where id = p_id;
  if v_win then
    update public.cup_players p set at = case when p.cm is null or p.cm < t.cm then v_now else p.at end, cm = greatest(coalesce(p.cm, 0), t.cm) where p.week = t.week and p.uid = p_uid;
  end if;
  return (public.cup_info(p_uid)::jsonb || jsonb_build_object('win', v_win, 'cm', t.cm))::json;
end $$;

revoke execute on function public.cup_day(), public.cup_week(date), public.cup_ends(date), public.cup_fish(date), public.cup_prize(bigint, bigint, int), public.cup_board(uuid, date), public.cup_info(uuid), public.cup_start(uuid, text, text), public.cup_finish(uuid, uuid, boolean) from public, anon, authenticated;
grant execute on function public.cup_info(uuid), public.cup_start(uuid, text, text), public.cup_finish(uuid, uuid, boolean) to anon, authenticated;

-- 관리: 이상한 기록 지우기 (닉네임을 바꿔서 실행)
--   delete from public.cup_players where nick = '지울닉네임' and week = public.cup_week(public.cup_day());
