-- Azure Horizon 서버 (Supabase). 이 파일 하나에 모두 들어 있습니다: 랭킹, 서버 저장, 쿠폰, 낚시 대회, 우체통, 관리자, 유저 분석
-- 사용법: Supabase 대시보드 > SQL Editor > New query 에 이 파일 내용을 모두 붙여 넣고 Run 을 누르세요. 맨 아래에 '설치 완료'가 나오면 끝입니다.
-- 여러 번 실행해도 기록은 지워지지 않습니다. 파일이 바뀌면 다시 한 번 실행하면 됩니다.
-- 깃허브는 누구나 볼 수 있으니 쿠폰 코드, 비밀번호, 비밀 키는 이 파일에 적지 마세요.

-- =====================================================================
-- 0. 지운 유저와 전체 초기화 (관리자 화면에서 씀. 함수는 6번에)
-- =====================================================================
-- 설정값. test: 테스트 기간, reset: {"era": 몇 번째 초기화, "at": 초기화한 시각, "n": 유저 수, "undo": 되돌릴 수 있는지}
create table if not exists public.game_config (key text primary key, val jsonb not null);
-- 지운 유저의 보관함. data에 그 유저의 모든 기록이 들어 있어 그대로 되돌릴 수 있음
create table if not exists public.game_trash (uid uuid primary key, no int not null, nick text not null, lv int not null default 1, era int not null default 0, at timestamptz not null default clock_timestamp(), data jsonb not null);
-- 마지막 전체 초기화 바로 전의 기록 (되돌리기용). 다시 초기화하면 새것으로 바뀜
create table if not exists public.game_before (uid uuid primary key, data jsonb not null);
-- 유저가 접속한 날 (새벽 5시에 바뀜). secs: 그날 접속해 있던 시간, lv: 그날의 마지막 레벨
create table if not exists public.game_visits (uid uuid not null, day date not null, secs int not null default 0, lv int not null default 1, at timestamptz not null default clock_timestamp(), primary key (uid, day));
alter table public.game_config enable row level security;
alter table public.game_trash enable row level security;
alter table public.game_before enable row level security;
alter table public.game_visits enable row level security;
revoke all on public.game_config, public.game_trash, public.game_before, public.game_visits from anon, authenticated;
create or replace function public.game_gone(p_uid uuid) returns boolean language sql stable security definer set search_path = '' as $$ select exists (select 1 from public.game_trash t where t.uid = p_uid) $$;
-- 몇 번째 초기화인지. 게임은 저장 데이터의 era가 이것과 다르면 서버의 기록을 다시 받아 감
create or replace function public.game_era() returns int language sql stable security definer set search_path = '' as $$ select coalesce((select (c.val->>'era')::int from public.game_config c where c.key = 'reset'), 0) $$;
revoke execute on function public.game_gone(uuid), public.game_era() from public, anon, authenticated;

-- =====================================================================
-- 1. 온라인 랭킹
-- =====================================================================
-- 어종별 크기 범위: 이 범위를 벗어난 기록은 받지 않음
create table if not exists public.rank_fish (id text primary key, name text not null, min_cm numeric not null, max_cm numeric not null);
-- 유저: uid는 브라우저마다 만들어지는 비밀 번호 같은 값이라 밖으로 내보내지 않음
create table if not exists public.rank_players (uid uuid primary key, nick text not null, last_at timestamptz not null default now(), day date not null default current_date, day_count int not null default 0);
-- 기록: 유저마다 어종별 최대 크기 하나만 보관
alter table public.rank_players add column if not exists title text not null default ''; -- 달고 있는 칭호 (게임의 TITLES id)
create table if not exists public.rank_records (
  fish text not null references public.rank_fish(id), uid uuid not null references public.rank_players(uid) on delete cascade,
  cm numeric(9,1) not null, rough smallint not null default 0, at timestamptz not null default clock_timestamp(), primary key (fish, uid));
create index if not exists rank_records_order on public.rank_records (fish, cm desc, at);
create index if not exists rank_records_uid on public.rank_records (uid);

-- 표를 직접 읽거나 고치는 것은 모두 막고, 아래 함수로만 쓰게 함
alter table public.rank_fish enable row level security;
alter table public.rank_players enable row level security;
alter table public.rank_records enable row level security;
revoke all on public.rank_fish, public.rank_players, public.rank_records from anon, authenticated;

-- 한 어종의 상위 10명과 내 순위
create or replace function public.rank_top(p_uid uuid, p_fish text) returns json
language sql stable security definer set search_path = '' as $$
  with mine as (select r.cm, r.at from public.rank_records r where r.fish = p_fish and r.uid = p_uid)
  select json_build_object(
    'total', (select count(*) from public.rank_records r where r.fish = p_fish),
    'me', (select json_build_object('cm', m.cm, 'place', 1 + (select count(*) from public.rank_records r where r.fish = p_fish and (r.cm > m.cm or (r.cm = m.cm and r.at < m.at)))) from mine m),
    'top', coalesce((select json_agg(json_build_object('place', t.n, 'nick', t.nick, 'title', t.title, 'cm', t.cm, 'me', t.uid = p_uid) order by t.n) from (
      select row_number() over (order by r.cm desc, r.at) as n, p.nick, p.title, r.cm, r.uid
      from public.rank_records r join public.rank_players p on p.uid = r.uid where r.fish = p_fish order by r.cm desc, r.at limit 10) t), '[]'::json));
$$;

-- 모든 어종의 1위와 내 순위
create or replace function public.rank_champions(p_uid uuid) returns json
language sql stable security definer set search_path = '' as $$
  select coalesce(json_agg(json_build_object('fish', f.id, 'nick', c.nick, 'title', c.title, 'cm', c.cm, 'champ', c.uid = p_uid, 'total', c.total, 'place', m.place)), '[]'::json)
  from public.rank_fish f
  join lateral (select p.nick, p.title, r.cm, r.uid, (select count(*) from public.rank_records x where x.fish = f.id) as total
    from public.rank_records r join public.rank_players p on p.uid = r.uid where r.fish = f.id order by r.cm desc, r.at limit 1) c on true
  left join lateral (select 1 + (select count(*) from public.rank_records x where x.fish = f.id and (x.cm > r.cm or (x.cm = r.cm and x.at < r.at))) as place
    from public.rank_records r where r.fish = f.id and r.uid = p_uid) m on true;
$$;

-- 기록 올리기. now: 이번에 잡은 크기의 순위 (다른 유저의 최고 기록과 비교)
create or replace function public.rank_submit(p_uid uuid, p_nick text, p_fish text, p_cm numeric, p_rough int default 0) returns json
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_nick text := left(btrim(regexp_replace(coalesce(p_nick, ''), '[[:cntrl:]<>]', '', 'g')), 10);
  v_cm numeric := round(p_cm, 1);
  v_player public.rank_players;
  v_now bigint;
begin
  if p_uid is null or p_cm is null then return json_build_object('error', 'bad'); end if;
  if public.game_gone(p_uid) then return json_build_object('error', 'gone'); end if;
  if not exists (select 1 from public.rank_fish f where f.id = p_fish and v_cm between f.min_cm - 0.1 and f.max_cm + 0.1) then return json_build_object('error', 'range'); end if;
  if v_nick = '' then v_nick := '선장'; end if;

  select * into v_player from public.rank_players where uid = p_uid for update;
  if found then
    if v_player.last_at > clock_timestamp() - interval '3 seconds' then return json_build_object('error', 'slow'); end if; -- 연속 등록 막기
    if v_player.day = current_date and v_player.day_count >= 2000 then return json_build_object('error', 'limit'); end if;
    update public.rank_players set nick = v_nick, last_at = clock_timestamp(), day = current_date,
      day_count = case when day = current_date then day_count + 1 else 1 end where uid = p_uid;
  else
    insert into public.rank_players (uid, nick, last_at, day_count) values (p_uid, v_nick, clock_timestamp(), 1) on conflict (uid) do nothing;
  end if;

  select 1 + count(*) into v_now from public.rank_records r where r.fish = p_fish and r.uid <> p_uid and r.cm >= v_cm;
  insert into public.rank_records as r (fish, uid, cm, rough) values (p_fish, p_uid, v_cm, greatest(0, least(2, coalesce(p_rough, 0))))
    on conflict (fish, uid) do update set cm = excluded.cm, rough = excluded.rough, at = clock_timestamp() where r.cm < excluded.cm;
  return (public.rank_top(p_uid, p_fish)::jsonb || jsonb_build_object('now', v_now))::json;
end $$;

-- 칭호 바꾸기 (title_ok는 아래 우체통 부분에). 기록을 한 번이라도 올린 유저만 순위표에 보이므로 없는 유저는 넘어감
create or replace function public.title_set(p_uid uuid, p_title text) returns json language plpgsql volatile security definer set search_path = '' as $$
begin
  update public.rank_players set title = public.title_ok(p_uid, p_title) where uid = p_uid; return json_build_object('ok', found);
end $$;
revoke execute on function public.title_set(uuid, text) from public;
grant execute on function public.title_set(uuid, text) to anon, authenticated;

revoke execute on function public.rank_top(uuid, text), public.rank_champions(uuid), public.rank_submit(uuid, text, text, numeric, int) from public;
grant execute on function public.rank_top(uuid, text), public.rank_champions(uuid), public.rank_submit(uuid, text, text, numeric, int) to anon, authenticated;

insert into public.rank_fish (id, name, min_cm, max_cm) values
  ('fish_1', '송사리', 2.5, 4.5),
  ('fish_2', '피라미', 8, 17),
  ('fish_3', '붕어', 15, 45),
  ('fish_4', '미꾸라지', 8, 20),
  ('fish_5', '민물가재', 6, 15),
  ('fish_6', '블루길', 10, 30),
  ('fish_7', '배스', 20, 60),
  ('fish_8', '자라', 15, 35),
  ('fish_9', '잉어', 35, 100),
  ('fish_10', '비단잉어', 30, 85),
  ('fish_11', '황금 대왕잉어', 90, 150),
  ('fish_12', '은어', 12, 28),
  ('fish_13', '꺽지', 10, 27),
  ('fish_14', '메기', 30, 100),
  ('fish_15', '무지개송어', 25, 75),
  ('fish_16', '쏘가리', 20, 60),
  ('fish_17', '민물장어', 40, 100),
  ('fish_18', '가물치', 35, 90),
  ('fish_19', '연어', 55, 100),
  ('fish_20', '악어거북', 40, 80),
  ('fish_21', '철갑상어', 80, 250),
  ('fish_22', '에메랄드 피라루쿠', 200, 300),
  ('fish_23', '정어리', 12, 25),
  ('fish_24', '고등어', 20, 50),
  ('fish_25', '우럭', 20, 60),
  ('fish_26', '광어', 30, 100),
  ('fish_27', '무늬오징어', 15, 50),
  ('fish_28', '꽃게', 10, 22),
  ('fish_29', '참돔', 30, 100),
  ('fish_30', '대구', 45, 110),
  ('fish_31', '돌문어', 40, 130),
  ('fish_32', '푸른바다거북', 70, 120),
  ('fish_33', '산호 대왕바리', 180, 270),
  ('fish_34', '날치', 18, 40),
  ('fish_35', '방어', 45, 120),
  ('fish_36', '가다랑어', 40, 100),
  ('fish_37', '만새기', 60, 180),
  ('fish_38', '개복치', 100, 300),
  ('fish_39', '쥐가오리(만타레이)', 300, 650),
  ('fish_40', '황다랑어', 80, 210),
  ('fish_41', '다금바리', 40, 130),
  ('fish_43', '참다랑어', 130, 300),
  ('fish_44', '코발트 돛새치', 250, 380),
  ('fish_45', '심해아귀', 20, 100),
  ('fish_46', '대왕킹크랩', 80, 180),
  ('fish_47', '바다악어', 250, 600),
  ('fish_48', '귀상어', 200, 430),
  ('fish_49', '대왕오징어', 500, 1200),
  ('fish_50', '산갈치', 300, 900),
  ('fish_51', '돗돔', 100, 200),
  ('fish_52', '범고래', 500, 900),
  ('fish_53', '백상아리', 350, 600),
  ('fish_54', '향유고래', 1000, 1800),
  ('fish_55', '흰긴수염고래', 2200, 3000),
  ('fish_56', '삼엽충', 5, 70),
  ('fish_57', '암모나이트', 10, 180),
  ('fish_58', '아노말로카리스', 20, 60),
  ('fish_59', '실러캔스', 100, 200),
  ('fish_60', '헬리코프리온', 400, 1000),
  ('fish_61', '덩클레오스테우스', 350, 600),
  ('fish_62', '아르켈론', 300, 460),
  ('fish_63', '엘라스모사우루스', 900, 1200),
  ('fish_64', '모사사우루스', 900, 1700),
  ('fish_65', '리비아탄', 1350, 1750),
  ('fish_66', '메갈로돈', 1500, 2400),
  ('fish_67', '성운 해파리', 80, 300),
  ('fish_68', '수정 산호게', 60, 200),
  ('fish_69', '히포캄푸스', 250, 450),
  ('fish_70', '현무', 500, 1200),
  ('fish_71', '아스피도켈론', 3000, 9000),
  ('fish_72', '카리브디스', 2000, 6000),
  ('fish_73', '황금 해룡', 1000, 3000),
  ('fish_74', '요르문간드', 5000, 20000),
  ('fish_75', '바하무트', 4000, 12000),
  ('fish_76', '크라켄', 2500, 8000),
  ('fish_77', '리바이어던', 10000, 30000),
  ('fish_78', '혹등고래', 1200, 1600)
on conflict (id) do update set name = excluded.name, min_cm = excluded.min_cm, max_cm = excluded.max_cm;

-- 관리: 이상한 기록 지우기 (닉네임을 바꿔서 실행)
--   delete from public.rank_players where nick = '지울닉네임';

-- 흰긴수염고래(fish_55)의 크기 범위가 13~19m에서 22~30m로 바뀜: 예전 기록을 같은 비율의 새 크기로 옮김 (이미 옮긴 기록은 건드리지 않음)
update public.rank_records set cm = round(2200 + least(1, greatest(0, (cm - 1300) / 600)) * 800, 1) where fish = 'fish_55' and cm < 2200;

-- =====================================================================
-- 2. 서버 저장과 이어하기
-- =====================================================================
-- 유저마다 가장 최근 기록 하나. rev: 저장할 때마다 1씩 오르는 번호, watch: 짧은 시간에 진주가 너무 많이 늘어난 횟수
create table if not exists public.game_saves (
  uid uuid primary key, save jsonb not null, rev int not null default 1, lv int not null default 1, gold numeric not null default 0, pearls numeric not null default 0,
  watch int not null default 0, at timestamptz not null default clock_timestamp());
-- 되돌리기용: 하루의 마지막 기록을 7일 동안 보관
create table if not exists public.game_saves_daily (uid uuid not null, day date not null, save jsonb not null, primary key (uid, day));
-- 이어하기 비밀번호. 비밀번호도, 브라우저가 보낸 값도 저장하지 않고 bcrypt 해시만 보관. temp: 관리자가 만들어 준 임시 비밀번호
create table if not exists public.game_pass (uid uuid primary key references public.game_saves(uid) on delete cascade, hash text not null, temp boolean not null default false, at timestamptz not null default clock_timestamp());
-- 틀린 기록. 마구 넣어 보는 것을 막는 데만 쓰고 10분 뒤에 지움. net: 접속한 곳의 해시
create table if not exists public.game_pass_tries (no int not null, net text not null default '', at timestamptz not null default clock_timestamp());
create index if not exists game_pass_tries_no on public.game_pass_tries (no, at);
create index if not exists game_pass_tries_net on public.game_pass_tries (net, at);
-- 예전의 12자리 이어하기 코드는 선장 번호와 비밀번호로 바뀜
drop function if exists public.save_code(uuid), public.save_claim(uuid, text);
drop table if exists public.game_code_tries, public.game_codes;

-- 표는 밖에서 읽거나 고칠 수 없고, 아래 함수로만 씀
alter table public.game_saves enable row level security;
alter table public.game_saves_daily enable row level security;
alter table public.game_pass enable row level security;
alter table public.game_pass_tries enable row level security;
revoke all on public.game_saves, public.game_saves_daily, public.game_pass, public.game_pass_tries from anon, authenticated;

-- 접속한 날과 접속해 있던 시간 적기. 게임이 저장하거나 우체통을 열 때마다 부르고, 6분 넘게 끊겼으면 자리를 비운 것으로 봄
create or replace function public.visit_mark(p_uid uuid, p_lv int) returns void language plpgsql volatile security definer set search_path = '' as $$
declare v_now timestamptz := clock_timestamp();
begin
  insert into public.game_visits as v (uid, day, lv, at) values (p_uid, public.cup_day(), p_lv, v_now) on conflict (uid, day) do update
    set secs = v.secs + case when v_now - v.at < interval '6 minutes' then greatest(0, extract(epoch from v_now - v.at))::int else 0 end, lv = excluded.lv, at = v_now;
end $$;
revoke execute on function public.visit_mark(uuid, int) from public, anon, authenticated;

create or replace function public.save_num(p jsonb, k text, top numeric) returns numeric
language sql immutable set search_path = '' as $$
  select case when jsonb_typeof(p->k) = 'number' then least(top, greatest(0, (p->>k)::numeric)) else 0 end;
$$;

-- 서버 기록의 정보만
create or replace function public.save_info(p_uid uuid) returns json
language sql stable security definer set search_path = '' as $$
  select (coalesce((select jsonb_build_object('rev', s.rev, 'at', s.at, 'lv', s.lv, 'gold', s.gold, 'pearls', s.pearls) from public.game_saves s where s.uid = p_uid), '{"none": true}'::jsonb)
    || jsonb_build_object('era', public.game_era()) || case when public.game_gone(p_uid) then '{"gone": true}'::jsonb else '{}'::jsonb end)::json;
$$;

-- 서버 기록 전체
create or replace function public.save_get(p_uid uuid) returns json
language sql stable security definer set search_path = '' as $$
  select coalesce((select json_build_object('rev', s.rev, 'at', s.at, 'save', s.save) from public.game_saves s where s.uid = p_uid), json_build_object('none', true));
$$;

-- 저장하기. p_rev: 이 기기가 마지막으로 본 번호. 다른 기기에서 먼저 저장했으면 덮어쓰지 않고 알려 줌 (p_force면 덮어씀)
create or replace function public.save_put(p_uid uuid, p_rev int, p_save jsonb, p_force boolean default false) returns json
language plpgsql volatile security definer set search_path = '' as $$
declare
  s public.game_saves; v_lv int; v_gold numeric; v_pearl numeric; v_bad int := 0; v_now timestamptz := clock_timestamp();
begin
  if p_uid is null or p_save is null or jsonb_typeof(p_save) <> 'object' or jsonb_typeof(p_save->'owned') is distinct from 'object' then return json_build_object('error', 'bad'); end if;
  if octet_length(p_save::text) > 120000 then return json_build_object('error', 'big'); end if;
  if public.game_gone(p_uid) then return json_build_object('error', 'gone'); end if;
  if (case when jsonb_typeof(p_save->'era') = 'number' then (p_save->>'era')::numeric else 0 end) <> public.game_era() then return json_build_object('error', 'era', 'era', public.game_era()); end if; -- 전체 초기화 전의 기록은 받지 않음
  v_lv := greatest(1, public.save_num(p_save, 'level', 99))::int; v_gold := public.save_num(p_save, 'gold', 1e15); v_pearl := public.save_num(p_save, 'pearls', 1e9);

  select * into s from public.game_saves where uid = p_uid for update;
  if not found then
    insert into public.game_saves (uid, save, lv, gold, pearls) values (p_uid, p_save, v_lv, v_gold, v_pearl) on conflict (uid) do nothing;
    if found then perform public.visit_mark(p_uid, v_lv); return json_build_object('rev', 1, 'at', v_now); end if;
    select * into s from public.game_saves where uid = p_uid for update;
  end if;
  if s.rev is distinct from p_rev and not coalesce(p_force, false) then
    return json_build_object('conflict', true, 'rev', s.rev, 'at', s.at, 'lv', s.lv, 'gold', s.gold, 'pearls', s.pearls); end if;
  if s.at > v_now - interval '4 seconds' then return json_build_object('error', 'slow'); end if;

  -- 한 시간에 얻을 수 있는 진주는 200개 안팎 (테스터 모드는 8배). 크게 넘으면 막지는 않고 표시만 남김 (쿠폰이나 우편으로 받은 경우도 있으므로)
  if v_pearl - s.pearls > (400 + 400 * extract(epoch from v_now - s.at) / 3600) * (case when p_save->'testMode' = 'true'::jsonb then 8 else 1 end) then v_bad := 1; end if;
  if (s.at at time zone 'Asia/Seoul')::date < (v_now at time zone 'Asia/Seoul')::date then
    insert into public.game_saves_daily (uid, day, save) values (p_uid, (s.at at time zone 'Asia/Seoul')::date, s.save) on conflict (uid, day) do update set save = excluded.save;
    delete from public.game_saves_daily d where d.uid = p_uid and d.day < (v_now at time zone 'Asia/Seoul')::date - 7;
  end if;
  update public.game_saves set save = p_save, rev = s.rev + 1, lv = v_lv, gold = v_gold, pearls = v_pearl, watch = s.watch + v_bad, at = v_now where uid = p_uid;
  perform public.visit_mark(p_uid, v_lv);
  return json_build_object('rev', s.rev + 1, 'at', v_now);
end $$;

-- 비밀번호 해시: pgcrypto의 bcrypt. 확장이 깔린 자리가 서버마다 다를 수 있어 찾아서 씀
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
do $do$
declare s text := (select n.nspname from pg_extension e join pg_namespace n on n.oid = e.extnamespace where e.extname = 'pgcrypto');
begin
  execute format('create or replace function public.pass_hash(p text) returns text language sql volatile set search_path = '''' as $f$ select %1$I.crypt(p, %1$I.gen_salt(''bf'', 8)) $f$', s);
  execute format('create or replace function public.pass_same(p text, h text) returns boolean language sql stable set search_path = '''' as $f$ select %1$I.crypt(p, h) = h $f$', s);
end $do$;

-- 비밀번호 정하기와 바꾸기. 하던 기기에서만 (p_uid는 그 브라우저만 아는 값)
-- p_key: 브라우저가 선장 번호와 비밀번호를 섞어 만든 64자리 값. 비밀번호 원문은 서버로 오지 않음
create or replace function public.pass_set(p_uid uuid, p_key text) returns json
language plpgsql volatile security definer set search_path = '' as $$
declare v_no int; v_at timestamptz;
begin
  if p_uid is null or coalesce(p_key, '') !~ '^[0-9a-f]{64}$' then return json_build_object('error', 'bad'); end if;
  select p.no into v_no from public.game_players p where p.uid = p_uid; if not found then return json_build_object('error', 'none'); end if;
  if not exists (select 1 from public.game_saves s where s.uid = p_uid) then return json_build_object('error', 'nosave'); end if;
  select g.at into v_at from public.game_pass g where g.uid = p_uid; if v_at > clock_timestamp() - interval '3 seconds' then return json_build_object('error', 'slow'); end if;
  insert into public.game_pass (uid, hash) values (p_uid, public.pass_hash(p_key)) on conflict (uid) do update set hash = excluded.hash, temp = false, at = clock_timestamp();
  delete from public.game_pass_tries t where t.no = v_no;
  return json_build_object('ok', true, 'no', v_no);
end $$;

-- 선장 번호와 비밀번호로 기록 찾기. 한 번호에 5번 틀리면 10분 동안 잠기고, 한곳에서 여러 번호를 마구 넣어 보는 것도 막음
create or replace function public.save_login(p_no int, p_key text) returns json
language plpgsql volatile security definer set search_path = '' as $$
declare
  h json := coalesce(nullif(current_setting('request.headers', true), ''), '{}')::json; v_net text; v_n int; v_uid uuid; g public.game_pass; s public.game_saves; v_nick text;
begin
  if p_no is null or coalesce(p_key, '') !~ '^[0-9a-f]{64}$' then return json_build_object('error', 'none'); end if;
  v_net := encode(sha256(convert_to(coalesce(h->>'cf-connecting-ip', h->>'x-real-ip', split_part(h->>'x-forwarded-for', ',', 1), ''), 'UTF8')), 'hex');
  perform pg_advisory_xact_lock(73120271, hashtext(v_net)); perform pg_advisory_xact_lock(73120272, p_no); -- 한꺼번에 많이 보내 횟수를 넘기는 것 막기
  delete from public.game_pass_tries t where t.at < clock_timestamp() - interval '10 minutes';
  if (select count(*) from public.game_pass_tries t where t.net = v_net) >= 30 then return json_build_object('error', 'slow'); end if;
  select count(*) into v_n from public.game_pass_tries t where t.no = p_no; if v_n >= 5 then return json_build_object('error', 'lock'); end if;
  select p.uid, p.nick into v_uid, v_nick from public.game_players p where p.no = p_no;
  if v_uid is not null then select * into g from public.game_pass x where x.uid = v_uid; end if;
  if v_uid is null or g.hash is null or not public.pass_same(p_key, g.hash) then
    insert into public.game_pass_tries (no, net) values (p_no, v_net);
    return json_build_object('error', case when v_uid is null then 'none' when g.hash is null then 'nopass' else 'wrong' end, 'left', 4 - v_n);
  end if;
  select * into s from public.game_saves x where x.uid = v_uid;
  delete from public.game_pass_tries t where t.no = p_no;
  return json_build_object('uid', s.uid, 'rev', s.rev, 'at', s.at, 'lv', s.lv, 'gold', s.gold, 'pearls', s.pearls, 'nick', v_nick, 'temp', g.temp);
end $$;

revoke execute on function public.save_num(jsonb, text, numeric), public.save_info(uuid), public.save_get(uuid), public.save_put(uuid, int, jsonb, boolean), public.pass_hash(text), public.pass_same(text, text), public.pass_set(uuid, text), public.save_login(int, text) from public, anon, authenticated;
grant execute on function public.save_info(uuid), public.save_get(uuid), public.save_put(uuid, int, jsonb, boolean), public.pass_set(uuid, text), public.save_login(int, text) to anon, authenticated;

-- 서버 시계: 양식장의 물고기가 자란 시간을 기기 시계 대신 이것으로 잼 (기기 시계를 앞으로 돌려도 자라지 않음)
create or replace function public.game_now() returns bigint language sql volatile security definer set search_path = '' as $$ select (extract(epoch from clock_timestamp()) * 1000)::bigint $$;
revoke execute on function public.game_now() from public;
grant execute on function public.game_now() to anon, authenticated;

-- 관리: 진주가 이상하게 늘어난 기록 보기
--   select uid, lv, gold, pearls, watch, at from public.game_saves where watch > 0 order by watch desc;
-- 관리: 어제 기록으로 되돌리기 (유저 번호를 바꿔서 실행)
--   update public.game_saves s set save = d.save, rev = s.rev + 1 from public.game_saves_daily d where d.uid = s.uid and s.uid = '유저번호' and d.day = current_date - 1;

-- =====================================================================
-- 3. 쿠폰 (구조만. 실제 코드는 따로)
-- =====================================================================
-- 쿠폰. reward: 보상 내용(JSON), per_user: 한 사람이 쓸 수 있는 횟수(0 = 제한 없음), max_uses: 전체 수량(비우면 제한 없음)
create table if not exists public.coupons (
  code text primary key check (code = upper(code) and length(code) between 4 and 24),
  reward jsonb not null, starts_at timestamptz, ends_at timestamptz, max_uses int, used int not null default 0, per_user int not null default 1,
  memo text, active boolean not null default true, created_at timestamptz not null default now());
create table if not exists public.coupon_uses (code text not null references public.coupons(code) on delete cascade, uid uuid not null, at timestamptz not null default clock_timestamp());
create index if not exists coupon_uses_who on public.coupon_uses (code, uid);
create table if not exists public.coupon_tries (uid uuid not null, at timestamptz not null default clock_timestamp());
create index if not exists coupon_tries_who on public.coupon_tries (uid, at);

-- reward에 쓸 수 있는 값: gold, pearls, bait(rare·epic·unique·boss), boost(강화 확률 배율), xp(베타 테스터 경험치 배율, 계속 적용), ship(이벤트 배, 준비 중), scale, shard, level, gear, enh, boat, rough
-- tester가 true면 받기 전에 한 번 묻고, 그 저장 데이터는 온라인 랭킹에서 빠짐

-- 표는 밖에서 읽거나 고칠 수 없고, 아래 함수로만 확인함
alter table public.coupons enable row level security;
alter table public.coupon_uses enable row level security;
alter table public.coupon_tries enable row level security;
revoke all on public.coupons, public.coupon_uses, public.coupon_tries from anon, authenticated;

-- 쿠폰 쓰기. p_ok: 테스터 쿠폰의 주의 사항에 동의했는지
create or replace function public.coupon_redeem(p_uid uuid, p_code text, p_ok boolean default false) returns json
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_code text := upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9가-힣-]', '', 'g'));
  c public.coupons;
  v_mine int;
begin
  if p_uid is null or public.game_gone(p_uid) then return json_build_object('error', 'none'); end if;
  -- 마구 넣어 보는 것 막기: 10분에 20번까지
  delete from public.coupon_tries where at < clock_timestamp() - interval '10 minutes';
  if (select count(*) from public.coupon_tries t where t.uid = p_uid) >= 20 then return json_build_object('error', 'slow'); end if;
  insert into public.coupon_tries (uid) values (p_uid);

  select * into c from public.coupons x where x.code = v_code for update;
  if not found or not c.active then return json_build_object('error', 'none'); end if;
  if c.starts_at is not null and clock_timestamp() < c.starts_at then return json_build_object('error', 'early'); end if;
  if c.ends_at is not null and clock_timestamp() > c.ends_at then return json_build_object('error', 'ended'); end if;
  select count(*) into v_mine from public.coupon_uses u where u.code = c.code and u.uid = p_uid;
  if c.per_user > 0 and v_mine >= c.per_user then
    -- 응답이 끊겨 보상을 못 받은 경우: 2분 안에 다시 넣으면 같은 보상을 한 번 더 알려 줌 (게임이 이미 받은 쿠폰은 걸러 냄)
    if exists (select 1 from public.coupon_uses u where u.code = c.code and u.uid = p_uid and u.at > clock_timestamp() - interval '2 minutes') then
      return json_build_object('reward', c.reward, 'again', true); end if;
    return json_build_object('error', 'used');
  end if;
  if c.max_uses is not null and c.used >= c.max_uses then return json_build_object('error', 'full'); end if;
  if coalesce((c.reward->>'tester')::boolean, false) and not coalesce(p_ok, false) then return json_build_object('need', 'tester'); end if;
  insert into public.coupon_uses (code, uid) values (c.code, p_uid);
  update public.coupons set used = used + 1 where code = c.code;
  return json_build_object('reward', c.reward);
end $$;
revoke execute on function public.coupon_redeem(uuid, text, boolean) from public;
grant execute on function public.coupon_redeem(uuid, text, boolean) to anon, authenticated;

-- =====================================================================
-- 4. 주간 낚시 대회
-- =====================================================================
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
  select case when p_place <= 3 then 20 when p_place <= ceil(p_total * 0.1) then 15 when p_place <= ceil(p_total * 0.5) then 10 when p_tries >= 20 then 5 else 0 end $$;

-- 한 주의 순위: 참가자 수, 내 순위, 상위 10명
create or replace function public.cup_board(p_uid uuid, w date) returns jsonb language sql stable security definer set search_path = '' as $$
  with me as (select p.cm, p.at, p.tries from public.cup_players p where p.week = w and p.uid = p_uid)
  select jsonb_build_object('fish', public.cup_fish(w), 'total', (select count(*) from public.cup_players p where p.week = w and p.cm is not null),
    'tries', coalesce((select tries from me), 0),
    'me', (select jsonb_build_object('cm', m.cm, 'place', 1 + (select count(*) from public.cup_players p where p.week = w and (p.cm > m.cm or (p.cm = m.cm and p.at < m.at)))) from me m where m.cm is not null),
    'top', coalesce((select jsonb_agg(jsonb_build_object('place', t.n, 'nick', t.nick, 'title', t.title, 'cm', t.cm, 'me', t.uid = p_uid) order by t.n) from (
      select row_number() over (order by p.cm desc, p.at) as n, p.nick, p.title, p.cm, p.uid from public.cup_players p where p.week = w and p.cm is not null order by p.cm desc, p.at limit 10) t), '[]'::jsonb));
$$;

-- 지난주 대회를 한 번만 정산해 참가자에게 우편을 보냄. 누군가 접속하면 저절로 실행됨. 1~3위의 낚시왕 칭호는 이번 주 대회가 끝날 때까지
create table if not exists public.cup_settled (week date primary key, at timestamptz not null default clock_timestamp());
alter table public.cup_settled enable row level security;
revoke all on public.cup_settled from anon, authenticated;
create or replace function public.cup_settle() returns void language plpgsql volatile security definer set search_path = '' as $$
declare w date := public.cup_week(public.cup_day()) - 7;
begin
  if exists (select 1 from public.cup_settled s where s.week = w) then return; end if;
  insert into public.cup_settled (week) values (w) on conflict do nothing; if not found then return; end if;
  update public.rank_players set title = '' where title = 'king';
  insert into public.game_mail (key, to_uid, title, body, reward, ends_at)
  select 'cup_' || w || '_' || t.uid, t.uid, case when t.place <= 3 then '낚시 대회 ' || t.place || '위를 축하합니다' else '지난주 낚시 대회 결과' end,
    case when t.cm is null then '아쉽게 낚지는 못했지만 ' || t.tries || E'번이나 도전하셨습니다.\n다음 대회에서 다시 뵙겠습니다.'
      else (select f.name from public.rank_fish f where f.id = public.cup_fish(w)) || ' ' || case when t.cm >= 300 then round(t.cm / 100, 1) || ' m' else t.cm || ' cm' end || E'\n' || t.total || '명 가운데 ' || t.place || '위' || case when t.place <= 3 then E'\n\n이번 주 대회가 끝날 때까지 낚시왕 칭호를 달 수 있습니다.' else '' end end,
    jsonb_build_object('pearls', t.pearl) || case when t.place <= 3 then jsonb_build_object('title', 'king', 'until', public.cup_ends(w + 7)) else '{}'::jsonb end, clock_timestamp() + interval '30 days'
  from (select x.*, public.cup_prize(coalesce(x.place, 1000000000), x.total, x.tries) as pearl from (
    select p.uid, p.cm, p.tries, case when p.cm is not null then row_number() over (order by p.cm desc nulls last, p.at) end as place, count(p.cm) over () as total from public.cup_players p where p.week = w) x) t
  where t.pearl > 0 on conflict (key) do nothing;
end $$;

-- 이번 주 대회
create or replace function public.cup_info(p_uid uuid) returns json language plpgsql volatile security definer set search_path = '' as $$
declare v_day date := public.cup_day(); w date := public.cup_week(v_day);
begin
  perform public.cup_settle();
  return (public.cup_board(p_uid, w) || jsonb_build_object('week', w, 'ends', public.cup_ends(w), 'now', (extract(epoch from clock_timestamp()) * 1000)::bigint,
    'left', greatest(0, 10 - (select count(*) from public.cup_tries t where t.uid = p_uid and t.day = v_day))))::json;
end $$;

-- 도전 시작: 하루 10번 (게임의 CUP.tries와 같은 값). 크기는 여기서 정해짐
create or replace function public.cup_start(p_uid uuid, p_nick text, p_title text default '') returns json language plpgsql volatile security definer set search_path = '' as $$
declare
  v_day date := public.cup_day(); w date := public.cup_week(v_day); v_fish text := public.cup_fish(w); v_nick text := left(btrim(regexp_replace(coalesce(p_nick, ''), '[[:cntrl:]<>]', '', 'g')), 10);
  f public.rank_fish; r numeric := random() * 100; k numeric; v_cm numeric; v_id uuid; v_left int;
begin
  if p_uid is null or public.game_gone(p_uid) then return json_build_object('error', 'bad'); end if;
  select * into f from public.rank_fish where id = v_fish; if not found then return json_build_object('error', 'fish'); end if;
  insert into public.cup_players as p (week, uid, nick, title) values (w, p_uid, coalesce(nullif(v_nick, ''), '선장'), public.title_ok(p_uid, p_title))
    on conflict (week, uid) do update set nick = excluded.nick, title = excluded.title;
  perform 1 from public.cup_players where week = w and uid = p_uid for update; -- 동시에 여러 번 시작하는 것 막기
  v_left := 10 - (select count(*) from public.cup_tries t where t.uid = p_uid and t.day = v_day);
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

revoke execute on function public.cup_day(), public.cup_week(date), public.cup_ends(date), public.cup_fish(date), public.cup_prize(bigint, bigint, int), public.cup_board(uuid, date), public.cup_settle(), public.cup_info(uuid), public.cup_start(uuid, text, text), public.cup_finish(uuid, uuid, boolean) from public, anon, authenticated;
grant execute on function public.cup_info(uuid), public.cup_start(uuid, text, text), public.cup_finish(uuid, uuid, boolean) to anon, authenticated;

-- 관리: 이상한 기록 지우기 (닉네임을 바꿔서 실행)
--   delete from public.cup_players where nick = '지울닉네임' and week = public.cup_week(public.cup_day());

-- =====================================================================
-- 5. 유저 목록과 테스트 기록
-- =====================================================================
-- no: 게임 설정에 보이는 여섯 자리 선장 번호. 우편을 보내거나 칭호를 줄 때 이 번호로 찾음
-- sold·caught: 지금까지 번 골드와 낚은 수, sold0·caught0: 테스트가 시작된 뒤 처음 접속했을 때의 값 (순위는 그 차이로 매김)
-- days: 테스트 기간에 접속한 날 수, cheat: 개발자 기능을 쓴 기록, skip: 관리자가 선착순과 순위에서 뺀 계정
create table if not exists public.game_players (
  uid uuid primary key, no int not null unique, nick text not null default '선장', lv int not null default 1,
  sold numeric not null default 0, caught int not null default 0, sold0 numeric, caught0 int, day date, days int not null default 0,
  cheat boolean not null default false, skip boolean not null default false,
  joined_at timestamptz not null default clock_timestamp(), seen_at timestamptz not null default clock_timestamp());
create index if not exists game_players_seen on public.game_players (seen_at desc);
-- 우편. to_uid가 비어 있으면 모두에게. key: 같은 우편을 두 번 보내지 않으려고 붙이는 이름
create table if not exists public.game_mail (
  id bigint generated always as identity primary key, key text unique, to_uid uuid, title text not null, body text not null default '', reward jsonb not null default '{}'::jsonb,
  at timestamptz not null default clock_timestamp(), ends_at timestamptz not null, off boolean not null default false, by_admin boolean not null default false);
alter table public.game_mail add column if not exists held jsonb; -- 전체 초기화 때 거두어 둔 아이템과 재화 (칭호가 없는 우편은 통째로 취소하고 빈 값을 적음)
create index if not exists game_mail_to on public.game_mail (to_uid, ends_at);
create table if not exists public.game_mail_got (mail bigint not null references public.game_mail(id) on delete cascade, uid uuid not null, at timestamptz not null default clock_timestamp(), primary key (mail, uid));
create index if not exists game_mail_got_who on public.game_mail_got (uid);
create table if not exists public.game_admins (uid uuid primary key, email text not null default '');
alter table public.game_players enable row level security;
alter table public.game_mail enable row level security;
alter table public.game_mail_got enable row level security;
alter table public.game_admins enable row level security;
revoke all on public.game_players, public.game_mail, public.game_mail_got, public.game_admins from anon, authenticated;

-- 순위표에 보일 칭호가 맞는지. 일반 칭호는 그대로, 스페셜과 테스터 칭호는 우편으로 받은 사람만
create or replace function public.title_ok(p_uid uuid, p_title text) returns text language sql stable security definer set search_path = '' as $$
  select case when p_title ~ '^(catch|big|dex|boss|smith|cook|grow)[1-5]$' then p_title
    when exists (select 1 from public.game_mail_got g join public.game_mail m on m.id = g.mail where g.uid = p_uid and not m.off and m.reward->>'title' = p_title
      and ((m.reward->>'until') is null or (m.reward->>'until')::bigint > extract(epoch from clock_timestamp()) * 1000)) then p_title else '' end $$;
revoke execute on function public.title_ok(uuid, text) from public, anon, authenticated;

-- 테스트 상태: {"round": 몇 번째, "start": 시작한 시각, "end": 끝낸 시각}
create or replace function public.test_now() returns jsonb language sql stable security definer set search_path = '' as $$ select coalesce((select c.val from public.game_config c where c.key = 'test'), '{"round": 0}'::jsonb) $$;
create or replace function public.test_on() returns boolean language sql stable security definer set search_path = '' as $$ select (public.test_now()->>'start') is not null and (public.test_now()->>'end') is null $$;

-- 게임이 켜질 때와 부두에 돌아올 때 부름. 유저를 등록하고, 받을 칭호가 있으면 우편으로 넣은 다음 우체통을 돌려줌
create or replace function public.player_hello(p_uid uuid, p_nick text, p_info jsonb default '{}'::jsonb) returns json
language plpgsql volatile security definer set search_path = '' as $$
declare
  p public.game_players; v_nick text := left(btrim(regexp_replace(coalesce(p_nick, ''), '[[:cntrl:]<>]', '', 'g')), 10);
  v_day date := public.cup_day(); v_on boolean := public.test_on(); r text := 't' || (public.test_now()->>'round') || '_'; v_info jsonb := coalesce(p_info, '{}'::jsonb);
  v_lv int; v_sold numeric; v_caught int; n int; v_no int; v_ms bigint := (extract(epoch from clock_timestamp()) * 1000)::bigint; v_keep timestamptz := clock_timestamp() + interval '30 days';
begin
  if p_uid is null then return json_build_object('error', 'bad'); end if;
  if public.game_gone(p_uid) then return json_build_object('error', 'gone'); end if;
  if v_nick = '' then v_nick := '선장'; end if;
  perform public.cup_settle();
  v_lv := greatest(1, public.save_num(v_info, 'lv', 99))::int; v_sold := public.save_num(v_info, 'sold', 1e15); v_caught := public.save_num(v_info, 'caught', 1e9)::int;
  -- 선장 번호: 100000~999999에서 비어 있는 번호
  for i in 1..30 loop
    exit when exists (select 1 from public.game_players x where x.uid = p_uid);
    v_no := 100000 + floor(random() * 900000)::int; continue when exists (select 1 from public.game_trash t where t.no = v_no); -- 지운 유저의 번호는 복구할 수 있게 비워 둠
    insert into public.game_players (uid, no, nick) values (p_uid, v_no, v_nick) on conflict do nothing;
  end loop;
  select * into p from public.game_players where uid = p_uid for update;
  update public.game_players x set nick = v_nick, lv = v_lv, sold = v_sold, caught = v_caught, cheat = coalesce(v_info->'cheat' = 'true'::jsonb, false), seen_at = clock_timestamp(),
    sold0 = case when v_on then coalesce(x.sold0, v_sold) else x.sold0 end, caught0 = case when v_on then coalesce(x.caught0, v_caught) else x.caught0 end,
    days = case when v_on and x.day is distinct from v_day then x.days + 1 else x.days end, day = case when v_on then v_day else x.day end
    where x.uid = p_uid returning * into p;
  perform public.visit_mark(p_uid, v_lv);

  if v_on then
    insert into public.game_mail (key, to_uid, title, body, reward, ends_at) values (r || 'alpha_' || p_uid, p_uid, '테스트에 와 주셔서 감사합니다',
      E'첫 물결을 함께 타 주신 선장님께 칭호를 드립니다.\n\n설정에서 테스터 모드를 켜면 골드, 경험치, 진주, 보스 재료, 양식장 성장이 모두 8배가 됩니다. 언제든 다시 끌 수 있습니다.\n\n오류를 찾거나 의견이 있으면 꼭 알려 주세요. 설정에 있는 선장 번호를 함께 적어 주시면 확인하기가 쉽습니다.',
      '{"title": "alpha"}', v_keep) on conflict (key) do nothing;
    -- 새벽 부두의 선장: 테스트를 시작한 뒤 먼저 접속한 20명
    if not p.skip and not exists (select 1 from public.game_mail m where m.key = r || 'dawn_' || p_uid) and (select count(*) from public.game_mail m where starts_with(m.key, r || 'dawn_')) < 20 then
      perform pg_advisory_xact_lock(73120261); -- 동시에 들어와도 딱 20명이 되도록 한 명씩
      select count(*) into n from public.game_mail m where starts_with(m.key, r || 'dawn_');
      if n < 20 then
        insert into public.game_mail (key, to_uid, title, body, reward, ends_at) values (r || 'dawn_' || p_uid, p_uid, case when n = 0 then '가장 먼저 부두에 나온 선장님' else (n + 1) || '번째로 부두에 나온 선장님' end, E'해가 뜨기도 전에 부두에 나와 주셨습니다.\n가장 먼저 도착한 스무 분께만 드리는 칭호입니다.', '{"title": "dawn"}', v_keep) on conflict (key) do nothing;
      end if;
    end if;
    -- 첫 뱃길을 연 자: 일곱 해역(레벨 20)을 먼저 모두 연 5명
    if v_lv >= 20 and not p.skip and not p.cheat and not exists (select 1 from public.game_mail m where m.key = r || 'route_' || p_uid) and (select count(*) from public.game_mail m where starts_with(m.key, r || 'route_')) < 5 then
      perform pg_advisory_xact_lock(73120262);
      select count(*) into n from public.game_mail m where starts_with(m.key, r || 'route_');
      if n < 5 then
        insert into public.game_mail (key, to_uid, title, body, reward, ends_at) values (r || 'route_' || p_uid, p_uid, case when n = 0 then '가장 먼저 모든 바다를 연 선장님' else (n + 1) || '번째로 모든 바다를 연 선장님' end, E'일곱 해역을 모두 열었습니다.\n지도에 없던 뱃길을 먼저 낸 다섯 분께만 드리는 칭호입니다.', '{"title": "route"}', v_keep) on conflict (key) do nothing;
      end if;
    end if;
    -- 매일 켜진 등불: 테스트 기간에 7일 접속
    if p.days >= 7 then
      insert into public.game_mail (key, to_uid, title, body, reward, ends_at) values (r || 'lantern_' || p_uid, p_uid, '7일 동안 켜진 등불', E'이레 동안 매일 부두에 불을 밝혀 주셨습니다.\n그 등불을 칭호로 돌려 드립니다.', '{"title": "lantern"}', v_keep) on conflict (key) do nothing;
    end if;
  end if;

  return json_build_object('no', p.no, 'era', public.game_era(), 'test', v_on, 'days', p.days, 'pw', (select case when g.temp then 'temp' else 'set' end from public.game_pass g where g.uid = p_uid), -- pw: 비밀번호를 정했는지
    'mails', coalesce((select json_agg(json_build_object('id', t.id, 'title', t.title, 'body', t.body, 'reward', t.reward, 'at', t.at, 'ends', t.ends_at, 'got', t.got_at is not null, 'again', t.got_at > clock_timestamp() - interval '10 minutes') order by t.id desc) from (
      select m.*, g.at as got_at from public.game_mail m left join public.game_mail_got g on g.mail = m.id and g.uid = p_uid
      where (m.to_uid = p_uid or m.to_uid is null) and not m.off and m.ends_at > clock_timestamp() order by m.id desc limit 60) t), '[]'::json),
    'king', (select max((m.reward->>'until')::bigint) from public.game_mail_got g join public.game_mail m on m.id = g.mail where g.uid = p_uid and not m.off and m.reward->>'title' = 'king'), -- 낚시왕 칭호가 끝나는 시각
    -- 우편으로 받은 스페셜·테스터 칭호. 기록을 초기화해도 이 목록으로 다시 돌려받음
    'titles', coalesce((select json_agg(distinct m.reward->>'title') from public.game_mail_got g join public.game_mail m on m.id = g.mail
      where g.uid = p_uid and not m.off and m.reward ? 'title' and ((m.reward->>'until') is null or (m.reward->>'until')::bigint > v_ms)), '[]'::json));
end $$;

-- 우편 받기. 한 번에 여러 통. 응답이 끊긴 경우를 위해 10분 안에는 같은 내용을 again과 함께 다시 알려 줌 (게임이 이미 받은 우편은 걸러 냄)
create or replace function public.mail_take(p_uid uuid, p_ids jsonb) returns json
language plpgsql volatile security definer set search_path = '' as $$
declare m public.game_mail; v_out jsonb := '[]'::jsonb; v_at timestamptz; v_id bigint;
begin
  if p_uid is null or public.game_gone(p_uid) or jsonb_typeof(p_ids) is distinct from 'array' then return json_build_object('error', 'bad'); end if;
  for v_id in select x::bigint from jsonb_array_elements_text(p_ids) x where x ~ '^[0-9]{1,15}$' limit 60 loop
    select * into m from public.game_mail g where g.id = v_id and (g.to_uid = p_uid or g.to_uid is null) and not g.off and g.ends_at > clock_timestamp();
    if not found then continue; end if;
    insert into public.game_mail_got (mail, uid) values (v_id, p_uid) on conflict do nothing;
    if found then v_out := v_out || jsonb_build_object('id', v_id, 'reward', m.reward);
    else
      select g.at into v_at from public.game_mail_got g where g.mail = v_id and g.uid = p_uid;
      if v_at > clock_timestamp() - interval '10 minutes' then v_out := v_out || jsonb_build_object('id', v_id, 'reward', m.reward, 'again', true); end if;
    end if;
  end loop;
  return json_build_object('mails', v_out);
end $$;
revoke execute on function public.test_now(), public.test_on(), public.player_hello(uuid, text, jsonb), public.mail_take(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.player_hello(uuid, text, jsonb), public.mail_take(uuid, jsonb) to anon, authenticated;

-- =====================================================================
-- 6. 관리자 (admin.html에서 씀)
-- =====================================================================
-- 로그인한 계정이 game_admins에 있을 때만 됨. 게임을 하는 사람은 부를 수 없음
create or replace function public.admin_ok() returns boolean language sql stable security definer set search_path = '' as $$ select exists (select 1 from public.game_admins a where a.uid = auth.uid()) $$;

-- 처음 화면: 접속 현황, 테스트 상태, 선착순과 순위
create or replace function public.admin_home() returns json language plpgsql stable security definer set search_path = '' as $$
declare t jsonb := public.test_now(); r text := 't' || (t->>'round') || '_'; w date := public.cup_week(public.cup_day());
begin
  if not public.admin_ok() then return json_build_object('error', 'admin'); end if;
  return json_build_object('test', t, 'on', public.test_on(), 'reset', (select c.val from public.game_config c where c.key = 'reset'), 'trash', (select count(*) from public.game_trash),
    'total', (select count(*) from public.game_players), 'today', (select count(*) from public.game_players p where p.seen_at > ((public.cup_day() + time '05:00') at time zone 'Asia/Seoul')), 'now', (select count(*) from public.game_players p where p.seen_at > clock_timestamp() - interval '10 minutes'),
    'cup', json_build_object('fish', (select f.name from public.rank_fish f where f.id = public.cup_fish(w)), 'total', (select count(*) from public.cup_players c where c.week = w and c.cm is not null)),
    'dawn', coalesce((select json_agg(json_build_object('no', p.no, 'nick', p.nick) order by m.id) from public.game_mail m join public.game_players p on p.uid = m.to_uid where starts_with(m.key, r || 'dawn_')), '[]'::json),
    'route', coalesce((select json_agg(json_build_object('no', p.no, 'nick', p.nick) order by m.id) from public.game_mail m join public.game_players p on p.uid = m.to_uid where starts_with(m.key, r || 'route_')), '[]'::json),
    'sold', coalesce((select json_agg(json_build_object('no', x.no, 'nick', x.nick, 'n', x.n) order by x.n desc, x.joined_at) from public.test_rank('sold', 10) x), '[]'::json),
    'caught', coalesce((select json_agg(json_build_object('no', x.no, 'nick', x.nick, 'n', x.n) order by x.n desc, x.joined_at) from public.test_rank('caught', 10) x), '[]'::json));
end $$;
-- 테스트 기간의 순위. 개발자 기능을 쓴 기록과 뺀 계정은 제외
create or replace function public.test_rank(p_what text, p_n int) returns table (uid uuid, no int, nick text, n numeric, joined_at timestamptz) language sql stable security definer set search_path = '' as $$
  select t.uid, t.no, t.nick, t.n, t.joined_at from (select p.uid, p.no, p.nick, p.joined_at, floor(case when p_what = 'sold' then p.sold - p.sold0 else p.caught - p.caught0 end) as n
    from public.game_players p where p.sold0 is not null and not p.skip and not p.cheat) t where t.n > 0 order by t.n desc, t.joined_at limit p_n $$;

-- 유저 찾기: 선장 번호나 닉네임. 비워 두면 최근에 접속한 순서
create or replace function public.admin_find(p_q text default '') returns json language plpgsql stable security definer set search_path = '' as $$
declare q text := lower(btrim(coalesce(p_q, '')));
begin
  if not public.admin_ok() then return json_build_object('error', 'admin'); end if;
  return coalesce((select json_agg(json_build_object('no', t.no, 'nick', t.nick, 'lv', t.lv, 'gold', s.gold, 'pearls', s.pearls, 'watch', s.watch, 'saved', s.at, 'caught', t.caught, 'days', t.days, 'joined', t.joined_at, 'seen', t.seen_at, 'cheat', t.cheat, 'skip', t.skip, 'pw', (select case when g.temp then 'temp' else 'set' end from public.game_pass g where g.uid = t.uid),
      'titles', coalesce((select json_agg(distinct m.reward->>'title') from public.game_mail m where m.to_uid = t.uid and not m.off and m.reward ? 'title' and ((m.reward->>'until') is null or (m.reward->>'until')::bigint > extract(epoch from clock_timestamp()) * 1000)), '[]'::json)) order by t.seen_at desc)
    from (select * from public.game_players p where q = '' or p.no::text = q or position(q in lower(p.nick)) > 0 order by p.seen_at desc limit 60) t left join public.game_saves s on s.uid = t.uid), '[]'::json);
end $$;

-- 우편에 넣는 아이템이 맞는지. [["종류", "아이템", 강화 단계나 개수], ...] 최대 12개. 하나라도 이상하면 null (게임의 code/items.js와 같은 이름)
create or replace function public.mail_items(p jsonb) returns jsonb language plpgsql immutable set search_path = '' as $$
declare x jsonb; k text; i text; n numeric; v_out jsonb := '[]'::jsonb; ok boolean;
begin
  if jsonb_typeof(p) is distinct from 'array' or jsonb_array_length(p) > 12 then return null; end if;
  for x in select * from jsonb_array_elements(p) loop
    if jsonb_typeof(x) is distinct from 'array' or jsonb_typeof(x->2) is distinct from 'number' then return null; end if;
    k := x->>0; i := x->>1; n := (x->>2)::numeric; if n <> floor(n) then return null; end if;
    ok := case
      when k in ('rods', 'reels', 'lines') then i ~ ('^' || left(k, -1) || '_([1-9]|1[0-3])$') and n between 0 and (case when i ~ '_1[1-3]$' then 9 else 16 end)
      when k in ('earrings', 'necklaces', 'bracelets') then i ~ ('^' || k || '_[1-3]$') and n between 0 and 9
      when k = 'boats' then i ~ '^boat_[1-8]$' and n = 1
      when k = 'captains' then i ~ '^char_[a-z]{1,12}$' and n = 1
      when k = 'scale' then i in ('lake', 'river', 'coral', 'cobalt', 'tempest', 'volcano', 'aurora') and n between 1 and 999
      when k = 'shard' then i in ('storm', 'abyss', 'light') and n between 1 and 999
      when k = 'amulet' then i = 'amulet' and n between 1 and 999
      when k = 'bead' then i = 'bead' and n between 1 and 9999 else false end;
    if ok is not true then return null; end if;
    v_out := v_out || jsonb_build_array(jsonb_build_array(k, i, n::int));
  end loop;
  return v_out;
end $$;

-- 우편 보내기. p_to: 선장 번호 목록, 비우면 모두에게. 보낸 수를 돌려줌
create or replace function public.admin_send(p_to jsonb, p_title text, p_body text, p_reward jsonb, p_days int default 30) returns json language plpgsql volatile security definer set search_path = '' as $$
declare v_reward jsonb := '{}'::jsonb; v_bait jsonb := '{}'::jsonb; k text; v numeric; n int; v_ends timestamptz := clock_timestamp() + make_interval(days => greatest(1, least(365, coalesce(p_days, 30))));
begin
  if not public.admin_ok() then return json_build_object('error', 'admin'); end if;
  if coalesce(btrim(p_title), '') = '' then return json_build_object('error', 'title'); end if;
  -- 정해진 보상만, 정해진 범위 안에서 (잘못 눌러 터무니없는 수가 나가는 것 막기)
  foreach k in array array['gold', 'pearls', 'scale', 'shard'] loop
    v := floor(public.save_num(coalesce(p_reward, '{}'::jsonb), k, case k when 'gold' then 1e9 when 'pearls' then 10000 else 999 end)); if v > 0 then v_reward := v_reward || jsonb_build_object(k, v); end if;
  end loop;
  foreach k in array array['rare', 'epic', 'unique', 'boss'] loop
    v := floor(public.save_num(coalesce(p_reward->'bait', '{}'::jsonb), k, 9999)); if v > 0 then v_bait := v_bait || jsonb_build_object(k, v); end if;
  end loop;
  if v_bait <> '{}'::jsonb then v_reward := v_reward || jsonb_build_object('bait', v_bait); end if;
  if p_reward ? 'items' then
    if public.mail_items(p_reward->'items') is null then return json_build_object('error', 'item'); end if;
    if jsonb_array_length(p_reward->'items') > 0 then v_reward := v_reward || jsonb_build_object('items', public.mail_items(p_reward->'items')); end if;
  end if;
  if (p_reward->>'title') ~ '^[a-z0-9]{1,12}$' then v_reward := v_reward || jsonb_build_object('title', p_reward->>'title'); end if;
  if p_to is null or jsonb_typeof(p_to) = 'null' then
    insert into public.game_mail (title, body, reward, ends_at, by_admin) values (left(btrim(p_title), 60), left(coalesce(p_body, ''), 2000), v_reward, v_ends, true); return json_build_object('sent', (select count(*) from public.game_players), 'all', true);
  end if;
  insert into public.game_mail (to_uid, title, body, reward, ends_at, by_admin)
    select p.uid, left(btrim(p_title), 60), left(coalesce(p_body, ''), 2000), v_reward, v_ends, true from public.game_players p where p.no::text in (select x from jsonb_array_elements_text(p_to) x);
  get diagnostics n = row_count; return json_build_object('sent', n);
end $$;

-- 관리자가 보낸 우편 목록과 취소. 이미 받은 보상은 그대로 두고, 칭호는 다음 접속 때 사라짐
create or replace function public.admin_mails() returns json language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.admin_ok() then return json_build_object('error', 'admin'); end if;
  return coalesce((select json_agg(json_build_object('id', m.id, 'to', p.no, 'nick', p.nick, 'title', m.title, 'reward', m.reward, 'at', m.at, 'ends', m.ends_at, 'off', m.off, 'held', m.held is not null, 'got', (select count(*) from public.game_mail_got g where g.mail = m.id)) order by m.id desc)
    from (select * from public.game_mail x where x.by_admin order by x.id desc limit 100) m left join public.game_players p on p.uid = m.to_uid), '[]'::json);
end $$;
create or replace function public.admin_mail_off(p_id bigint) returns json language plpgsql volatile security definer set search_path = '' as $$
begin
  if not public.admin_ok() then return json_build_object('error', 'admin'); end if;
  update public.game_mail set off = true, held = null where id = p_id and by_admin; return json_build_object('ok', found);
end $$;

-- 선착순과 순위에서 빼기 (만드는 사람의 계정 등). 이미 나간 선착순 칭호는 거두어들여 다음 사람에게 자리가 돌아감
create or replace function public.admin_skip(p_no int, p_skip boolean) returns json language plpgsql volatile security definer set search_path = '' as $$
declare u uuid; r text := 't' || (public.test_now()->>'round') || '_';
begin
  if not public.admin_ok() then return json_build_object('error', 'admin'); end if;
  update public.game_players set skip = coalesce(p_skip, false) where no = p_no returning uid into u; if not found then return json_build_object('error', 'none'); end if;
  if p_skip then delete from public.game_mail m where m.key in (r || 'dawn_' || u, r || 'route_' || u); end if;
  return json_build_object('ok', true);
end $$;

-- 임시 비밀번호 만들기 (비밀번호를 잊은 유저에게 알려 줄 것). 예전 비밀번호는 쓸 수 없게 됨. 섞는 방법은 게임의 passKey와 같아야 함
create or replace function public.admin_pass(p_no int) returns json language plpgsql volatile security definer set search_path = '' as $$
declare
  abc constant text := 'abcdefghjkmnpqrstuvwxyz23456789'; -- 헷갈리는 i, l, o, 0, 1은 뺌
  b bytea := decode(replace(gen_random_uuid()::text, '-', ''), 'hex'); v text := ''; u uuid; i int;
begin
  if not public.admin_ok() then return json_build_object('error', 'admin'); end if;
  select p.uid into u from public.game_players p where p.no = p_no; if not found then return json_build_object('error', 'none'); end if;
  if not exists (select 1 from public.game_saves s where s.uid = u) then return json_build_object('error', 'nosave'); end if;
  foreach i in array array[0, 1, 2, 3, 4, 5, 9, 10] loop v := v || substr(abc, 1 + get_byte(b, i) % 31, 1); end loop;
  insert into public.game_pass (uid, hash, temp) values (u, public.pass_hash(encode(sha256(convert_to('azure-horizon:' || p_no || ':' || v, 'UTF8')), 'hex')), true) on conflict (uid) do update set hash = excluded.hash, temp = true, at = clock_timestamp();
  delete from public.game_pass_tries t where t.no = p_no;
  return json_build_object('ok', true, 'pw', v);
end $$;

-- 테스트 시작과 끝. 시작: 이때부터 접속한 순서, 접속한 날, 번 골드와 낚은 수를 셈. 끝: 순위를 정해 1~3위에게 칭호를 보냄
create or replace function public.admin_test(p_what text) returns json language plpgsql volatile security definer set search_path = '' as $$
declare t jsonb; r text; v_n int := 0; k text;
begin
  if not public.admin_ok() then return json_build_object('error', 'admin'); end if;
  perform pg_advisory_xact_lock(73120260); t := public.test_now();
  if p_what = 'start' then
    if public.test_on() then return json_build_object('error', 'on'); end if;
    update public.game_players set sold0 = null, caught0 = null, day = null, days = 0 where true;
    insert into public.game_config (key, val) values ('test', jsonb_build_object('round', (t->>'round')::int + 1, 'start', clock_timestamp())) on conflict (key) do update set val = excluded.val;
    return json_build_object('ok', true);
  elsif p_what = 'end' then
    if not public.test_on() then return json_build_object('error', 'off'); end if;
    r := 't' || (t->>'round') || '_';
    foreach k in array array['sold', 'caught'] loop
      insert into public.game_mail (key, to_uid, title, body, reward, ends_at)
        select r || k || '_' || x.uid, x.uid, case k when 'sold' then '판매로 번 골드 ' else '낚은 물고기 ' end || x.place || '위',
          case k when 'sold' then '테스트 기간에 ' || to_char(x.n, 'FM999,999,999,999,999') || ' G를 벌어 ' || x.place || E'위에 올랐습니다.\n어창이 황금빛으로 빛날 만합니다.' else '테스트 기간에 물고기 ' || to_char(x.n, 'FM999,999,999') || '마리를 낚아 ' || x.place || E'위에 올랐습니다.\n낚싯대가 쉴 틈이 없었겠습니다.' end,
          jsonb_build_object('title', case k when 'sold' then 'hold' else 'tireless' end), clock_timestamp() + interval '60 days'
        from (select q.*, row_number() over (order by q.n desc, q.joined_at) as place from public.test_rank(k, 3) q) x on conflict (key) do nothing;
      v_n := v_n + (select count(*) from public.game_mail m where starts_with(m.key, r || k || '_'));
    end loop;
    update public.game_config set val = t || jsonb_build_object('end', clock_timestamp()) where key = 'test';
    return json_build_object('ok', true, 'sent', v_n);
  end if;
  return json_build_object('error', 'bad');
end $$;

-- ---------- 유저 지우기, 복구, 전체 초기화 ----------
-- 한 유저의 기록을 하나로 묶기. p_all: 비밀번호와 우편까지 (지우기), 아니면 진행도만 (전체 초기화)
create or replace function public.user_pack(p_uid uuid, p_all boolean) returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'player', (select to_jsonb(x) from public.game_players x where x.uid = p_uid), 'rank', (select to_jsonb(x) from public.rank_players x where x.uid = p_uid),
    'records', (select jsonb_agg(to_jsonb(x)) from public.rank_records x where x.uid = p_uid), 'cup', (select jsonb_agg(to_jsonb(x)) from public.cup_players x where x.uid = p_uid),
    'tries', (select jsonb_agg(to_jsonb(x)) from public.cup_tries x where x.uid = p_uid), 'coupons', (select jsonb_agg(to_jsonb(x)) from public.coupon_uses x where x.uid = p_uid),
    'visits', (select jsonb_agg(to_jsonb(x)) from public.game_visits x where x.uid = p_uid)))
    || jsonb_build_object('save', (select to_jsonb(x) from public.game_saves x where x.uid = p_uid), 'daily', (select jsonb_agg(to_jsonb(x)) from public.game_saves_daily x where x.uid = p_uid))
    || case when p_all then jsonb_build_object('pass', (select to_jsonb(x) from public.game_pass x where x.uid = p_uid), 'mail', (select jsonb_agg(to_jsonb(x)) from public.game_mail x where x.to_uid = p_uid),
      'got', (select jsonb_agg(to_jsonb(x)) from public.game_mail_got x where x.uid = p_uid)) else '{}'::jsonb end $$;
-- 묶음에서 표로 되돌리기
create or replace function public.pack_list(p jsonb, k text) returns jsonb language sql immutable set search_path = '' as $$ select case jsonb_typeof(p->k) when 'array' then p->k when 'object' then jsonb_build_array(p->k) else '[]'::jsonb end $$;
create or replace function public.user_unpack(p jsonb) returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  insert into public.game_players as g select r.* from jsonb_populate_recordset(null::public.game_players, public.pack_list(p, 'player')) r
    on conflict (uid) do update set lv = excluded.lv, sold = excluded.sold, caught = excluded.caught, sold0 = excluded.sold0, caught0 = excluded.caught0, day = excluded.day, days = excluded.days, cheat = excluded.cheat;
  insert into public.game_saves as g select r.* from jsonb_populate_recordset(null::public.game_saves, public.pack_list(p, 'save')) r
    on conflict (uid) do update set save = excluded.save, rev = g.rev + 1, lv = excluded.lv, gold = excluded.gold, pearls = excluded.pearls, watch = excluded.watch;
  insert into public.game_saves_daily select r.* from jsonb_populate_recordset(null::public.game_saves_daily, public.pack_list(p, 'daily')) r on conflict do nothing;
  insert into public.game_pass select r.* from jsonb_populate_recordset(null::public.game_pass, public.pack_list(p, 'pass')) r on conflict do nothing;
  insert into public.rank_players select r.* from jsonb_populate_recordset(null::public.rank_players, public.pack_list(p, 'rank')) r on conflict do nothing;
  insert into public.rank_records select r.* from jsonb_populate_recordset(null::public.rank_records, public.pack_list(p, 'records')) r on conflict do nothing;
  insert into public.cup_players select r.* from jsonb_populate_recordset(null::public.cup_players, public.pack_list(p, 'cup')) r on conflict do nothing;
  insert into public.cup_tries select r.* from jsonb_populate_recordset(null::public.cup_tries, public.pack_list(p, 'tries')) r on conflict do nothing;
  insert into public.coupon_uses select r.* from jsonb_populate_recordset(null::public.coupon_uses, public.pack_list(p, 'coupons')) r where exists (select 1 from public.coupons c where c.code = r.code);
  insert into public.game_visits select r.* from jsonb_populate_recordset(null::public.game_visits, public.pack_list(p, 'visits')) r on conflict do nothing;
  insert into public.game_mail overriding system value select r.* from jsonb_populate_recordset(null::public.game_mail, public.pack_list(p, 'mail')) r on conflict do nothing;
  insert into public.game_mail_got select r.* from jsonb_populate_recordset(null::public.game_mail_got, public.pack_list(p, 'got')) r where exists (select 1 from public.game_mail m where m.id = r.mail) on conflict do nothing;
end $$;
-- 진행도만 지우기. 선장 번호, 비밀번호, 우편은 남음
create or replace function public.user_clear(p_uid uuid) returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  delete from public.rank_records where uid = p_uid; delete from public.rank_players where uid = p_uid; delete from public.cup_players where uid = p_uid; delete from public.cup_tries where uid = p_uid;
  delete from public.coupon_uses where uid = p_uid; delete from public.game_saves_daily where uid = p_uid; delete from public.game_visits where uid = p_uid;
end $$;

-- 유저 지우기: 모든 기록을 보관함으로 옮김. 접속해도 저장되지 않고 순위와 목록에서 사라짐. p_nos: 선장 번호 목록
create or replace function public.admin_delete(p_nos jsonb) returns json language plpgsql volatile security definer set search_path = '' as $$
declare p public.game_players; n int := 0;
begin
  if not public.admin_ok() then return json_build_object('error', 'admin'); end if;
  if jsonb_typeof(p_nos) is distinct from 'array' then return json_build_object('error', 'bad'); end if;
  for p in select g.* from public.game_players g where g.no::text in (select x from jsonb_array_elements_text(p_nos) x) for update loop
    insert into public.game_trash (uid, no, nick, lv, era, data) values (p.uid, p.no, p.nick, p.lv, public.game_era(), public.user_pack(p.uid, true)) on conflict (uid) do nothing;
    perform public.user_clear(p.uid);
    delete from public.game_saves where uid = p.uid; delete from public.game_mail_got where uid = p.uid; delete from public.game_mail where to_uid = p.uid; delete from public.game_players where uid = p.uid; n := n + 1;
  end loop;
  return json_build_object('n', n);
end $$;
-- 지운 유저 목록. old: 마지막 전체 초기화보다 먼저 지운 유저 (복구하면 초기화 전의 기록이 그대로 돌아옴)
create or replace function public.admin_trash() returns json language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.admin_ok() then return json_build_object('error', 'admin'); end if;
  return coalesce((select json_agg(json_build_object('no', t.no, 'nick', t.nick, 'lv', t.lv, 'at', t.at, 'gold', (t.data->'save'->>'gold')::numeric, 'pearls', (t.data->'save'->>'pearls')::numeric, 'old', t.era < public.game_era()) order by t.at desc)
    from (select * from public.game_trash x order by x.at desc limit 200) t), '[]'::json);
end $$;
create or replace function public.admin_restore(p_no int) returns json language plpgsql volatile security definer set search_path = '' as $$
declare t public.game_trash;
begin
  if not public.admin_ok() then return json_build_object('error', 'admin'); end if;
  delete from public.game_trash x where x.no = p_no returning * into t; if not found then return json_build_object('error', 'none'); end if;
  perform public.user_unpack(t.data);
  update public.game_saves set save = save || jsonb_build_object('era', public.game_era()), rev = rev + case when t.era < public.game_era() then 1 else 0 end where uid = t.uid;
  return json_build_object('ok', true);
end $$;

-- 전체 초기화: 모든 유저의 진행도, 장비, 재화, 순위, 대회 기록, 쿠폰 사용, 접속 기록을 처음으로. 우편으로 보낸 아이템과 재화도 거둠
-- 남는 것: 선장 번호, 닉네임, 비밀번호, 화면과 소리 설정, 우편으로 준 칭호, 제외한 계정 표시
create or replace function public.admin_reset(p_word text) returns json language plpgsql volatile security definer set search_path = '' as $$
declare v_era int; n int;
begin
  if not public.admin_ok() then return json_build_object('error', 'admin'); end if;
  if btrim(coalesce(p_word, '')) <> '초기화' then return json_build_object('error', 'word'); end if;
  perform pg_advisory_xact_lock(73120273); v_era := public.game_era() + 1;
  lock table public.game_players, public.game_saves, public.game_mail, public.game_mail_got in share row exclusive mode; -- 하는 동안 들어오는 저장은 잠시 기다림
  delete from public.game_before where true;
  insert into public.game_before (uid, data) select u.uid, public.user_pack(u.uid, false) from (select g.uid from public.game_players g union select s.uid from public.game_saves s union select r.uid from public.rank_players r union select c.uid from public.cup_players c) u;
  get diagnostics n = row_count;
  delete from public.rank_records where true; delete from public.rank_players where true; delete from public.cup_players where true; delete from public.cup_tries where true;
  delete from public.coupon_uses where true; update public.coupons set used = 0 where used > 0; delete from public.game_saves_daily where true; delete from public.game_visits where true;
  update public.game_players set lv = 1, sold = 0, caught = 0, cheat = false, day = null, days = 0, sold0 = case when public.test_on() then 0 end, caught0 = case when public.test_on() then 0 end where true;
  update public.game_saves s set rev = s.rev + 1, lv = 1, gold = 120, pearls = 0, watch = 0, at = clock_timestamp() - interval '1 minute',
    save = jsonb_strip_nulls(jsonb_build_object('era', v_era, 'level', 1, 'nickname', s.save->'nickname', 'gfx', s.save->'gfx', 'vol', s.save->'vol', 'noFlash', s.save->'noFlash')) where true;
  -- 우편: 칭호는 남기고 아이템과 재화만 거둠. 낚시왕은 대회 기록과 함께 사라짐
  update public.game_mail m set off = true, held = '{}'::jsonb where not m.off and m.held is null and (m.reward - 'until') <> '{}'::jsonb and coalesce(m.reward->>'title', 'king') = 'king';
  update public.game_mail m set held = m.reward - 'title' - 'until', reward = jsonb_build_object('title', m.reward->>'title') || case when m.reward ? 'until' then jsonb_build_object('until', m.reward->'until') else '{}'::jsonb end
    where not m.off and m.held is null and m.reward ? 'title' and (m.reward - 'title' - 'until') <> '{}'::jsonb;
  insert into public.game_config (key, val) values ('reset', jsonb_build_object('era', v_era, 'at', clock_timestamp(), 'n', n, 'undo', true)) on conflict (key) do update set val = excluded.val;
  return json_build_object('ok', true, 'n', n);
end $$;
-- 마지막 전체 초기화 되돌리기. 그 뒤에 새로 한 진행은 사라지고, 초기화한 다음에 처음 온 유저는 그대로 둠
create or replace function public.admin_unreset() returns json language plpgsql volatile security definer set search_path = '' as $$
declare r record; v jsonb; n int := 0;
begin
  if not public.admin_ok() then return json_build_object('error', 'admin'); end if;
  perform pg_advisory_xact_lock(73120273); select c.val into v from public.game_config c where c.key = 'reset';
  if coalesce((v->>'undo')::boolean, false) is not true then return json_build_object('error', 'none'); end if;
  lock table public.game_players, public.game_saves, public.game_mail, public.game_mail_got in share row exclusive mode;
  for r in select * from public.game_before b where not public.game_gone(b.uid) loop perform public.user_clear(r.uid); perform public.user_unpack(r.data); n := n + 1; end loop;
  update public.coupons c set used = (select count(*) from public.coupon_uses u where u.code = c.code) where true;
  update public.game_mail m set off = case when m.held = '{}'::jsonb then false else m.off end, reward = m.reward || m.held, held = null where m.held is not null;
  update public.game_saves s set save = s.save || jsonb_build_object('era', (v->>'era')::int + 1), rev = s.rev + 1 where true;
  update public.game_config set val = jsonb_build_object('era', (v->>'era')::int + 1, 'undo', false) where key = 'reset';
  delete from public.game_before where true;
  return json_build_object('ok', true, 'n', n);
end $$;

-- ---------- 유저 분석 ----------
-- 유저마다 한 줄. 비율과 그래프는 관리자 화면에서 계산함
create or replace function public.json_count(p jsonb) returns int language sql immutable set search_path = '' as $$
  select case jsonb_typeof(p) when 'object' then (select count(*)::int from jsonb_object_keys(p)) when 'array' then (select count(*)::int from jsonb_array_elements(p) x where x <> 'null'::jsonb) else 0 end $$;
create or replace function public.admin_stats() returns json language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.admin_ok() then return json_build_object('error', 'admin'); end if;
  return json_build_object('day', public.cup_day(), 'test', public.test_now(), 'users', coalesce((select json_agg(json_build_object('no', p.no, 'nick', p.nick, 'lv', p.lv, 'seen', p.seen_at, 'skip', p.skip, 'cheat', p.cheat, 'caught', p.caught, 'sold', p.sold,
      'gold', s.gold, 'pearls', s.pearls, 'story', public.save_num(s.save, 'story', 999), 'dex', public.json_count(s.save->'dex'), 'equip', s.save->'equipped', 'enh', public.save_num(s.save->'rec', 'top', 99),
      'forge', public.save_num(s.save->'rec', 'forge', 1e15) > 0 or public.save_num(s.save->'rec', 'top', 99) > 0, 'cook', public.save_num(s.save->'rec', 'cook', 1e9) > 0 or public.json_count(s.save->'cookingJobs') > 0,
      'farm', public.json_count(s.save->'farm'->'pens') > 0 or public.save_num(s.save->'rec', 'grown', 1e9) > 0 or public.save_num(s.save->'farm', 'freed', 1e9) > 0, 'fast', coalesce(s.save->'testMode' = 'true'::jsonb, false),
      'cup', exists (select 1 from public.cup_players c where c.uid = p.uid and c.tries > 0), 'pw', exists (select 1 from public.game_pass g where g.uid = p.uid),
      'days', coalesce((select json_agg(json_build_array(v.day, v.secs, v.lv) order by v.day) from public.game_visits v where v.uid = p.uid), '[]'::json)) order by p.seen_at desc)
    from (select * from public.game_players x order by x.seen_at desc limit 3000) p left join public.game_saves s on s.uid = p.uid), '[]'::json));
end $$;
-- 유저 한 명의 저장 데이터와 랭킹 기록 수
create or replace function public.admin_user(p_no int) returns json language plpgsql stable security definer set search_path = '' as $$
declare u uuid;
begin
  if not public.admin_ok() then return json_build_object('error', 'admin'); end if;
  select p.uid into u from public.game_players p where p.no = p_no; if not found then return json_build_object('error', 'none'); end if;
  return json_build_object('save', (select s.save from public.game_saves s where s.uid = u), 'saved', (select s.at from public.game_saves s where s.uid = u), 'joined', (select p.joined_at from public.game_players p where p.uid = u),
    'records', (select count(*) from public.rank_records r where r.uid = u), 'mails', coalesce((select json_agg(json_build_object('title', m.title, 'reward', m.reward, 'at', g.at) order by g.at desc) from public.game_mail_got g join public.game_mail m on m.id = g.mail where g.uid = u), '[]'::json));
end $$;
-- 접속 기록을 세기 전부터 있던 유저: 처음 온 날과 마지막으로 온 날만 채움 (한 번만)
do $do$ begin
  if not exists (select 1 from public.game_config where key = 'visits') then
    insert into public.game_visits (uid, day, lv, at) select p.uid, ((p.joined_at at time zone 'Asia/Seoul') - interval '5 hours')::date, 1, p.joined_at from public.game_players p on conflict do nothing;
    insert into public.game_visits (uid, day, lv, at) select p.uid, ((p.seen_at at time zone 'Asia/Seoul') - interval '5 hours')::date, p.lv, p.seen_at from public.game_players p on conflict do nothing;
    insert into public.game_config (key, val) values ('visits', jsonb_build_object('from', clock_timestamp()));
  end if;
end $do$;

revoke execute on function public.admin_ok(), public.test_rank(text, int), public.admin_home(), public.admin_find(text), public.admin_send(jsonb, text, text, jsonb, int), public.admin_mails(), public.admin_mail_off(bigint), public.admin_skip(int, boolean), public.admin_pass(int), public.admin_test(text), public.mail_items(jsonb), public.user_pack(uuid, boolean), public.pack_list(jsonb, text), public.user_unpack(jsonb), public.user_clear(uuid), public.json_count(jsonb),
  public.admin_delete(jsonb), public.admin_trash(), public.admin_restore(int), public.admin_reset(text), public.admin_unreset(), public.admin_stats(), public.admin_user(int) from public, anon, authenticated;
grant execute on function public.admin_home(), public.admin_find(text), public.admin_send(jsonb, text, text, jsonb, int), public.admin_mails(), public.admin_mail_off(bigint), public.admin_skip(int, boolean), public.admin_pass(int), public.admin_test(text),
  public.admin_delete(jsonb), public.admin_trash(), public.admin_restore(int), public.admin_reset(text), public.admin_unreset(), public.admin_stats(), public.admin_user(int) to authenticated;

-- 관리자 정하기: 아직 관리자가 없고 확인된 계정이 딱 하나면 그 계정이 관리자가 됨
insert into public.game_admins (uid, email) select u.id, coalesce(u.email, '') from auth.users u
  where u.email_confirmed_at is not null and not exists (select 1 from public.game_admins) and (select count(*) from auth.users x where x.email_confirmed_at is not null) = 1 on conflict do nothing;
-- 계정이 여러 개라면 아래 줄의 이메일을 바꿔서 한 번 실행
--   insert into public.game_admins (uid, email) select id, email from auth.users where email = '내이메일@example.com';

notify pgrst, 'reload schema'; -- 새 함수를 게임이 바로 부를 수 있게
select case when exists (select 1 from public.game_admins) then '설치 완료. 관리자: ' || (select string_agg(a.email, ', ') from public.game_admins a)
  when not exists (select 1 from auth.users) then '설치 완료. 관리자 계정이 아직 없습니다. 왼쪽 메뉴 Authentication > Users > Add user로 계정을 만든 뒤 이 파일을 한 번 더 실행하세요.'
  else '설치 완료. 관리자가 정해지지 않았습니다 (이메일이 확인되지 않았거나 계정이 여러 개입니다). 파일 끝의 안내를 따라 주세요.' end as "결과";
