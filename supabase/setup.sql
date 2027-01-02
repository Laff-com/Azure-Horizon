-- Azure Horizon 서버 (Supabase). 이 파일 하나에 모두 들어 있습니다: 로그인, 게임 진행과 재화, 전투 확인, 랭킹, 쿠폰, 낚시 대회, 우체통, 관리자, 유저 분석
-- 먼저 할 일: Authentication > Sign In / Providers 에서 'Allow anonymous sign-ins'를 켜세요 (게임이 가입 없이 저절로 로그인하는 데 씀).
-- 사용법: Supabase 대시보드 > SQL Editor > New query 에 이 파일 내용을 모두 붙여 넣고 Run 을 누르세요. 맨 아래에 '설치 완료'가 나오면 끝입니다.
-- 여러 번 실행해도 기록은 지워지지 않습니다. 파일이 바뀌면 다시 한 번 실행하면 됩니다.
-- v3부터 재화와 진행은 서버가 정합니다. 예전 기록은 접속할 때 한 번 옮기고, 원본은 game_backup_v2에 남습니다. 예전 게임 파일로는 저장할 수 없으니 이 파일과 게임을 함께 올리세요.
-- 깃허브는 누구나 볼 수 있으니 쿠폰 코드, 비밀번호, 비밀 키는 이 파일에 적지 마세요.

-- =====================================================================
-- 0. 지운 유저와 전체 초기화 (관리자 화면에서 씀. 함수는 7번에)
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
-- 지금 시각. 게임의 모든 시간은 이것으로 잼 (기기 시계는 쓰지 않음)
create or replace function public.g_now() returns timestamptz language sql volatile set search_path = '' as $$ select clock_timestamp() $$;
-- 예전 게임이 부르던 함수: 저장 데이터나 기록을 그대로 올리던 길을 모두 막음
drop function if exists public.rank_top(uuid, text), public.rank_champions(uuid), public.rank_submit(uuid, text, text, numeric, int), public.title_set(uuid, text), public.title_ok(uuid, text), public.save_info(uuid), public.save_get(uuid), public.save_put(uuid, int, jsonb, boolean), public.pass_set(uuid, text), public.save_login(int, text),
  public.coupon_redeem(uuid, text, boolean), public.cup_info(uuid), public.cup_start(uuid, text, text), public.cup_finish(uuid, uuid, boolean), public.player_hello(uuid, text, jsonb), public.mail_take(uuid, jsonb);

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
-- season: 1은 v3 전의 기록(읽기만), 2부터 서버가 인정한 포획만. cm10: 0.1cm 단위의 크기, catch: 그 포획의 번호
alter table public.rank_records add column if not exists season int not null default 1;
alter table public.rank_records add column if not exists cm10 int;
alter table public.rank_records add column if not exists catch uuid;
update public.rank_records set cm10 = round(cm * 10) where cm10 is null;
alter table public.rank_records alter column cm10 set not null;
do $do$ begin
  if (select count(*) from pg_constraint c, unnest(c.conkey) k where c.conrelid = 'public.rank_records'::regclass and c.contype = 'p') < 3 then
    alter table public.rank_records drop constraint rank_records_pkey; alter table public.rank_records add primary key (season, fish, uid); end if;
end $do$;
drop index if exists public.rank_records_order;
create index if not exists rank_records_best on public.rank_records (season, fish, cm10 desc, at, uid);
create index if not exists rank_records_uid on public.rank_records (uid);

-- 표를 직접 읽거나 고치는 것은 모두 막고, 아래 함수로만 쓰게 함
alter table public.rank_fish enable row level security;
alter table public.rank_players enable row level security;
alter table public.rank_records enable row level security;
revoke all on public.rank_fish, public.rank_players, public.rank_records from anon, authenticated;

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
update public.rank_records set cm10 = round(cm * 10) where season = 1 and cm10 <> round(cm * 10);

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
drop table if exists public.game_pass_tries; -- 틀린 횟수는 이제 game_tries에서 셈
-- 예전의 12자리 이어하기 코드는 선장 번호와 비밀번호로 바뀜
drop function if exists public.save_code(uuid), public.save_claim(uuid, text);
drop table if exists public.game_code_tries, public.game_codes;

-- 표는 밖에서 읽거나 고칠 수 없고, 아래 함수로만 씀
alter table public.game_saves enable row level security;
alter table public.game_saves_daily enable row level security;
alter table public.game_pass enable row level security;
revoke all on public.game_saves, public.game_saves_daily, public.game_pass from anon, authenticated;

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

-- 비밀번호 해시: pgcrypto의 bcrypt. 확장이 깔린 자리가 서버마다 다를 수 있어 찾아서 씀
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
do $do$
declare s text := (select n.nspname from pg_extension e join pg_namespace n on n.oid = e.extnamespace where e.extname = 'pgcrypto');
begin
  execute format('create or replace function public.pass_hash(p text) returns text language sql volatile set search_path = '''' as $f$ select %1$I.crypt(p, %1$I.gen_salt(''bf'', 8)) $f$', s);
  execute format('create or replace function public.pass_same(p text, h text) returns boolean language sql stable set search_path = '''' as $f$ select %1$I.crypt(p, h) = h $f$', s);
end $do$;

revoke execute on function public.save_num(jsonb, text, numeric), public.pass_hash(text), public.pass_same(text, text) from public, anon, authenticated;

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
drop table if exists public.coupon_tries; -- 시도한 횟수는 이제 game_tries에서 셈

-- reward에 쓸 수 있는 값: gold, pearls, bait(rare·epic·unique·boss), boost(강화 확률 배율), xp(베타 테스터 경험치 배율, 계속 적용), ship(이벤트 배, 준비 중), scale, shard, level, gear, enh, boat, rough
-- tester가 true면 받기 전에 한 번 묻고, 그 저장 데이터는 온라인 랭킹에서 빠짐

-- 표는 밖에서 읽거나 고칠 수 없고, 아래 함수로만 확인함
alter table public.coupons enable row level security;
alter table public.coupon_uses enable row level security;
revoke all on public.coupons, public.coupon_uses from anon, authenticated;

-- =====================================================================
-- 4. 주간 낚시 대회
-- =====================================================================
create table if not exists public.cup_players (
  week date not null, uid uuid not null, nick text not null, title text not null default '', cm numeric(9,1), at timestamptz, tries int not null default 0, primary key (week, uid));
create index if not exists cup_players_best on public.cup_players (week, cm desc nulls last, at, uid);
drop index if exists public.cup_players_order; -- tries: 끝까지 싸운 것으로 확인된 횟수 (이기든 지든). 중단하거나 시간이 지난 것은 빠짐
create table if not exists public.cup_tries (
  id uuid primary key default gen_random_uuid(), week date not null, day date not null, uid uuid not null, cm numeric(9,1) not null, at timestamptz not null default clock_timestamp(), win boolean);
create index if not exists cup_tries_who on public.cup_tries (uid, day);
alter table public.cup_tries add column if not exists done boolean; -- 참여 횟수에 들어갔는지
alter table public.cup_players enable row level security;
alter table public.cup_tries enable row level security;
revoke all on public.cup_players, public.cup_tries from anon, authenticated;

-- 한국 시각 새벽 5시에 날이 바뀌고, 월요일 새벽 5시에 새 대회가 열림
create or replace function public.cup_day() returns date language sql volatile set search_path = '' as $$ select ((public.g_now() at time zone 'Asia/Seoul') - interval '5 hours')::date $$;
create or replace function public.cup_week(d date) returns date language sql immutable set search_path = '' as $$ select d - (extract(isodow from d)::int - 1) $$;
create or replace function public.cup_ends(w date) returns bigint language sql stable set search_path = '' as $$ select (extract(epoch from ((w + 7) + time '05:00') at time zone 'Asia/Seoul') * 1000)::bigint $$;
-- 대상 어종: 20주마다 한 바퀴 (참다랑어, 비단잉어, 백상아리, 철갑상어, 엘라스모사우루스, 돌문어, 카리브디스, 가물치, 돗돔, 범고래, 푸른바다거북, 덩클레오스테우스, 황다랑어, 악어거북, 아스피도켈론, 연어, 대왕오징어, 잉어, 모사사우루스, 크라켄)
create or replace function public.cup_fish(w date) returns text language sql immutable set search_path = '' as $$
  select 'fish_' || (array[43,10,53,21,63,31,72,18,51,52,32,61,40,20,71,19,49,9,64,76])[1 + (((w - date '2026-12-28') / 7) % 20 + 20) % 20] $$;
-- 순위 보상 (진주). 게임의 CUP.prize와 같은 값. 1~3위 20, 상위 10% 15, 상위 50% 10 (4명 이상이면 4위까지는 늘 받음), 그 밖에 10번 이상 참여 5
create or replace function public.cup_prize(p_place bigint, p_total bigint, p_tries int) returns int language sql immutable set search_path = '' as $$
  select case when p_place <= least(3, p_total) then 20 when p_total >= 4 and p_place <= ceil(p_total * 0.1) then 15 when p_total >= 4 and p_place <= least(p_total, greatest(4, ceil(p_total * 0.5))) then 10 when p_tries >= 10 then 5 else 0 end $$;

-- 한 주의 순위: 참가자 수, 내 순위, 상위 10명
create or replace function public.cup_board(p_uid uuid, w date) returns jsonb language sql stable security definer set search_path = '' as $$
  with me as (select p.cm, p.at, p.tries from public.cup_players p where p.week = w and p.uid = p_uid)
  select jsonb_build_object('fish', public.cup_fish(w), 'total', (select count(*) from public.cup_players p where p.week = w and p.cm is not null),
    'tries', coalesce((select tries from me), 0),
    'me', (select jsonb_build_object('cm', m.cm, 'place', 1 + (select count(*) from public.cup_players p where p.week = w and (p.cm > m.cm or (p.cm = m.cm and (p.at, p.uid) < (m.at, p_uid))))) from me m where m.cm is not null),
    'top', coalesce((select jsonb_agg(jsonb_build_object('place', t.n, 'nick', t.nick, 'title', t.title, 'cm', t.cm, 'me', t.uid is not distinct from p_uid) order by t.n) from (
      select row_number() over (order by p.cm desc, p.at, p.uid) as n, p.nick, p.title, p.cm, p.uid from public.cup_players p where p.week = w and p.cm is not null order by p.cm desc, p.at, p.uid limit 10) t), '[]'::jsonb));
$$;

-- 끝난 대회를 오래된 주부터 빠짐없이 정산. 누군가 접속하면 저절로 실행되고, 한 번에 52주까지. 참가자가 없던 주도 끝난 것으로 적음
-- 상은 한 주에 한 사람이 하나만 (cup_awards). 낚시왕 칭호는 그다음 대회가 끝날 때까지이고, 늦게 정산해도 늘어나지 않음
create table if not exists public.cup_settled (week date primary key, at timestamptz not null default clock_timestamp());
create table if not exists public.cup_awards (week date not null, uid uuid not null, place bigint, total bigint not null, tries int not null, pearls int not null, at timestamptz not null default clock_timestamp(), primary key (week, uid));
alter table public.cup_settled enable row level security; alter table public.cup_awards enable row level security;
revoke all on public.cup_settled, public.cup_awards from anon, authenticated;
create or replace function public.cup_settle() returns void language plpgsql volatile security definer set search_path = '' as $$
declare w date; v_last date := public.cup_week(public.cup_day()) - 7; v_from date; v_now bigint := floor(extract(epoch from public.g_now()) * 1000);
begin
  if exists (select 1 from public.cup_settled s where s.week = v_last) and not exists (select 1 from public.cup_players p where p.week < v_last and not exists (select 1 from public.cup_settled s where s.week = p.week)) then return; end if;
  perform pg_advisory_xact_lock(73120274);
  select least(min(x.week), v_last) into v_from from (select min(p.week) as week from public.cup_players p where p.week <= v_last union all select min(s.week) from public.cup_settled s) x;
  for w in select d::date from generate_series(v_from, v_last, interval '7 days') d where not exists (select 1 from public.cup_settled s where s.week = d::date) order by 1 limit 52 loop
    insert into public.cup_settled (week) values (w) on conflict do nothing; if not found then continue; end if;
    insert into public.cup_awards (week, uid, place, total, tries, pearls)
      select w, t.uid, t.place, t.total, t.tries, t.pearl from (select x.*, public.cup_prize(coalesce(x.place, 1000000000), x.total, x.tries) as pearl from (
        select p.uid, p.tries, case when p.cm is not null then row_number() over (order by p.cm desc nulls last, p.at, p.uid) end as place, count(p.cm) over () as total from public.cup_players p where p.week = w) x) t where t.pearl > 0 on conflict do nothing;
    insert into public.game_mail (key, to_uid, title, body, reward, ends_at)
    select 'cup_' || w || '_' || a.uid, a.uid, case when a.place <= 3 then '낚시 대회 ' || a.place || '위를 축하합니다' when w = v_last then '지난주 낚시 대회 결과' else to_char(w, 'FMMM"월" FMDD"일"') || ' 낚시 대회 결과' end,
      case when a.place is null then '아쉽게 낚지는 못했지만 ' || a.tries || E'번이나 도전하셨습니다.\n다음 대회에서 다시 뵙겠습니다.'
        else (select f.name from public.rank_fish f where f.id = public.cup_fish(w)) || ' ' || case when p.cm >= 300 then round(p.cm / 100, 1) || ' m' else p.cm || ' cm' end || E'\n' || a.total || '명 가운데 ' || a.place || '위' || case when a.place <= 3 and public.cup_ends(w + 7) > v_now then E'\n\n이번 주 대회가 끝날 때까지 낚시왕 칭호를 달 수 있습니다.' else '' end end,
      jsonb_build_object('pearls', a.pearls) || case when a.place <= 3 and public.cup_ends(w + 7) > v_now then jsonb_build_object('title', 'king', 'until', public.cup_ends(w + 7)) else '{}'::jsonb end, clock_timestamp() + interval '30 days'
    from public.cup_awards a join public.cup_players p on p.week = a.week and p.uid = a.uid where a.week = w on conflict (key) do nothing;
    if w = v_last then update public.rank_players set title = '' where title = 'king'; end if;
  end loop;
end $$;

-- 관리: 이상한 기록 지우기 (닉네임을 바꿔서 실행)
--   delete from public.cup_players where nick = '지울닉네임' and week = public.cup_week(public.cup_day());

-- =====================================================================
-- 5. 유저 목록과 테스트 기록
-- =====================================================================
-- no: 게임 설정에 보이는 여섯 자리 선장 번호. 우편을 보내거나 칭호를 줄 때 이 번호로 찾음
-- sold·caught: 지금까지 번 골드와 낚은 수, sold0·caught0: 테스트가 시작된 뒤 처음 접속했을 때의 값 (순위는 그 차이로 매김)
-- days: 테스트 기간에 접속한 날 수, cheat: 개발자 기능을 쓴 기록, skip: 관리자가 선착순과 순위에서 뺀 계정
-- dev: 관리자가 개발자 모드를 허용한 계정. 게임의 설정에서 켤 수 있고, 켠 동안의 일은 서버에 저장되지 않음
create table if not exists public.game_players (
  uid uuid primary key, no int not null unique, nick text not null default '선장', lv int not null default 1,
  sold numeric not null default 0, caught int not null default 0, sold0 numeric, caught0 int, day date, days int not null default 0,
  cheat boolean not null default false, skip boolean not null default false,
  joined_at timestamptz not null default clock_timestamp(), seen_at timestamptz not null default clock_timestamp());
alter table public.game_players add column if not exists dev boolean not null default false;
alter table public.game_players add column if not exists tm_tag text; -- 테스터 모드(8배)를 켠 채 플레이한 마지막 설문 회차
alter table public.game_players add column if not exists fb_seen text; -- 의견함 안내 팝업을 보여 준 설문 회차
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

-- 테스트 상태: {"round": 몇 번째, "start": 시작한 시각, "end": 끝낸 시각}
create or replace function public.test_now() returns jsonb language sql stable security definer set search_path = '' as $$ select coalesce((select c.val from public.game_config c where c.key = 'test'), '{"round": 0}'::jsonb) $$;
create or replace function public.test_on() returns boolean language sql stable security definer set search_path = '' as $$ select (public.test_now()->>'start') is not null and (public.test_now()->>'end') is null $$;

revoke execute on function public.test_now(), public.test_on() from public, anon, authenticated;

-- =====================================================================
-- 6. 정식 기록 (v3): 재화와 진행은 모두 여기서 정함
-- =====================================================================
-- 게임은 '무엇을 하겠다'만 보내고, 값과 확률과 시각은 서버가 정함. 저장 데이터 전체를 덮어쓰는 길은 없음
-- 로그인: Supabase의 익명 로그인 (Authentication > Sign In / Providers > Allow anonymous sign-ins 를 켜야 함)
-- 목록의 test는 테스터 모드 (code/quest.js의 TEST와 같은 값). 정식 출시 때 "open"을 false로 바꿔 이 파일을 다시 실행하면 켜 둔 사람에게도 바로 적용되지 않고, 켜거나 이야기를 건너뛸 수도 없음
-- 아래 두 목록은 게임 파일(code/*.js, index.html)의 표에서 그대로 뽑은 것. 게임의 숫자를 바꾸면 여기도 함께 바꿀 것
create table if not exists public.game_cat (key text primary key, val jsonb not null);
create table if not exists public.game_fish (id text primary key, ord int not null, map text not null, tier int not null, grade int not null, depth text not null, req int not null, base int not null, price int not null, hp int not null, xp int not null, min numeric not null, max numeric not null, name text not null, icon text not null, img text not null);
insert into public.game_cat (key, val) values ('c', '{"test":{"open":true,"rate":8},"grades":["일반","고급","희귀","영웅","전설","보스"],"maps":[{"id":"lake","lv":1,"worth":14,"avg":47.18181818181818,"boss":"fish_11"},{"id":"river","lv":3,"worth":38,"avg":153.1818181818182,"boss":"fish_22"},{"id":"coral","lv":5,"worth":78,"avg":388.45454545454544,"boss":"fish_33"},{"id":"cobalt","lv":8,"worth":155,"avg":966.2727272727273,"boss":"fish_44"},{"id":"tempest","lv":12,"worth":280,"avg":2134.909090909091,"boss":"fish_55"},{"id":"volcano","lv":16,"worth":480,"avg":4408.454545454545,"boss":"fish_66"},{"id":"aurora","lv":20,"worth":760,"avg":8189.818181818182,"boss":"fish_77"}],"sizes":[{"k":"C","from":0,"p":34,"hp":0.85,"price":0.8,"xp":0.9},{"k":"B","from":0.3,"p":30,"hp":0.95,"price":0.95,"xp":1},{"k":"A","from":0.55,"p":20,"hp":1.05,"price":1.15,"xp":1.1},{"k":"S","from":0.75,"p":10.5,"hp":1.2,"price":1.45,"xp":1.25},{"k":"SS","from":0.88,"p":4.2,"hp":1.4,"price":2,"xp":1.6},{"k":"SSS","from":0.96,"p":1.3,"hp":1.7,"price":3,"xp":2.2}],"baits":{"basic":{"price":0,"qty":1,"boost":0,"inf":true},"rare":{"price":750,"qty":5,"boost":0.35},"epic":{"price":6000,"worth":40,"qty":5,"boost":0.85},"unique":{"price":9000,"worth":120,"qty":3,"boost":1.9},"boss":{"price":0,"qty":1,"boost":1,"gift":true}},"baitW":[0,0.3,0.7,1.5,3,5],"rest":[{"slots":2,"time":1,"cost":0},{"slots":3,"time":0.86,"cost":2000},{"slots":4,"time":0.74,"cost":15000},{"slots":5,"time":0.62,"cost":60000},{"slots":6,"time":0.5,"cost":250000}],"rough":[{"boss":1,"hp":1,"req":1,"gold":1,"xp":1,"luck":0,"calm":1},{"boss":1.6,"hp":4,"req":2.6,"gold":2.2,"xp":1.8,"luck":0.4,"calm":0.9},{"boss":2.7,"hp":14,"req":5.5,"gold":7,"xp":4.5,"luck":0.9,"calm":0.78,"bossHp":0.44,"bossReq":0.9}],"cook":[10000,10375,10875,11500,12250,13250],"power":{"knee":8,"early":0.0525,"late":0.1475},"shop":{"max":16,"safe":[11,15],"min":150,"odds":[[100,0,0],[100,0,0],[100,0,0],[100,0,0],[95,0,0],[90,0,0],[80,0,0],[70,0,0],[55,0,0],[40,0,0],[25,3,0],[18,0,1],[12,5,1],[9,6,2],[6,7,3],[4,0,5]],"fails":[0,0,0,0,10,10,10,10,10,10,19,19,19,19,29,34],"cost":{"rod_1":[150,150,150,150,150,170,180,180,190,190,190,200,200,200,210,320],"rod_2":[150,150,150,150,150,170,180,180,190,190,190,200,200,200,210,320],"rod_3":[150,150,150,150,150,170,180,180,190,190,190,200,200,200,210,320],"rod_4":[210,240,280,320,350,410,420,430,440,440,450,460,470,480,490,750],"rod_5":[690,810,940,1060,1200,1380,1410,1440,1470,1500,1540,1570,1600,1630,1660,2530],"rod_6":[2270,2660,3060,3480,3920,4520,4620,4720,4820,4920,5020,5120,5220,5320,5430,8280],"rod_7":[5330,6240,7190,8180,9210,10640,10870,11110,11340,11580,11820,12050,12290,12530,12760,19480],"rod_8":[8520,9980,11510,13090,14730,17010,17390,17770,18150,18530,18900,19280,19660,20040,20420,31170],"rod_9":[16510,19340,22290,25360,28540,32970,33700,34430,35160,35900,36630,37360,38090,38830,39560,60390],"rod_10":[37290,43680,50340,57260,64450,74440,76090,77750,79400,81050,82710,84360,86020,87670,89320,136370],"reel_1":[150,150,150,150,150,170,180,180,190,190,190,200,200,200,210,320],"reel_2":[150,150,150,150,150,170,180,180,190,190,190,200,200,200,210,320],"reel_3":[150,150,150,150,150,170,180,180,190,190,190,200,200,200,210,320],"reel_4":[190,220,250,290,320,370,380,390,400,410,410,420,430,440,450,680],"reel_5":[610,720,830,940,1060,1220,1250,1280,1300,1330,1360,1390,1410,1440,1470,2240],"reel_6":[2030,2380,2740,3110,3500,4040,4130,4220,4310,4400,4490,4580,4670,4760,4850,7400],"reel_7":[4800,5620,6470,7360,8290,9570,9780,10000,10210,10420,10630,10850,11060,11270,11490,17530],"reel_8":[7730,9050,10430,11860,13350,15420,15760,16100,16450,16790,17130,17480,17820,18160,18500,28250],"reel_9":[14920,17470,20140,22910,25780,29780,30440,31100,31760,32420,33080,33750,34410,35070,35730,54540],"reel_10":[34620,40560,46740,53170,59850,69120,70660,72190,73730,75260,76800,78340,79870,81410,82940,126630],"line_1":[150,150,150,150,150,170,180,180,190,190,190,200,200,200,210,320],"line_2":[150,150,150,150,150,170,180,180,190,190,190,200,200,200,210,320],"line_3":[150,150,150,150,150,170,180,180,190,190,190,200,200,200,210,320],"line_4":[170,200,230,260,290,330,340,350,350,360,370,380,380,390,400,610],"line_5":[560,660,760,860,970,1120,1140,1170,1190,1220,1240,1270,1290,1320,1340,2050],"line_6":[1810,2120,2450,2780,3130,3610,3690,3770,3860,3940,4020,4100,4180,4260,4340,6620],"line_7":[4260,4990,5760,6550,7370,8510,8700,8890,9080,9270,9450,9640,9830,10020,10210,15590],"line_8":[6930,8110,9350,10640,11970,13830,14130,14440,14750,15050,15360,15670,15980,16280,16590,25330],"line_9":[13320,15600,17980,20450,23020,26590,27180,27770,28360,28950,29540,30130,30720,31310,31900,48700],"line_10":[29300,34320,39550,44990,50640,58490,59790,61090,62390,63690,64990,66290,67580,68880,70180,107150]}},"inherit":6,"tow":{"fee":10,"debt":10},"items":{"rod_1":{"cat":"rods","n":1,"price":0,"power":4},"rod_2":{"cat":"rods","n":2,"price":240,"power":6},"rod_3":{"cat":"rods","n":3,"price":1300,"power":10.5},"rod_4":{"cat":"rods","n":4,"price":7500,"power":17},"rod_5":{"cat":"rods","n":5,"price":26000,"power":27},"rod_6":{"cat":"rods","n":6,"price":85000,"power":42},"rod_7":{"cat":"rods","n":7,"price":200000,"power":65},"rod_8":{"cat":"rods","n":8,"price":480000,"forge":320000,"power":100},"rod_9":{"cat":"rods","n":9,"price":1250000,"forge":620000,"power":152.5},"rod_10":{"cat":"rods","n":10,"price":3000000,"forge":1400000,"power":230},"rod_11":{"cat":"rods","n":11,"price":0,"power":370,"set":"storm"},"rod_12":{"cat":"rods","n":12,"price":0,"power":420,"set":"abyss"},"rod_13":{"cat":"rods","n":13,"price":0,"power":410,"set":"light"},"reel_1":{"cat":"reels","n":1,"price":0,"aspd":6,"pull":10},"reel_2":{"cat":"reels","n":2,"price":210,"aspd":6.6,"pull":17},"reel_3":{"cat":"reels","n":3,"price":1150,"aspd":7.2,"pull":27},"reel_4":{"cat":"reels","n":4,"price":6800,"aspd":7.8,"pull":40},"reel_5":{"cat":"reels","n":5,"price":23000,"aspd":8.4,"pull":59},"reel_6":{"cat":"reels","n":6,"price":76000,"aspd":9,"pull":84},"reel_7":{"cat":"reels","n":7,"price":180000,"aspd":9.6,"pull":120},"reel_8":{"cat":"reels","n":8,"price":430000,"forge":290000,"aspd":10.4,"pull":171},"reel_9":{"cat":"reels","n":9,"price":1100000,"forge":560000,"aspd":11.2,"pull":242},"reel_10":{"cat":"reels","n":10,"price":2700000,"forge":1300000,"aspd":12,"pull":339},"reel_11":{"cat":"reels","n":11,"price":0,"aspd":18,"pull":580,"set":"storm"},"reel_12":{"cat":"reels","n":12,"price":0,"aspd":17.7,"pull":620,"set":"abyss"},"reel_13":{"cat":"reels","n":13,"price":0,"aspd":19.5,"pull":680,"set":"light"},"line_1":{"cat":"lines","n":1,"price":0,"tension":0,"maxDist":75},"line_2":{"cat":"lines","n":2,"price":180,"tension":6,"maxDist":95},"line_3":{"cat":"lines","n":3,"price":1000,"tension":12,"maxDist":120},"line_4":{"cat":"lines","n":4,"price":6000,"tension":18,"maxDist":145},"line_5":{"cat":"lines","n":5,"price":21000,"tension":24,"maxDist":175},"line_6":{"cat":"lines","n":6,"price":68000,"tension":30,"maxDist":215},"line_7":{"cat":"lines","n":7,"price":160000,"tension":36,"maxDist":260},"line_8":{"cat":"lines","n":8,"price":380000,"forge":260000,"tension":42,"maxDist":320},"line_9":{"cat":"lines","n":9,"price":1000000,"forge":500000,"tension":48,"maxDist":390},"line_10":{"cat":"lines","n":10,"price":2400000,"forge":1100000,"tension":54,"maxDist":490},"line_11":{"cat":"lines","n":11,"price":0,"tension":75,"maxDist":750,"set":"storm"},"line_12":{"cat":"lines","n":12,"price":0,"tension":70,"maxDist":780,"set":"abyss"},"line_13":{"cat":"lines","n":13,"price":0,"tension":73,"maxDist":850,"set":"light"},"boat_1":{"cat":"boats","n":1,"price":0,"cargo":8},"boat_2":{"cat":"boats","n":2,"price":400,"cargo":12},"boat_3":{"cat":"boats","n":3,"price":2200,"cargo":16},"boat_4":{"cat":"boats","n":4,"price":10000,"cargo":22},"boat_5":{"cat":"boats","n":5,"price":40000,"cargo":30},"boat_6":{"cat":"boats","n":6,"price":140000,"cargo":42},"boat_7":{"cat":"boats","n":7,"price":380000,"cargo":56},"boat_8":{"cat":"boats","n":8,"price":1100000,"cargo":80},"earrings_1":{"cat":"earrings","n":1,"price":30,"tier":1,"base":5},"earrings_2":{"cat":"earrings","n":2,"price":80,"tier":2,"base":10},"earrings_3":{"cat":"earrings","n":3,"price":150,"tier":3,"base":15},"necklaces_1":{"cat":"necklaces","n":1,"price":30,"tier":1,"base":4},"necklaces_2":{"cat":"necklaces","n":2,"price":80,"tier":2,"base":8},"necklaces_3":{"cat":"necklaces","n":3,"price":150,"tier":3,"base":12},"bracelets_1":{"cat":"bracelets","n":1,"price":30,"tier":1,"base":10},"bracelets_2":{"cat":"bracelets","n":2,"price":80,"tier":2,"base":20},"bracelets_3":{"cat":"bracelets","n":3,"price":150,"tier":3,"base":30}},"sets":{"storm":{"boss":"tempest","two":{"calm":0.88},"three":{"calm":0.75,"aim":1.2}},"abyss":{"boss":"volcano","two":{"crit":0.3},"three":{"crit":0.3,"aspd":0.65,"dmg":1.5384615384615383}},"light":{"boss":"aurora","two":{"aspd":1.1,"dmg":0.9454545454545454},"three":{"aspd":1.2,"dmg":0.8750000000000001,"over":40}}},"caps":{"char_sera":{"price":0,"crit":0,"critDmg":0},"char_kai":{"price":0,"crit":0,"critDmg":0},"char_rose":{"price":300,"crit":0,"critDmg":0.4},"char_ren":{"price":300,"crit":0.1,"critDmg":0}},"need":[200,570,1100,2400,4300,5900,7800,9900,12000,14000,17000,19000,22000,26000,30000,34000,41000,48000,57000,66000,70000,75000,79000,83000,88000,92000,97000,100000,110000,110000,120000,130000,140000,150000,160000,170000,180000,190000,210000,220000,240000,250000,270000,280000,300000,320000,340000,360000,380000,400000],"rate":{"gold":1,"xp":1,"sell":1.1},"buyLv":{"gear":[1,1,2,4,6,9,12,15,18,22],"boats":[1,1,3,5,8,11,14,17]},"level":{"fish":8,"every":5,"pearl":10,"pearlTop":30},"points":{"crit":{"step":1,"max":10},"critDmg":{"step":3,"max":10},"hand":{"step":2,"max":10},"luck":{"step":3,"max":10},"trade":{"step":1,"max":10}},"daily":[{"id":"d1","ev":"catch","n":10},{"id":"d2","ev":"combo","n":30,"top":1},{"id":"d3","ev":"rankA","n":3},{"id":"d4","ev":"counter","n":5},{"id":"d5","ev":"perfect","n":3},{"id":"d6","ev":"spot","n":5},{"id":"d7","ev":"rare","n":4,"lv":3},{"id":"d8","ev":"sushi","n":1,"lv":2},{"id":"d9","ev":"forge","n":3,"lv":4},{"id":"d10","ev":"guard","n":3,"lv":5},{"id":"d11","ev":"feed","n":3,"lv":5}],"dailyR":{"fish":6,"bait":["rare",3],"bait2":["epic",2],"lv2":12,"pearl":3},"weekly":[[{"id":"w1","ev":"catch","n":60,"p":5},{"id":"w2","ev":"sell","n":50,"p":5}],[{"id":"w3","ev":"rankS","n":6,"p":5},{"id":"w4","ev":"hero","n":10,"p":5},{"id":"w5","ev":"counter","n":40,"p":5}],[{"id":"w6","ev":"boss","n":3,"p":10},{"id":"w7","ev":"roughBoss","n":2,"p":10,"rough":1},{"id":"w8","ev":"sig","n":4,"p":10}]],"weeklyR":{"fish":25,"bait":["unique",2],"shard":1,"pearl":10},"pearl":{"day":32,"farm":4,"all":40,"grade":[null,null,null,{"p":0.35,"n":[[1,0.8],[2,0.2]]},{"p":0.85,"n":[[1,0.25],[2,0.55],[3,0.2]]},{"p":0.9,"n":[[2,0.3],[3,0.5],[4,0.2]]}],"sea":[0.35,0.45,0.55,0.65,0.8,0.9,1],"rough":[1,1.5,2],"many":[1,1,2],"top":3,"low":0.25},"craft":{"storm":{"maps":5,"scale":1,"shard":8,"gold":3000000,"pearl":40},"abyss":{"maps":6,"scale":1,"shard":12,"gold":5000000,"pearl":40,"from":"storm"},"light":{"maps":7,"scale":2,"shard":16,"gold":8000000,"pearl":50,"from":"abyss"}},"loss":0,"pforge":{"max":9,"safe":[3,6,8],"accRate":4,"boss":{"top":2},"acc":{"top":1.7},"odds":[[100,0,0],[90,0,0],[75,0,0],[55,0,0],[35,4,0],[22,5,1],[14,0,2],[8,6,3],[5,0,5]],"fails":[0,4,7,10,14,19,24,29,34],"gold":[50000,60000,65000,70000,72000,73000,74000,75000,76000],"gate":{"at":[4,6,8],"boss":[25,65,200],"acc":[4,11,31]}},"repair":{"times":2},"amulet":{"gold":100000,"week":3},"drop":{"scale":[0,1,3],"shard":[0,3,5],"big":{"S":1,"SS":1,"SSS":2}},"skill":{"lake":0.1,"river":0.15,"coral":0.15,"cobalt":0.15,"tempest":0,"volcano":0,"aurora":0},"school":{"stock":[5,7],"fresh":3,"luck":0.4},"today":{"top":4,"gold":1.3,"boss":2,"bossRough":1.4},"farm":{"lv":5,"slots":3,"cost":[0,0,0,45000,130000,350000,800000,1600000],"meal":8,"boost":1.5,"sell":0.8,"hours":[32,32,64,112,160,0],"bead":[1,1,3,6,10,0],"sea":[1,1,1.2,1.2,1.4,1.4,1.6],"pearl":[0,0,0,1,2,0],"shop":{"egg":{"id":"egg","egg":1,"bead":30},"amulet":{"id":"amulet","amulet":1,"bead":15,"week":3},"rare":{"id":"rare","bait":"rare","n":5,"bead":3},"unique":{"id":"unique","bait":"unique","n":1,"bead":8},"boss":{"id":"boss","bait":"boss","n":1,"bead":20,"week":1}}},"pet":{"star":5,"sure":20,"back":10,"first":4,"every":10},"pets":[{"id":"shark","rate":60,"dmg":[4,5,6,7,8]},{"id":"whale","rate":30,"dmg":[3,3.5,4,4.5,5],"line":[2,2.5,3,3.5,4]},{"id":"dragon","rate":10,"dmg":[3,3.5,4,4.5,5],"luck":[1.3,1.325,1.35,1.375,1.4],"hold":[1.1,1.125,1.15,1.175,1.2]}],"titles":[{"id":"catch","n":[100,500,1500,3000,6000]},{"id":"big","n":[1,10,40,120,250]},{"id":"dex","n":[11,33,55,70,77]},{"id":"boss","n":[1,10,50,150,400]},{"id":"smith","n":[[3,10000],[5,100000],[10,1000000],[13,10000000],[16,50000000]]},{"id":"cook","n":[10,100,300,700,1500]},{"id":"grow","n":[1,10,30,100,200]}],"cup":{"lv":5,"tries":5,"hp":1.6,"gear":{"lake":[2,0],"river":[3,4],"coral":[5,0],"cobalt":[6,4],"tempest":[7,6],"volcano":[9,0],"aurora":[10,0]}},"flow":{"easy":2.2,"hp":0.92,"edge":1.25,"rough":0.3,"last":[0,0.8,1.1,1.3,1.6,1.9]},"counter":[0.06,0.06,0.05,0.035,0.025,0.012],"chain":[1,1,1,2,3,3],"story":[{"id":"1-1","map":"lake","goal":["total",3],"g":60,"p":0,"b":null,"at":0,"pages":[]},{"id":"1-2","map":"lake","goal":["own",1],"g":120,"p":0,"b":["rare",5],"at":0,"pages":[]},{"id":"1-3","map":"lake","goal":["letter",1,"l1"],"g":100,"p":0,"b":null,"at":0,"pages":[]},{"id":"1-4","map":"lake","goal":["kind",5,"lake"],"g":170,"p":0,"b":["rare",3],"at":0,"pages":[]},{"id":"1-5","map":"lake","goal":["boss",1,"lake"],"g":350,"p":10,"b":null,"at":0,"pages":["lake"]},{"id":"1-6","map":"lake","goal":["letter",1,"l2"],"g":180,"p":0,"b":["rare",5],"at":0,"pages":[]},{"id":"2-1","map":"river","goal":["kind",4,"river"],"g":510,"p":0,"b":null,"at":1,"pages":[]},{"id":"2-2","map":"river","goal":["forge",3],"g":770,"p":0,"b":["rare",5],"at":0,"pages":[]},{"id":"2-3","map":"river","goal":["letter",1,"l3"],"g":640,"p":0,"b":null,"at":0,"pages":[]},{"id":"2-4","map":"river","goal":["kind",8,"river"],"g":1100,"p":0,"b":["rare",5],"at":0,"pages":[]},{"id":"2-5","map":"river","goal":["boss",1,"river"],"g":2200,"p":10,"b":null,"at":0,"pages":["river"]},{"id":"2-6","map":"river","goal":["letter",1,"l4"],"g":1200,"p":0,"b":["rare",5],"at":0,"pages":[]},{"id":"3-1","map":"coral","goal":["kind",5,"coral"],"g":2900,"p":0,"b":null,"at":0,"pages":[]},{"id":"3-2","map":"coral","goal":["rest",2],"g":4300,"p":0,"b":["epic",2],"at":0,"pages":[]},{"id":"3-3","map":"coral","goal":["letter",1,"l5"],"g":3600,"p":0,"b":null,"at":0,"pages":[]},{"id":"3-4","map":"coral","goal":["rankS",5],"g":6100,"p":0,"b":["epic",2],"at":0,"pages":[]},{"id":"3-5","map":"coral","goal":["boss",1,"coral"],"g":13000,"p":10,"b":null,"at":0,"pages":["coral"]},{"id":"3-6","map":"coral","goal":["letter",1,"l6"],"g":6500,"p":0,"b":["epic",3],"at":0,"pages":[]},{"id":"4-1","map":"cobalt","goal":["kind",5,"cobalt"],"g":8800,"p":0,"b":null,"at":1,"pages":[]},{"id":"4-2","map":"cobalt","goal":["rough",1],"g":13000,"p":0,"b":null,"at":0,"pages":[]},{"id":"4-3","map":"cobalt","goal":["letter",1,"l7"],"g":11000,"p":0,"b":["epic",3],"at":0,"pages":[]},{"id":"4-4","map":"cobalt","goal":["kind",8,"cobalt"],"g":19000,"p":0,"b":["epic",3],"at":0,"pages":[]},{"id":"4-5","map":"cobalt","goal":["boss",1,"cobalt"],"g":38000,"p":10,"b":null,"at":0,"pages":["cobalt"]},{"id":"4-6","map":"cobalt","goal":["letter",1,"l8"],"g":20000,"p":0,"b":["epic",3],"at":0,"pages":[]},{"id":"5-1","map":"tempest","goal":["kind",5,"tempest"],"g":21000,"p":0,"b":null,"at":0,"pages":[]},{"id":"5-2","map":"tempest","goal":["rankS",10],"g":31000,"p":0,"b":["epic",5],"at":0,"pages":[]},{"id":"5-3","map":"tempest","goal":["letter",1,"l9"],"g":26000,"p":0,"b":null,"at":0,"pages":[]},{"id":"5-4","map":"tempest","goal":["kind",8,"tempest"],"g":44000,"p":0,"b":["epic",5],"at":0,"pages":[]},{"id":"5-5","map":"tempest","goal":["boss",1,"tempest"],"g":91000,"p":10,"b":null,"at":0,"pages":["tempest"]},{"id":"5-6","map":"tempest","goal":["letter",1,"l10"],"g":47000,"p":0,"b":["epic",5],"at":0,"pages":[]},{"id":"6-1","map":"volcano","goal":["kind",5,"volcano"],"g":45000,"p":0,"b":null,"at":1,"pages":[]},{"id":"6-2","map":"volcano","goal":["kind",8,"volcano"],"g":67000,"p":0,"b":["epic",5],"at":0,"pages":[]},{"id":"6-3","map":"volcano","goal":["letter",1,"l11"],"g":56000,"p":0,"b":null,"at":0,"pages":[]},{"id":"6-4","map":"volcano","goal":["forge",7],"g":95000,"p":0,"b":["epic",5],"at":0,"pages":[]},{"id":"6-5","map":"volcano","goal":["boss",1,"volcano"],"g":200000,"p":10,"b":null,"at":0,"pages":["volcano"]},{"id":"6-6","map":"volcano","goal":["letter",1,"l12"],"g":100000,"p":0,"b":["unique",2],"at":0,"pages":[]},{"id":"7-1","map":"aurora","goal":["kind",5,"aurora"],"g":170000,"p":0,"b":null,"at":1,"pages":[]},{"id":"7-2","map":"aurora","goal":["letter",1,"l13"],"g":140000,"p":0,"b":null,"at":0,"pages":[]},{"id":"7-3","map":"aurora","goal":["dex",60],"g":270000,"p":0,"b":["epic",5],"at":0,"pages":[]},{"id":"7-4","map":"aurora","goal":["letter",1,"l14"],"g":140000,"p":0,"b":["unique",3],"at":0,"pages":[]},{"id":"7-5","map":"aurora","goal":["rest",4],"g":310000,"p":0,"b":null,"at":0,"pages":[]},{"id":"7-6","map":"aurora","goal":["boss",1,"aurora"],"g":680000,"p":10,"b":null,"at":0,"pages":["aurora","chart"]}],"new":{"era":-1,"level":1,"xp":0,"gold":120,"currentMapId":"lake","captainId":"char_sera","captains":["char_sera","char_kai"],"owned":{"rods":["rod_1"],"reels":["reel_1"],"lines":["line_1"],"boats":["boat_1"],"earrings":[],"necklaces":[],"bracelets":[]},"equipped":{"rods":"rod_1","reels":"reel_1","lines":"line_1","boats":"boat_1","earrings":null,"necklaces":null,"bracelets":null},"pearls":0,"pearlLog":{},"cheat":false,"enhancements":{"rods":{},"reels":{},"lines":{},"earrings":{},"necklaces":{},"bracelets":{}},"broken":{"rods":{},"reels":{},"lines":{},"earrings":{},"necklaces":{},"bracelets":{}},"brokenAt":{},"forgeFever":{},"maxEnh":{},"pearlGate":{},"forgeVer":3,"inherit":{},"pearlDue":0,"towDebt":0,"points":{},"ptWeek":"","ptVer":2,"storyVer":2,"story":0,"heard":0,"pages":[],"letters":[],"coupons":{},"couponVer":2,"quest":{"day":"","daily":[],"dayAll":0,"week":"","weekly":[],"weekAll":0,"pearl":0,"farm":0,"free":0},"mats":{"scale":{},"shard":{}},"pity":{},"amulet":0,"roughOpen":{},"roughSel":{},"roughVer":3,"baits":{"basic":999,"rare":0,"epic":0,"unique":0,"boss":0},"forgeBoost":0,"xpBoost":1,"useBoost":true,"gifts":{},"equippedBait":"basic","cargo":[],"restaurantTier":1,"cookingJobs":[],"dex":{},"farm":{"v":3,"open":3,"pens":[null,null,null,null,null,null,null,null],"beads":0,"clock":0,"week":"","buy":{},"pet":null,"stars":{},"eggs":0,"opened":0,"miss":0,"gift":0,"freed":0},"titles":[],"title":"","king":0,"rec":{"v":1,"big":0,"grown":0,"cook":0,"forge":0,"top":0,"sold":0},"mail":{},"testMode":false,"sizeVersion":3,"tutorialVer":0,"lesson":0,"legendCaught":0,"gfx":"high","noFlash":false,"calmCam":false,"forgeSkip":false,"vol":[70,70],"vfxAlpha":100,"devMode":false}}') on conflict (key) do update set val = excluded.val;
insert into public.game_fish as f select r.* from jsonb_populate_recordset(null::public.game_fish, '[{"id":"fish_1","ord":0,"map":"lake","tier":0,"grade":0,"depth":"shallow","req":17,"base":30,"price":30,"hp":143,"xp":28,"min":2.5,"max":4.5,"name":"송사리","icon":"🐟","img":"./img/fish/fish_1_1.png"},{"id":"fish_2","ord":1,"map":"lake","tier":0,"grade":0,"depth":"shallow","req":19,"base":33,"price":33,"hp":143,"xp":29,"min":8,"max":17,"name":"피라미","icon":"🐟","img":"./img/fish/fish_1_2.png"},{"id":"fish_3","ord":2,"map":"lake","tier":0,"grade":0,"depth":"shallow","req":21,"base":36,"price":36,"hp":143,"xp":31,"min":15,"max":45,"name":"붕어","icon":"🐟","img":"./img/fish/fish_1_3.png"},{"id":"fish_4","ord":3,"map":"lake","tier":0,"grade":0,"depth":"shallow","req":23,"base":40,"price":40,"hp":143,"xp":33,"min":8,"max":20,"name":"미꾸라지","icon":"🐟","img":"./img/fish/fish_1_4.png"},{"id":"fish_5","ord":4,"map":"lake","tier":0,"grade":1,"depth":"mid","req":24,"base":42,"price":42,"hp":190,"xp":34,"min":6,"max":15,"name":"민물가재","icon":"🦞","img":"./img/fish/fish_1_5.png"},{"id":"fish_6","ord":5,"map":"lake","tier":0,"grade":1,"depth":"mid","req":26,"base":45,"price":45,"hp":190,"xp":35,"min":10,"max":30,"name":"블루길","icon":"🐠","img":"./img/fish/fish_1_6.png"},{"id":"fish_7","ord":6,"map":"lake","tier":0,"grade":1,"depth":"mid","req":28,"base":49,"price":49,"hp":190,"xp":37,"min":20,"max":60,"name":"배스","icon":"🐟","img":"./img/fish/fish_1_7.png"},{"id":"fish_8","ord":7,"map":"lake","tier":0,"grade":2,"depth":"deep","req":30,"base":53,"price":53,"hp":253,"xp":39,"min":15,"max":35,"name":"자라","icon":"🐢","img":"./img/fish/fish_1_8.png"},{"id":"fish_9","ord":8,"map":"lake","tier":0,"grade":2,"depth":"deep","req":32,"base":57,"price":57,"hp":253,"xp":41,"min":35,"max":100,"name":"잉어","icon":"🐠","img":"./img/fish/fish_1_9.png"},{"id":"fish_10","ord":9,"map":"lake","tier":0,"grade":3,"depth":"deep","req":34,"base":61,"price":61,"hp":348,"xp":42,"min":30,"max":85,"name":"비단잉어","icon":"✨","img":"./img/fish/fish_1_10.png"},{"id":"fish_11","ord":10,"map":"lake","tier":0,"grade":5,"depth":"deep","req":40,"base":73,"price":183,"hp":824,"xp":47,"min":90,"max":150,"name":"황금 대왕잉어","icon":"👑","img":"./img/fish/fish_1_11.png"},{"id":"fish_12","ord":11,"map":"river","tier":1,"grade":0,"depth":"shallow","req":50,"base":85,"price":85,"hp":428,"xp":52,"min":12,"max":28,"name":"은어","icon":"🐟","img":"./img/fish/fish_2_1.png"},{"id":"fish_13","ord":12,"map":"river","tier":1,"grade":0,"depth":"shallow","req":56,"base":97,"price":97,"hp":428,"xp":56,"min":10,"max":27,"name":"꺽지","icon":"🐟","img":"./img/fish/fish_2_2.png"},{"id":"fish_14","ord":13,"map":"river","tier":1,"grade":0,"depth":"shallow","req":62,"base":110,"price":110,"hp":428,"xp":60,"min":30,"max":100,"name":"메기","icon":"🐋","img":"./img/fish/fish_2_3.png"},{"id":"fish_15","ord":14,"map":"river","tier":1,"grade":1,"depth":"shallow","req":68,"base":123,"price":123,"hp":570,"xp":65,"min":25,"max":75,"name":"무지개송어","icon":"🐠","img":"./img/fish/fish_2_4.png"},{"id":"fish_16","ord":15,"map":"river","tier":1,"grade":1,"depth":"mid","req":73,"base":134,"price":134,"hp":570,"xp":68,"min":20,"max":60,"name":"쏘가리","icon":"🐠","img":"./img/fish/fish_2_5.png"},{"id":"fish_17","ord":16,"map":"river","tier":1,"grade":1,"depth":"mid","req":79,"base":148,"price":148,"hp":570,"xp":72,"min":40,"max":100,"name":"민물장어","icon":"🐍","img":"./img/fish/fish_2_6.png"},{"id":"fish_18","ord":17,"map":"river","tier":1,"grade":2,"depth":"mid","req":85,"base":163,"price":163,"hp":760,"xp":76,"min":35,"max":90,"name":"가물치","icon":"🐊","img":"./img/fish/fish_2_7.png"},{"id":"fish_19","ord":18,"map":"river","tier":1,"grade":2,"depth":"deep","req":91,"base":178,"price":178,"hp":760,"xp":81,"min":55,"max":100,"name":"연어","icon":"🐟","img":"./img/fish/fish_2_8.png"},{"id":"fish_20","ord":19,"map":"river","tier":1,"grade":3,"depth":"deep","req":96,"base":190,"price":190,"hp":1045,"xp":84,"min":40,"max":80,"name":"악어거북","icon":"🐢","img":"./img/fish/fish_2_9.png"},{"id":"fish_21","ord":20,"map":"river","tier":1,"grade":3,"depth":"deep","req":102,"base":206,"price":206,"hp":1045,"xp":88,"min":80,"max":250,"name":"철갑상어","icon":"🦈","img":"./img/fish/fish_2_10.png"},{"id":"fish_22","ord":21,"map":"river","tier":1,"grade":5,"depth":"deep","req":119,"base":251,"price":628,"hp":2471,"xp":99,"min":200,"max":300,"name":"에메랄드 피라루쿠","icon":"👑","img":"./img/fish/fish_2_11.png"},{"id":"fish_23","ord":22,"map":"coral","tier":2,"grade":0,"depth":"shallow","req":112,"base":209,"price":209,"hp":950,"xp":89,"min":12,"max":25,"name":"정어리","icon":"🐟","img":"./img/fish/fish_3_1.png"},{"id":"fish_24","ord":23,"map":"coral","tier":2,"grade":0,"depth":"shallow","req":125,"base":241,"price":241,"hp":950,"xp":97,"min":20,"max":50,"name":"고등어","icon":"🐟","img":"./img/fish/fish_3_2.png"},{"id":"fish_25","ord":24,"map":"coral","tier":2,"grade":0,"depth":"shallow","req":138,"base":274,"price":274,"hp":950,"xp":104,"min":20,"max":60,"name":"우럭","icon":"🐟","img":"./img/fish/fish_3_3.png"},{"id":"fish_26","ord":25,"map":"coral","tier":2,"grade":0,"depth":"shallow","req":150,"base":306,"price":306,"hp":950,"xp":112,"min":30,"max":100,"name":"광어","icon":"🐟","img":"./img/fish/fish_3_4.png"},{"id":"fish_27","ord":26,"map":"coral","tier":2,"grade":1,"depth":"mid","req":163,"base":341,"price":341,"hp":1267,"xp":119,"min":15,"max":50,"name":"무늬오징어","icon":"🦑","img":"./img/fish/fish_3_5.png"},{"id":"fish_28","ord":27,"map":"coral","tier":2,"grade":1,"depth":"mid","req":176,"base":377,"price":377,"hp":1267,"xp":127,"min":10,"max":22,"name":"꽃게","icon":"🦀","img":"./img/fish/fish_3_6.png"},{"id":"fish_29","ord":28,"map":"coral","tier":2,"grade":1,"depth":"mid","req":189,"base":414,"price":414,"hp":1267,"xp":134,"min":30,"max":100,"name":"참돔","icon":"🐠","img":"./img/fish/fish_3_7.png"},{"id":"fish_30","ord":29,"map":"coral","tier":2,"grade":2,"depth":"deep","req":202,"base":452,"price":452,"hp":1690,"xp":141,"min":45,"max":110,"name":"대구","icon":"🐟","img":"./img/fish/fish_3_8.png"},{"id":"fish_31","ord":30,"map":"coral","tier":2,"grade":2,"depth":"deep","req":214,"base":488,"price":488,"hp":1690,"xp":148,"min":40,"max":130,"name":"돌문어","icon":"🐙","img":"./img/fish/fish_3_9.png"},{"id":"fish_32","ord":31,"map":"coral","tier":2,"grade":3,"depth":"deep","req":227,"base":527,"price":527,"hp":2323,"xp":155,"min":70,"max":120,"name":"푸른바다거북","icon":"🐢","img":"./img/fish/fish_3_10.png"},{"id":"fish_33","ord":32,"map":"coral","tier":2,"grade":5,"depth":"deep","req":264,"base":644,"price":1610,"hp":5491,"xp":174,"min":180,"max":270,"name":"산호 대왕바리","icon":"👑","img":"./img/fish/fish_3_11.png"},{"id":"fish_34","ord":33,"map":"cobalt","tier":3,"grade":0,"depth":"shallow","req":248,"base":512,"price":512,"hp":2109,"xp":152,"min":18,"max":40,"name":"날치","icon":"🐟","img":"./img/fish/fish_4_1.png"},{"id":"fish_35","ord":34,"map":"cobalt","tier":3,"grade":0,"depth":"shallow","req":277,"base":593,"price":593,"hp":2109,"xp":166,"min":45,"max":120,"name":"방어","icon":"🐟","img":"./img/fish/fish_4_2.png"},{"id":"fish_36","ord":35,"map":"cobalt","tier":3,"grade":0,"depth":"shallow","req":305,"base":674,"price":674,"hp":2109,"xp":179,"min":40,"max":100,"name":"가다랑어","icon":"🐟","img":"./img/fish/fish_4_3.png"},{"id":"fish_37","ord":36,"map":"cobalt","tier":3,"grade":1,"depth":"shallow","req":334,"base":761,"price":761,"hp":2812,"xp":193,"min":60,"max":180,"name":"만새기","icon":"🐠","img":"./img/fish/fish_4_4.png"},{"id":"fish_38","ord":37,"map":"cobalt","tier":3,"grade":1,"depth":"mid","req":362,"base":847,"price":847,"hp":2812,"xp":206,"min":100,"max":300,"name":"개복치","icon":"🐡","img":"./img/fish/fish_4_5.png"},{"id":"fish_39","ord":38,"map":"cobalt","tier":3,"grade":1,"depth":"mid","req":391,"base":939,"price":939,"hp":2812,"xp":219,"min":300,"max":650,"name":"쥐가오리(만타레이)","icon":"🛸","img":"./img/fish/fish_4_6.png"},{"id":"fish_40","ord":39,"map":"cobalt","tier":3,"grade":2,"depth":"mid","req":419,"base":1029,"price":1029,"hp":3749,"xp":231,"min":80,"max":210,"name":"황다랑어","icon":"🐟","img":"./img/fish/fish_4_7.png"},{"id":"fish_41","ord":40,"map":"cobalt","tier":3,"grade":2,"depth":"deep","req":447,"base":1122,"price":1122,"hp":3749,"xp":243,"min":40,"max":130,"name":"다금바리","icon":"🐠","img":"./img/fish/fish_4_8.png"},{"id":"fish_43","ord":41,"map":"cobalt","tier":3,"grade":3,"depth":"deep","req":476,"base":1221,"price":1221,"hp":5155,"xp":256,"min":130,"max":300,"name":"참다랑어","icon":"🐟","img":"./img/fish/fish_4_10.png"},{"id":"fish_51","ord":42,"map":"cobalt","tier":3,"grade":3,"depth":"deep","req":504,"base":1318,"price":1318,"hp":5155,"xp":268,"min":100,"max":200,"name":"돗돔","icon":"🐟","img":"./img/fish/fish_5_7.png"},{"id":"fish_44","ord":43,"map":"cobalt","tier":3,"grade":5,"depth":"deep","req":586,"base":1613,"price":4033,"hp":12184,"xp":303,"min":250,"max":380,"name":"코발트 돛새치","icon":"👑","img":"./img/fish/fish_4_11.png"},{"id":"fish_45","ord":44,"map":"tempest","tier":4,"grade":0,"depth":"shallow","req":483,"base":1129,"price":1129,"hp":4099,"xp":244,"min":20,"max":100,"name":"심해아귀","icon":"🐡","img":"./img/fish/fish_5_1.png"},{"id":"fish_46","ord":45,"map":"tempest","tier":4,"grade":0,"depth":"shallow","req":538,"base":1304,"price":1304,"hp":4099,"xp":266,"min":80,"max":180,"name":"대왕킹크랩","icon":"🦀","img":"./img/fish/fish_5_2.png"},{"id":"fish_47","ord":46,"map":"tempest","tier":4,"grade":1,"depth":"shallow","req":593,"base":1486,"price":1486,"hp":5465,"xp":288,"min":250,"max":600,"name":"바다악어","icon":"🐊","img":"./img/fish/fish_5_3.png"},{"id":"fish_48","ord":47,"map":"tempest","tier":4,"grade":1,"depth":"mid","req":649,"base":1677,"price":1677,"hp":5465,"xp":310,"min":200,"max":430,"name":"귀상어","icon":"🦈","img":"./img/fish/fish_5_4.png"},{"id":"fish_50","ord":48,"map":"tempest","tier":4,"grade":2,"depth":"mid","req":704,"base":1871,"price":1871,"hp":7286,"xp":331,"min":300,"max":900,"name":"산갈치","icon":"🐍","img":"./img/fish/fish_5_6.png"},{"id":"fish_49","ord":49,"map":"tempest","tier":4,"grade":2,"depth":"mid","req":759,"base":2070,"price":2070,"hp":7286,"xp":351,"min":500,"max":1200,"name":"대왕오징어","icon":"🦑","img":"./img/fish/fish_5_5.png"},{"id":"fish_53","ord":50,"map":"tempest","tier":4,"grade":2,"depth":"deep","req":814,"base":2274,"price":2274,"hp":7286,"xp":372,"min":350,"max":600,"name":"백상아리","icon":"🦈","img":"./img/fish/fish_5_9.png"},{"id":"fish_52","ord":51,"map":"tempest","tier":4,"grade":3,"depth":"deep","req":869,"base":2482,"price":2482,"hp":10019,"xp":392,"min":500,"max":900,"name":"범고래","icon":"🐋","img":"./img/fish/fish_5_8.png"},{"id":"fish_78","ord":52,"map":"tempest","tier":4,"grade":3,"depth":"deep","req":925,"base":2700,"price":2700,"hp":10019,"xp":412,"min":1200,"max":1600,"name":"혹등고래","icon":"🐋","img":"./img/fish/fish_5_12.png"},{"id":"fish_54","ord":53,"map":"tempest","tier":4,"grade":4,"depth":"deep","req":980,"base":2918,"price":4669,"hp":14573,"xp":432,"min":1000,"max":1800,"name":"향유고래","icon":"🐳","img":"./img/fish/fish_5_10.png"},{"id":"fish_55","ord":54,"map":"tempest","tier":4,"grade":5,"depth":"deep","req":1139,"base":3573,"price":8933,"hp":23681,"xp":488,"min":2200,"max":3000,"name":"흰긴수염고래","icon":"👑","img":"./img/fish/fish_5_11.png"},{"id":"fish_56","ord":55,"map":"volcano","tier":5,"grade":0,"depth":"shallow","req":938,"base":2326,"price":2326,"hp":7960,"xp":377,"min":5,"max":70,"name":"삼엽충","icon":"🪲","img":"./img/fish/fish_6_1.png"},{"id":"fish_57","ord":56,"map":"volcano","tier":5,"grade":0,"depth":"shallow","req":1045,"base":2690,"price":2690,"hp":7960,"xp":411,"min":10,"max":180,"name":"암모나이트","icon":"🐚","img":"./img/fish/fish_6_2.png"},{"id":"fish_58","ord":57,"map":"volcano","tier":5,"grade":1,"depth":"shallow","req":1152,"base":3067,"price":3067,"hp":10613,"xp":445,"min":20,"max":60,"name":"아노말로카리스","icon":"🦐","img":"./img/fish/fish_6_3.png"},{"id":"fish_59","ord":58,"map":"volcano","tier":5,"grade":1,"depth":"mid","req":1260,"base":3460,"price":3460,"hp":10613,"xp":478,"min":100,"max":200,"name":"실러캔스","icon":"🐟","img":"./img/fish/fish_6_4.png"},{"id":"fish_60","ord":59,"map":"volcano","tier":5,"grade":2,"depth":"mid","req":1367,"base":3861,"price":3861,"hp":14150,"xp":511,"min":400,"max":1000,"name":"헬리코프리온","icon":"🦈","img":"./img/fish/fish_6_5.png"},{"id":"fish_61","ord":60,"map":"volcano","tier":5,"grade":2,"depth":"mid","req":1474,"base":4274,"price":4274,"hp":14150,"xp":543,"min":350,"max":600,"name":"덩클레오스테우스","icon":"🦈","img":"./img/fish/fish_6_6.png"},{"id":"fish_62","ord":61,"map":"volcano","tier":5,"grade":2,"depth":"deep","req":1581,"base":4697,"price":4697,"hp":14150,"xp":575,"min":300,"max":460,"name":"아르켈론","icon":"🐢","img":"./img/fish/fish_6_7.png"},{"id":"fish_63","ord":62,"map":"volcano","tier":5,"grade":3,"depth":"deep","req":1688,"base":5130,"price":5130,"hp":19457,"xp":606,"min":900,"max":1200,"name":"엘라스모사우루스","icon":"🦕","img":"./img/fish/fish_6_8.png"},{"id":"fish_64","ord":63,"map":"volcano","tier":5,"grade":3,"depth":"deep","req":1796,"base":5577,"price":5577,"hp":19457,"xp":637,"min":900,"max":1700,"name":"모사사우루스","icon":"🐊","img":"./img/fish/fish_6_9.png"},{"id":"fish_65","ord":64,"map":"volcano","tier":5,"grade":4,"depth":"deep","req":1903,"base":6030,"price":9648,"hp":28301,"xp":668,"min":1350,"max":1750,"name":"리비아탄","icon":"🐳","img":"./img/fish/fish_6_10.png"},{"id":"fish_66","ord":65,"map":"volcano","tier":5,"grade":5,"depth":"deep","req":2211,"base":7381,"price":18453,"hp":45989,"xp":754,"min":1500,"max":2400,"name":"메갈로돈","icon":"👑","img":"./img/fish/fish_6_11.png"},{"id":"fish_68","ord":66,"map":"aurora","tier":6,"grade":0,"depth":"shallow","req":1589,"base":4317,"price":4317,"hp":13484,"xp":546,"min":60,"max":200,"name":"수정 산호게","icon":"🦀","img":"./img/fish/fish_7_2.png"},{"id":"fish_67","ord":67,"map":"aurora","tier":6,"grade":0,"depth":"shallow","req":1771,"base":4997,"price":4997,"hp":13484,"xp":596,"min":80,"max":300,"name":"성운 해파리","icon":"🪼","img":"./img/fish/fish_7_1.png"},{"id":"fish_69","ord":68,"map":"aurora","tier":6,"grade":1,"depth":"shallow","req":1952,"base":5697,"price":5697,"hp":17978,"xp":645,"min":250,"max":450,"name":"히포캄푸스","icon":"🐴","img":"./img/fish/fish_7_3.png"},{"id":"fish_70","ord":69,"map":"aurora","tier":6,"grade":1,"depth":"mid","req":2134,"base":6424,"price":6424,"hp":17978,"xp":693,"min":500,"max":1200,"name":"현무","icon":"🐢","img":"./img/fish/fish_7_4.png"},{"id":"fish_71","ord":70,"map":"aurora","tier":6,"grade":2,"depth":"mid","req":2315,"base":7169,"price":7169,"hp":23971,"xp":741,"min":3000,"max":9000,"name":"아스피도켈론","icon":"🏝️","img":"./img/fish/fish_7_5.png"},{"id":"fish_72","ord":71,"map":"aurora","tier":6,"grade":2,"depth":"mid","req":2497,"base":7939,"price":7939,"hp":23971,"xp":787,"min":2000,"max":6000,"name":"카리브디스","icon":"🌀","img":"./img/fish/fish_7_6.png"},{"id":"fish_76","ord":72,"map":"aurora","tier":6,"grade":2,"depth":"deep","req":2679,"base":8729,"price":8729,"hp":23971,"xp":833,"min":2500,"max":8000,"name":"크라켄","icon":"🦑","img":"./img/fish/fish_7_10.png"},{"id":"fish_75","ord":73,"map":"aurora","tier":6,"grade":3,"depth":"deep","req":2860,"base":9534,"price":9534,"hp":32960,"xp":879,"min":4000,"max":12000,"name":"바하무트","icon":"✨","img":"./img/fish/fish_7_9.png"},{"id":"fish_73","ord":74,"map":"aurora","tier":6,"grade":3,"depth":"deep","req":3042,"base":10361,"price":10361,"hp":32960,"xp":924,"min":1000,"max":3000,"name":"황금 해룡","icon":"🐉","img":"./img/fish/fish_7_7.png"},{"id":"fish_74","ord":75,"map":"aurora","tier":6,"grade":4,"depth":"deep","req":3223,"base":11201,"price":17922,"hp":47942,"xp":968,"min":5000,"max":20000,"name":"요르문간드","icon":"🐍","img":"./img/fish/fish_7_8.png"},{"id":"fish_77","ord":76,"map":"aurora","tier":6,"grade":5,"depth":"deep","req":3746,"base":13720,"price":34300,"hp":77906,"xp":1093,"min":10000,"max":30000,"name":"리바이어던","icon":"👑","img":"./img/fish/fish_7_11.png"}]') r
  on conflict (id) do update set ord = excluded.ord, map = excluded.map, tier = excluded.tier, grade = excluded.grade, depth = excluded.depth, req = excluded.req, base = excluded.base, price = excluded.price, hp = excluded.hp, xp = excluded.xp, min = excluded.min, max = excluded.max, name = excluded.name, icon = excluded.icon, img = excluded.img;

-- 로그인한 사람(auth.uid)과 선장. 한 로그인은 선장 하나에만, 선장 하나는 여러 기기에서 쓸 수 있음. uid는 밖으로 내보내지 않음
create table if not exists public.game_auth (auth_uid uuid primary key, uid uuid not null, at timestamptz not null default clock_timestamp());
create index if not exists game_auth_uid on public.game_auth (uid);
-- 처리한 요청. 같은 요청이 다시 오면 처음의 결과를 그대로 돌려줌 (30일 보관)
create table if not exists public.game_ops (uid uuid not null, op uuid not null, action text not null, hash text not null, rev int not null, result jsonb not null, at timestamptz not null default clock_timestamp(), primary key (uid, op));
create index if not exists game_ops_at on public.game_ops (at);
-- 한 번만 줄 수 있는 지급의 이름표 (영구 보관)
create table if not exists public.game_src (uid uuid not null, src text not null, at timestamptz not null default clock_timestamp(), primary key (uid, src));
-- 전투. cm10(0.1cm 단위의 크기)과 snap(시작할 때의 능력치)은 끝날 때까지 알려 주지 않음
create table if not exists public.game_battles (
  id uuid primary key default gen_random_uuid(), uid uuid not null, kind text not null, map text not null, depth text not null, rough int not null, fish text not null, cm10 int not null, max_hp bigint not null, snap jsonb not null,
  state text not null default 'open', at timestamptz not null, ends_at timestamptz not null, done_at timestamptz, week date, summary jsonb, note text);
create unique index if not exists game_battles_open on public.game_battles (uid) where state = 'open';
create index if not exists game_battles_who on public.game_battles (uid, at desc);
create index if not exists game_battles_ends on public.game_battles (ends_at) where state = 'open';
-- 서버가 인정한 포획. 순위에는 이것만 올릴 수 있음
create table if not exists public.game_catches (id uuid primary key, uid uuid not null, fish text not null, cm10 int not null, rough int not null, at timestamptz not null, season int not null, ok boolean not null);
create index if not exists game_catches_who on public.game_catches (uid, at desc);
-- 천장에 닿아 정해진 보스 (크기는 비밀). 놓쳐도 같은 보스가 다시 나옴
create table if not exists public.game_reserve (uid uuid not null, map text not null, rough int not null, fish text not null, cm10 int not null, primary key (uid, map, rough));
-- 포인트마다 남은 떼와 새 떼, 마지막 전투와 항해 사건의 시각
create table if not exists public.game_school (uid uuid not null, map text not null, spot int not null, stock int not null, fresh int not null, primary key (uid, map, spot));
create table if not exists public.game_clock (uid uuid primary key, start_at timestamptz, sea_at timestamptz);
-- v3로 옮기기 전의 원본, 확인이 필요한 기록
create table if not exists public.game_backup_v2 (uid uuid primary key, save jsonb not null, rev int not null, at timestamptz not null default clock_timestamp());
create table if not exists public.game_quarantine (uid uuid primary key, why text[] not null, at timestamptz not null default clock_timestamp(), ok boolean not null default false);
-- 관리자 화면의 유저 분석에 쓰는 요약 (저장 데이터를 통째로 읽지 않으려고)
create table if not exists public.game_metrics (uid uuid primary key, story int not null default 0, dex int not null default 0, equip jsonb, enh int not null default 0, forge boolean not null default false, cook boolean not null default false, farm boolean not null default false);
-- 로그인과 쿠폰을 마구 넣어 보는 것 막기
-- 설문: 답과 보낸 순간의 기록을 함께 남김. 강화 로그(35일)와 전투 로그(60일)가 지워져도 값은 남고, 초기화와 유저 삭제에도 지우지 않음
create table if not exists public.game_surveys (uid uuid not null, round int not null, no int not null, answers jsonb not null, stats jsonb not null, at timestamptz not null default clock_timestamp(), primary key (uid, round));
-- 설문은 계정과 회차 식별자(g_fb_tag)마다 한 번
alter table public.game_surveys add column if not exists tag text not null default 'Alpha_1';
alter table public.game_surveys drop constraint if exists game_surveys_pkey;
create unique index if not exists game_surveys_uid_tag on public.game_surveys (uid, tag);
-- 버그 제보와 아이디어 제안. id는 브라우저가 만든 번호 (같은 것을 다시 보내도 한 번만 남김)
create table if not exists public.game_reports (uid uuid not null, id uuid not null, no int not null, tag text not null, kind text not null check (kind in ('bug', 'idea')), body jsonb not null, at timestamptz not null default clock_timestamp(), primary key (uid, id));
-- 보관기간(알파 테스트 종료 후 3개월)이 지나면 직접 지움:
--   delete from public.game_surveys where tag = 'Alpha_1'; delete from public.game_reports where tag = 'Alpha_1';
create table if not exists public.game_tries (key text not null, at timestamptz not null, expires_at timestamptz not null);
create index if not exists game_tries_key on public.game_tries (key, expires_at);
create index if not exists game_tries_ends on public.game_tries (expires_at);
alter table public.game_saves add column if not exists mig int default 0; -- 3: v3로 옮김
do $do$ declare t text; begin
  foreach t in array array['game_reports','game_cat','game_fish','game_auth','game_ops','game_src','game_battles','game_catches','game_reserve','game_school','game_clock','game_backup_v2','game_quarantine','game_metrics','game_tries','game_surveys'] loop
    execute format('alter table public.%I enable row level security', t); execute format('revoke all on public.%I from anon, authenticated', t); end loop;
end $do$;

-- ---------- 도구 ----------
create or replace function public.g_ms() returns bigint language sql volatile set search_path = '' as $$ select floor(extract(epoch from public.g_now()) * 1000)::bigint $$;
-- 0 이상 1 미만의 무작위 수 (미리 짐작할 수 없는 것)
create or replace function public.g_rand() returns float8 language sql volatile set search_path = '' as $$ select ('x' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 12))::bit(48)::bigint / 281474976710656.0::float8 $$;
create or replace function public.g_fail(p_code text, p_more text default '') returns void language plpgsql volatile set search_path = '' as $$ begin raise exception using errcode = 'P0001', message = p_code, detail = p_more; end $$;
create or replace function public.g_c() returns jsonb language sql stable set search_path = '' as $$ select c.val || '{}'::jsonb from public.game_cat c where c.key = 'c' $$;
create or replace function public.jn(j jsonb, variadic p text[]) returns numeric language sql immutable set search_path = '' as $$ select case jsonb_typeof(j #> p) when 'number' then (j #>> p)::numeric else 0 end $$;
create or replace function public.jset(j jsonb, v jsonb, variadic p text[]) returns jsonb language plpgsql immutable set search_path = '' as $$
#variable_conflict use_column
begin
  for i in 1..cardinality(p) - 1 loop if coalesce(jsonb_typeof(j #> p[1:i]), 'null') not in ('object', 'array') then j := jsonb_set(j, p[1:i], '{}'::jsonb, true); end if; end loop;
  return jsonb_set(j, p, coalesce(v, 'null'::jsonb), true);
end $$;
create or replace function public.jinc(j jsonb, n numeric, variadic p text[]) returns jsonb language sql immutable set search_path = '' as $$ select public.jset(j, to_jsonb(public.jn(j, variadic p) + n), variadic p) $$;
-- 자바스크립트의 Math.round와 같은 반올림
create or replace function public.g_round(x float8) returns bigint language sql immutable set search_path = '' as $$ select floor(x + 0.5::float8)::bigint $$;
-- 테스터 모드: 목록에서 열려 있고(test.open) 본인이 켰을 때만. g_tx: 그때의 배율 (게임의 testX와 같음)
-- 곱하는 곳: 어획물과 요리의 값, 표류 상자의 골드, 일일·주간 퀘스트, 낚시 경험치, 진주(낚은 수와 하루 한도), 보스 전리품, 양식장 성장
-- 곱하지 않는 곳: 양식장 물고기의 값과 놓아줄 때의 보상(자라는 것이 이미 빠름), 미끼, 이야기, 레벨업, 첫 보스, 우편, 대회
create or replace function public.g_tester(c jsonb, st jsonb) returns boolean language sql immutable set search_path = '' as $$ select coalesce(c #> '{test,open}' = 'true'::jsonb and st->'testMode' = 'true'::jsonb, false) $$;
create or replace function public.g_tx(c jsonb, st jsonb) returns int language sql immutable set search_path = '' as $$ select case when public.g_tester(c, st) then greatest(1, (c #>> '{test,rate}')::int) else 1 end $$;
-- 확인이 끝나지 않아 순위와 대회를 쉬는 기록인지. 테스터 모드를 켠 것만이 까닭이면 테스트 기간에는 쉬지 않음
create or replace function public.g_held(c jsonb, u uuid) returns boolean language sql stable set search_path = '' as $$
  select exists (select 1 from public.game_quarantine q where q.uid = u and not q.ok and not (q.why = array['test'] and coalesce(c #> '{test,open}' = 'true'::jsonb, false))) $$;
-- 게임의 hash와 같은 값 (오늘의 퀘스트와 해역을 고름)
create or replace function public.g_hash(s text) returns bigint language plpgsql immutable set search_path = '' as $$
#variable_conflict use_column
declare h bigint := 2166136261; k bigint := 2246822507; m constant bigint := 4294967295;
begin
  for i in 1..length(s) loop h := ((h # ascii(substr(s, i, 1))) * 16777619) & m; end loop;
  h := h # (h >> 15); h := ((h * (k & 65535)) + (((h * (k >> 16)) & 65535) << 16)) & m;
  return h # (h >> 13);
end $$;
-- 지금 로그인한 사람의 선장
create or replace function public.g_me() returns uuid language sql stable security definer set search_path = '' as $$ select a.uid from public.game_auth a where a.auth_uid = auth.uid() $$;

-- ---------- 능력치 ----------
create or replace function public.g_lv(st jsonb, cat text, id text) returns int language sql immutable set search_path = '' as $$ select public.jn(st, 'enhancements', cat, id)::int $$;
create or replace function public.g_broken(st jsonb, cat text, id text) returns boolean language sql immutable set search_path = '' as $$ select coalesce(st #> array['broken', cat, id] = 'true'::jsonb, false) $$;
-- 진주로 강화하는 것: acc 악세서리, boss 보스 장비
create or replace function public.g_kind(c jsonb, id text) returns text language sql immutable set search_path = '' as $$
  select case when c #>> array['items', id, 'cat'] in ('earrings', 'necklaces', 'bracelets') then 'acc' when c #> array['items', id] ? 'set' then 'boss' else '' end $$;
create or replace function public.g_mult(c jsonb, id text, lv int) returns float8 language sql immutable set search_path = '' as $$
  select case public.g_kind(c, id) when '' then 1 + 0.095::float8 * (exp(0.18::float8 * lv) - 1) else 1 + ((c #>> array['pforge', public.g_kind(c, id), 'top'])::float8 - 1) * (exp(0.18::float8 * lv) - 1) / (exp(0.18::float8 * 9) - 1) end $$;
-- 공격력(낚싯대)과 공격속도(릴)의 강화 배율: 상점 장비는 두 구간, 보스 장비는 한 단계에 1/9씩 (게임의 getPowerMult와 같음)
drop function if exists public.g_stat(float8);
create or replace function public.g_pow(c jsonb, id text, lv int) returns float8 language sql immutable set search_path = '' as $$
  select case when public.g_kind(c, id) = 'boss' then 1 + ((c #>> '{pforge,boss,top}')::float8 - 1) * lv / (c #>> '{pforge,max}')::float8
    when lv <= (c #>> '{power,knee}')::int then 1 + (c #>> '{power,early}')::float8 * lv else 1 + (c #>> '{power,early}')::float8 * (c #>> '{power,knee}')::int + (c #>> '{power,late}')::float8 * (lv - (c #>> '{power,knee}')::int) end $$;
create or replace function public.g_fx(c jsonb, st jsonb, cat text, a int, b int) returns boolean language sql immutable set search_path = '' as $$
  select case when x.need = 0 or public.g_broken(st, cat, x.id) then false else public.g_lv(st, cat, x.id) >= x.need end
  from (select st #>> array['equipped', cat] as id, case when c #> array['items', st #>> array['equipped', cat]] ? 'set' then b else a end as need) x $$;
-- 지금 장비로 싸울 때의 능력치. 전투를 시작할 때 이 값을 찍어 두고 끝까지 씀
create or replace function public.g_gear(c jsonb, st jsonb) returns jsonb language plpgsql immutable set search_path = '' as $$
#variable_conflict use_column
declare rod text := st #>> '{equipped,rods}'; reel text := st #>> '{equipped,reels}'; br text := st #>> '{equipped,bracelets}'; s jsonb := '{}'; cap jsonb := coalesce(c #> array['caps', st->>'captainId'], '{}'); pet jsonb; star int;
  pw float8; sp float8; r record; n int := 0; cr float8; cm float8; lv int; boss boolean; a float8; h float8; top boolean; luck float8 := 1; hold float8 := 1; pd float8 := 0;
begin
  for r in select x.s, count(*)::int k from (select c #>> array['items', st #>> array['equipped', k], 'set'] s, k, st #>> array['equipped', k] id from unnest(array['rods','reels','lines']) k) x where x.s is not null and not public.g_broken(st, x.k, x.id) group by x.s having count(*) >= 2 loop
    s := c #> array['sets', r.s, case when r.k >= 3 then 'three' else 'two' end]; n := r.k; end loop;
  pw := (c #>> array['items', rod, 'power'])::float8 * public.g_pow(c, rod, case when public.g_broken(st, 'rods', rod) then 0 else public.g_lv(st, 'rods', rod) end);
  sp := (c #>> array['items', reel, 'aspd'])::float8 * public.g_pow(c, reel, case when public.g_broken(st, 'reels', reel) then 0 else public.g_lv(st, 'reels', reel) end);
  a := pw * coalesce((s->>'dmg')::float8, 1); h := sp * coalesce((s->>'aspd')::float8, 1);
  lv := public.g_lv(st, 'rods', rod); boss := c #> array['items', rod] ? 'set'; top := public.g_fx(c, st, 'rods', 15, 8);
  cr := 0.05 + public.jn(cap, 'crit') + public.jn(st, 'points', 'crit') * 0.01 + case when public.g_fx(c, st, 'rods', 3, 2) then 0.10 + case when boss then (lv - 2) * 0.15 / 7 else greatest(0, lv - 4) * 0.0125 end else 0 end;
  cm := case when public.g_fx(c, st, 'rods', 15, 0) then 2.5 when public.g_fx(c, st, 'rods', 7, 2) then 2.0 else 1.5 end + coalesce((s->>'crit')::float8, 0) + public.jn(cap, 'critDmg') + public.jn(st, 'points', 'critDmg') * 0.03;
  star := least(5, public.jn(st, 'farm', 'stars', coalesce(st #>> '{farm,pet}', ''))::int);
  if star > 0 then select x into pet from jsonb_array_elements(c->'pets') x where x->>'id' = st #>> '{farm,pet}';
    if pet is not null then pd := (pet->'dmg'->>(star - 1))::float8 / 100; luck := coalesce((pet->'luck'->>(star - 1))::float8, 1); hold := coalesce((pet->'hold'->>(star - 1))::float8, 1); end if; end if;
  return jsonb_build_object('power', pw, 'A', a, 'H', h, 'P', public.g_round(pw * sp * coalesce((s->>'aspd')::float8, 1) * coalesce((s->>'dmg')::float8, 1)), 'cr', least(1, cr), 'cm', cm, 'cast', case when public.g_fx(c, st, 'rods', 11, 6) then 2 else 1 end,
    'freeze', case when top then 0.08 when public.g_fx(c, st, 'rods', 7, 4) then 0.05 else 0 end, 'silence', case when top then 0.07 when public.g_fx(c, st, 'rods', 11, 4) then 0.04 else 0 end, 'stun', case when public.g_fx(c, st, 'rods', 15, 6) then 0.06 else 0 end, 'bolt', public.g_fx(c, st, 'rods', 0, 8),
    'step', case when public.g_fx(c, st, 'reels', 3, 2) then 25 else 30 end, 'combo', public.g_fx(c, st, 'reels', 7, 2), 'dbl', public.g_fx(c, st, 'reels', 11, 4), 'over', case when public.g_fx(c, st, 'reels', 15, 6) then coalesce((s->>'over')::int, 50) else 0 end, 'gold', case when public.g_fx(c, st, 'reels', 0, 8) then 2 else 1.7 end,
    'guard', public.g_fx(c, st, 'lines', 11, 4), 'near', public.g_fx(c, st, 'lines', 0, 8),
    'auto', case when br is null then 0 else round(((c #>> array['items', br, 'base'])::float8 * public.g_mult(c, br, case when public.g_broken(st, 'bracelets', br) then 0 else public.g_lv(st, 'bracelets', br) end))::numeric, 1) / 100 end, 'pet', pd, 'luck', luck, 'hold', hold);
end $$;

-- ---------- 날짜, 퀘스트, 레벨, 칭호 ----------
create or replace function public.g_rough(c jsonb, st jsonb, map text) returns int language sql immutable set search_path = '' as $$
  select least(2, greatest(public.jn(st, 'roughOpen', map), case when st->'dex' ? (select m->>'boss' from jsonb_array_elements(c->'maps') m where m->>'id' = map) then 1 else 0 end))::int $$;
-- 지금 갈 수 있는 가장 먼 해역의 번호 (0부터)
create or replace function public.g_far(c jsonb, lv int) returns int language sql immutable set search_path = '' as $$ select count(*)::int - 1 from jsonb_array_elements(c->'maps') m where (m->>'lv')::int <= lv $$;
-- 날이 바뀌었으면 새 퀘스트와 오늘의 해역을 정함 (한국 시각 새벽 5시, 월요일 새벽 5시)
create or replace function public.g_roll(c jsonb, st jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
#variable_conflict use_column
declare d text := public.cup_day()::text; w text := public.cup_week(public.cup_day())::text; lv int := public.jn(st, 'level')::int; q jsonb := coalesce(st->'quest', '{}'); L jsonb; hard boolean; a jsonb := '[]'; x jsonb; n int;
begin
  if q->>'day' is distinct from d then
    select coalesce(jsonb_agg(jsonb_build_array(t.id, 0, 0) order by t.h), '[]') into a from (select x->>'id' id, public.g_hash(d || (x->>'id')) h from jsonb_array_elements(c->'daily') x where coalesce((x->>'lv')::int, 1) <= lv order by 2 limit 3) t;
    q := q || jsonb_build_object('day', d, 'dayAll', 0, 'pearl', 0, 'farm', 0, 'free', 0, 'daily', a);
  end if;
  if q->>'todayOf' is distinct from d then
    n := public.g_far(c, lv) + 1;
    q := q || jsonb_build_object('todayOf', d, 'today', c #>> array['maps', (greatest(0, n - 4) + public.g_hash(d || 'sea') % least(n, 4))::text, 'id']);
  end if;
  if q->>'week' is distinct from w then
    hard := exists (select 1 from jsonb_array_elements(c->'maps') m where (m->>'lv')::int <= lv and public.g_rough(c, st, m->>'id') > 0); a := '[]';
    for i in 0..2 loop
      select jsonb_agg(y order by o) into L from jsonb_array_elements(c->'weekly'->i) with ordinality z(y, o) where not y ? 'rough' or hard;
      a := a || jsonb_build_array(jsonb_build_array(L #>> array[(public.g_hash(w || i) % jsonb_array_length(L))::text, 'id'], 0, 0));
    end loop;
    q := q || jsonb_build_object('week', w, 'weekAll', 0, 'weekly', a);
  end if;
  return st || jsonb_build_object('quest', q);
end $$;
-- 퀘스트에 세는 행동. p: {"catch": 1, "counter": 3, ...}
create or replace function public.g_event(c jsonb, st jsonb, p jsonb) returns jsonb language plpgsql immutable set search_path = '' as $$
#variable_conflict use_column
declare k text; L jsonb; d jsonb; v numeric; n numeric; r1 numeric;
begin
  foreach k in array array['daily', 'weekly'] loop
    L := coalesce(st->'quest'->k, '[]');
    for i in 0..jsonb_array_length(L) - 1 loop
      select x into d from jsonb_array_elements(case k when 'daily' then c->'daily' else (c->'weekly'->0) || (c->'weekly'->1) || (c->'weekly'->2) end) x where x->>'id' = L->i->>0;
      if d is null or not p ? (d->>'ev') then continue; end if; v := (p->>(d->>'ev'))::numeric; n := (d->>'n')::numeric; r1 := coalesce((L->i->>1)::numeric, 0);
      if v > 0 and r1 < n then st := jsonb_set(st, array['quest', k, i::text, '1'], to_jsonb(least(n, case when d ? 'top' then greatest(r1, v) else r1 + v end))); end if;
    end loop;
  end loop;
  return st;
end $$;
-- 정해진 보상의 진주. 하루 한도를 넘는 만큼은 사라지지 않고 보관(pearlDue)해 두었다가 pearl_take로 받음
create or replace function public.g_give(c jsonb, st jsonb, n numeric) returns jsonb language plpgsql immutable set search_path = '' as $$
#variable_conflict use_column
declare k numeric := greatest(0, least(n, public.jn(c, 'pearl', 'all') * public.g_tx(c, st) - public.jn(st, 'quest', 'free')));
begin return public.jinc(public.jinc(public.jinc(st, k, 'pearls'), k, 'quest', 'free'), greatest(0, n - k), 'pearlDue'); end $$;
-- 한 번만 받는 진주 (레벨, 첫 보스, 이야기)
drop function if exists public.g_pearl(jsonb, text, int);
create or replace function public.g_pearl(c jsonb, st jsonb, why text, n int) returns jsonb language sql volatile set search_path = '' as $$
  select case when st->'pearlLog' ? why then st else public.g_give(c, public.jset(st, to_jsonb(public.g_ms()), 'pearlLog', why), n) end $$;
create or replace function public.g_xp(c jsonb, st jsonb, p_xp numeric) returns jsonb language plpgsql volatile set search_path = '' as $$
#variable_conflict use_column
declare lv int := public.jn(st, 'level')::int; x numeric := public.jn(st, 'xp') + p_xp; top int := jsonb_array_length(c->'need'); g numeric := 0; i int;
begin
  while lv < top and x >= (c->'need'->>(lv - 1))::numeric loop
    x := x - (c->'need'->>(lv - 1))::numeric; lv := lv + 1;
    g := g + public.g_round((c #>> array['maps', public.g_far(c, lv)::text, 'avg'])::float8 * (c #>> '{level,fish}')::float8 * (c #>> '{rate,gold}')::float8 / 10) * 10;
  end loop;
  st := public.jinc(st || jsonb_build_object('level', lv, 'xp', case when lv >= top then 0 else x end), g, 'gold');
  for i in select generate_series((c #>> '{level,every}')::int, least(lv, (c #>> '{level,pearlTop}')::int), (c #>> '{level,every}')::int) loop st := public.g_pearl(c, st, 'lv_' || i, (c #>> '{level,pearl}')::int); end loop;
  return st;
end $$;
create or replace function public.g_best(st jsonb) returns text language sql immutable set search_path = '' as $$
  select coalesce((select t from jsonb_array_elements_text(st->'titles') t where t ~ '^(catch|big|dex|boss|smith|cook|grow)[1-5]$' order by right(t, 1) desc limit 1), '') $$;
-- 새로 이룬 칭호. 기록은 서버에 남은 것만 봄
create or replace function public.g_titles(c jsonb, st jsonb) returns jsonb language plpgsql stable set search_path = '' as $$
#variable_conflict use_column
declare l jsonb; v numeric; t int; o text; id text; r jsonb := coalesce(st->'rec', '{}'); dex jsonb := coalesce(st->'dex', '{}');
begin
  for l in select * from jsonb_array_elements(c->'titles') loop
    v := case l->>'id' when 'catch' then (select coalesce(sum(public.jn(e.value, 'count')), 0) from jsonb_each(dex) e) when 'big' then public.jn(r, 'big') when 'dex' then (select count(*) from jsonb_object_keys(dex))
      when 'boss' then (select coalesce(sum(public.jn(dex, m->>'boss', 'count')), 0) from jsonb_array_elements(c->'maps') m) when 'cook' then public.jn(r, 'cook') when 'grow' then public.jn(r, 'grown') else 0 end;
    select count(*) into t from jsonb_array_elements(l->'n') n where case when l->>'id' = 'smith' then public.jn(r, 'top') >= (n->>0)::numeric and public.jn(r, 'forge') >= (n->>1)::numeric else v >= n::text::numeric end;
    select x into o from jsonb_array_elements_text(st->'titles') x where x ~ ('^' || (l->>'id') || '[1-5]$') limit 1;
    if t > coalesce(right(o, 1)::int, 0) then
      id := (l->>'id') || t; st := jsonb_set(st, '{titles}', (select coalesce(jsonb_agg(x), '[]') from jsonb_array_elements_text(st->'titles') x where x is distinct from o) || to_jsonb(id));
      if o is not null and st->>'title' = o then st := st || jsonb_build_object('title', id); end if;
      if coalesce(st->>'title', '') = '' then st := st || jsonb_build_object('title', public.g_best(st)); end if;
    end if; o := null;
  end loop;
  return st;
end $$;
-- 비어 있는 칸을 처음 값으로 채움
create or replace function public.g_norm(c jsonb, st jsonb) returns jsonb language plpgsql immutable set search_path = '' as $$
#variable_conflict use_column
declare d jsonb := c->'new'; k text;
begin
  for k in select x from unnest(array['owned','equipped','enhancements','broken','baits','quest','mats','farm','rec']) x loop d := jsonb_set(d, array[k], (d->k) || case when jsonb_typeof(st->k) = 'object' then st->k else '{}'::jsonb end); end loop;
  return (d || jsonb_strip_nulls(st - array['owned','equipped','enhancements','broken','baits','quest','mats','farm','rec']));
end $$;

-- ---------- 전투: 시작할 때 어종과 크기를 정해 감춰 두고, 끝나면 집계가 가능한 범위인지 확인 ----------
create or replace function public.g_sizeidx(c jsonb, f public.game_fish, p_cm10 int) returns int language sql immutable set search_path = '' as $$
  select coalesce(max(o)::int - 1, 0) from jsonb_array_elements(c->'sizes') with ordinality z(x, o) where (p_cm10 / 10.0 - f.min) / greatest(0.1, f.max - f.min) + 0.000001 >= (x->>'from')::numeric $$;
create or replace function public.g_size(c jsonb, f public.game_fish, p_luck float8) returns int language plpgsql volatile set search_path = '' as $$
#variable_conflict use_column
declare r float8; i int := 0; lo int; hi int; w float8[];
begin
  select array_agg((x->>'p')::float8 * power(1 + p_luck * 0.45::float8, o - 1) order by o) into w from jsonb_array_elements(c->'sizes') with ordinality z(x, o);
  r := public.g_rand() * (select sum(x) from unnest(w) x);
  while i < cardinality(w) - 1 loop r := r - w[i + 1]; exit when r < 0; i := i + 1; end loop;
  lo := ceil((f.min + (f.max - f.min) * (c #>> array['sizes', i::text, 'from'])::numeric) * 10);
  hi := case when i < cardinality(w) - 1 then ceil((f.min + (f.max - f.min) * (c #>> array['sizes', (i + 1)::text, 'from'])::numeric) * 10) - 1 else floor(f.max * 10) end;
  return greatest(ceil(f.min * 10)::int, least(floor(f.max * 10)::int, lo + floor(public.g_rand() * (greatest(lo, hi) - lo + 1))::int));
end $$;
create or replace function public.g_pick(c jsonb, p_map text, p_depth text, p_rough int, p_boost float8, p_spot boolean, p_today boolean) returns text language plpgsql volatile set search_path = '' as $$
#variable_conflict use_column
declare f record; r float8; t float8 := 0; ids text[] := '{}'; ws float8[] := '{}'; w float8;
begin
  for f in select x.*, (select count(*) from public.game_fish o where o.map = p_map and o.price < x.price) cheap, count(*) over () n from public.game_fish x where x.map = p_map order by x.ord loop
    w := case p_depth when 'shallow' then case f.depth when 'shallow' then 62 when 'mid' then 28 else 6 end when 'mid' then case f.depth when 'shallow' then 22 when 'mid' then 54 else 24 end else case f.depth when 'shallow' then 8 when 'mid' then 28 else 64 end end;
    w := w * (1 + p_boost * (c->'baitW'->>f.grade)::float8); if p_spot then w := w * (1 + 0.35 * f.cheap / greatest(1, f.n - 1)); end if;
    if f.grade = 4 then w := w * 0.5; end if;
    if f.grade = 5 then w := w * 0.2 * case when p_rough > 0 then 2.5 else 1 end * case when p_today then (c #>> array['today', case when p_rough > 0 then 'bossRough' else 'boss' end])::float8 else 1 end; end if;
    ids := ids || f.id; ws := ws || w; t := t + w;
  end loop;
  r := public.g_rand() * t;
  for i in 1..cardinality(ids) loop r := r - ws[i]; if r <= 0 then return ids[i]; end if; end loop;
  return ids[1];
end $$;
-- 그 난이도에서 필요한 장비력과 폭풍 보스의 완화 (게임의 needPower, bossEase와 같음)
create or replace function public.g_ease(p_grade int, v float8, k float8) returns bigint language sql immutable set search_path = '' as $$ select case when p_grade = 5 and k is not null then public.g_round(public.g_round(v)::float8 * k) else public.g_round(v) end $$;
create or replace function public.g_need(c jsonb, p_grade int, p_req int, p_rough int) returns bigint language sql immutable set search_path = '' as $$ select public.g_ease(p_grade, p_req * (c #>> array['rough', p_rough::text, 'req'])::float8, (c #>> array['rough', p_rough::text, 'bossReq'])::float8) $$;
-- 거대한 그림자의 정체
drop function if exists public.g_giant(jsonb, text, float8);
create or replace function public.g_giant(c jsonb, p_map text, p_power float8, p_rough int) returns text language sql stable set search_path = '' as $$
  select coalesce((select f.id from public.game_fish f where f.map = p_map and p_power / 0.85::float8 >= public.g_need(c, f.grade, f.req, p_rough) order by (f.grade = 5) desc, f.ord desc limit 1), (select f.id from public.game_fish f where f.map = p_map order by f.ord offset 4 limit 1)) $$;
-- 싸움의 바탕값: 체력과 판정에 쓰는 수
create or replace function public.g_fight(c jsonb, g jsonb, f public.game_fish, p_cm10 int, p_rough int, p_mul float8, p_lesson boolean) returns jsonb language plpgsql immutable set search_path = '' as $$
#variable_conflict use_column
declare r jsonb := c->'rough'->p_rough; ratio float8 := (g->>'P')::float8 / public.g_need(c, f.grade, f.req, p_rough); flow boolean; hp bigint;
begin
  flow := not p_lesson and ratio < (c #>> '{flow,easy}')::float8 and f.grade > 0;
  hp := public.g_ease(f.grade, f.hp * (c #>> array['sizes', public.g_sizeidx(c, f, p_cm10)::text, 'hp'])::float8 * (r->>'hp')::float8 * case when f.grade = 5 then (r->>'boss')::float8 else 1 end * p_mul * case when flow then (c #>> '{flow,hp}')::float8 else 1 end, (r->>'bossHp')::float8);
  -- 장비력이 추천의 85%보다 모자라면 피해만 줄어듦 (가장 적을 때 0.6배)
  return g || jsonb_build_object('A', (g->>'A')::float8 * greatest(0.6::float8, least(1, ratio / 0.85::float8)), 'hp', hp, 'ratio', ratio, 'flow', flow, 'calm', r->'calm', 'rough', p_rough, 'grade', f.grade, 'heal', c->'skill'->f.map, 'c', c->'counter'->f.grade, 'm', c->'chain'->f.grade, 'last', c #> array['flow', 'last', f.grade::text], 'rules', 'v3.0');
end $$;

-- 집계 검사. 돌려주는 목록이 비어 있으면 통과. s: 시작할 때 찍어 둔 능력치, m: 13가지 집계, p_ms: 서버가 잰 시간
create or replace function public.g_shape(m jsonb) returns boolean language plpgsql immutable set search_path = '' as $$
#variable_conflict use_column
declare k text; v jsonb;
begin
  if jsonb_typeof(m) is distinct from 'object' or (select count(*) from jsonb_object_keys(m)) <> 13 then return false; end if;
  foreach k in array array['elapsed_ms','total_damage','basic_hits','crit_hits','bolt_count','over_count','pet_hits','status_count','sig_success_count','sig_fail_count','final_hp','final_line'] loop
    v := m->k; if jsonb_typeof(v) is distinct from 'number' or length(v::text) > 40 or abs((v::text)::numeric) > 1e15 then return false; end if;
    if k not in ('final_hp') and (v::text)::numeric < 0 then return false; end if;
    if k in ('elapsed_ms','basic_hits','crit_hits','bolt_count','over_count','pet_hits','status_count','sig_success_count','sig_fail_count') and ((v::text)::numeric <> trunc((v::text)::numeric) or (v::text)::numeric > 1e9) then return false; end if;
  end loop;
  if jsonb_typeof(m->'damage_by_source') is distinct from 'object' then return false; end if;
  for k, v in select * from jsonb_each(m->'damage_by_source') loop
    if k not in ('basic','repeat','bolt','forced_extra','auto','pet','sig','hook','dash_counter','dive_counter') or jsonb_typeof(v) <> 'number' or length(v::text) > 40 or (v::text)::numeric not between 0 and 1e15 then return false; end if; end loop;
  return (m->>'final_line')::numeric <= 100;
end $$;
create or replace function public.g_judge(s jsonb, m jsonb, p_ms bigint, p_win boolean) returns text[] language plpgsql immutable set search_path = '' as $$
#variable_conflict use_column
declare
  bad text[] := '{}'; d jsonb := m->'damage_by_source'; hp float8 := (s->>'hp')::float8; flow boolean := (s->>'flow')::boolean; a float8 := (s->>'A')::float8; h float8 := (s->>'H')::float8 * case when (s->>'over')::int > 0 then 1.5 else 1 end;
  cm float8 := (s->>'cm')::float8; pet float8 := (s->>'pet')::float8; eps float8; tol float8; t float8; tl float8 := 0; eg float8 := 1; near float8; k float8; calm float8 := (s->>'calm')::float8; mm int := (s->>'m')::int; guard boolean := (s->>'guard')::boolean; boss boolean := (s->>'grade')::int = 5;
  n bigint := (m->>'basic_hits')::bigint; cr bigint := (m->>'crit_hits')::bigint; bo bigint := (m->>'bolt_count')::bigint; ov bigint := (m->>'over_count')::bigint; ph bigint := (m->>'pet_hits')::bigint; ss int := (m->>'sig_success_count')::int; sf int := (m->>'sig_fail_count')::int;
  dh float8; dr float8; df float8; db float8; da float8; dc float8; dd float8; sig1 float8; total float8 := (m->>'total_damage')::float8; req float8; x float8; cap float8[]; cap0 float8[]; big float8; tries int;
begin
  if (m->>'elapsed_ms')::bigint > p_ms + 250 then bad := bad || 'elapsed'::text; end if;
  t := least((m->>'elapsed_ms')::bigint, p_ms) / 1000.0; eps := 1e-6 * hp + 1; tol := greatest(1, 0.001 * hp);
  if abs(total - (select coalesce(sum((v::text)::float8), 0) from jsonb_each(d) e(q, v))) > tol then bad := bad || 'total'::text; end if;
  if flow then eg := 1.25; tl := (s->>'last')::float8 * (1 + 0.3 * (s->>'rough')::int) / greatest(0.85, least(1.5, (s->>'ratio')::float8)) / 1.25; end if;
  near := case when (s->>'near')::boolean then 1.3 else 1 end; big := greatest(1, h / 12);
  k := (s->>'gold')::float8 * near * case when (s->>'combo')::boolean then 1.2 else 1 end * 1.2 * eg;
  dh := a * k * cm; dr := case when (s->>'dbl')::boolean then a * k else 0 end; df := a * k * (cm - 1) * big; db := case when (s->>'bolt')::boolean then 5 * a * near * 1.2 * eg * big else 0 end; da := a * (s->>'auto')::float8 * 1.2;
  dc := public.g_round(hp * (s->>'c')::float8); dd := public.g_round(hp * (s->>'c')::float8 * 1.5); sig1 := public.g_round(hp * 0.05);
  -- 횟수: [기본 타격, 확정 치명, 번개, 대쉬 반격, 잠수 반격, 반격 피해의 합, 그 시간에 낼 수 있는 가장 큰 피해]
  cap := public.g_caps(s, t, h, mm, calm, guard, dh, dr, df, db, da, dc, dd, pet, ss, sig1, hp);
  if n > cap[1] then bad := bad || 'basic_hits'::text; end if; if cr > n then bad := bad || 'crit_hits'::text; end if;
  if public.jn(d, 'basic') > n * dh + eps then bad := bad || 'basic'::text; end if;
  if public.jn(d, 'repeat') > n * dr + (case when dr > 0 then eps else 0 end) then bad := bad || 'repeat'::text; end if;
  if public.jn(d, 'forced_extra') > least(cap[2], cr) * df + (case when cr > 0 then eps else 0 end) then bad := bad || 'forced_extra'::text; end if;
  if bo > cap[3] then bad := bad || 'bolt_count'::text; end if; if public.jn(d, 'bolt') > bo * db + (case when bo > 0 then eps else 0 end) then bad := bad || 'bolt'::text; end if;
  if public.jn(d, 'auto') > greatest(0, cap[1] + 1 - n) * da + (case when da > 0 then eps else 0 end) then bad := bad || 'auto'::text; end if;
  if ov > (case when (s->>'over')::int > 0 then 1 + floor(t / 10) else 0 end) then bad := bad || 'over_count'::text; end if;
  if ph > (case when pet > 0 then greatest(0, 1 + floor((t - 4) / 10)) else 0 end) then bad := bad || 'pet_hits'::text; end if;
  if public.jn(d, 'pet') > (case when ph > 0 then (public.jn(d, 'basic') + public.jn(d, 'repeat') + public.jn(d, 'forced_extra') + public.jn(d, 'bolt') + public.jn(d, 'auto'))::float8 * pet + ph + eps else 0 end) then bad := bad || 'pet'::text; end if;
  if (m->>'status_count')::bigint > (case when (s->>'freeze')::float8 + (s->>'silence')::float8 + (s->>'stun')::float8 > 0 then 1 + floor(t / 3.5) else 0 end) then bad := bad || 'status_count'::text; end if;
  x := public.jn(d, 'hook'); if x <> 0 and not exists (select 1 from unnest(array[0.02, 0.04, 0.08]) q where abs(public.g_round(hp * q * (s->>'cast')::int) - x) < 0.5) then bad := bad || 'hook'::text; end if;
  x := public.jn(d, 'dash_counter'); if x <> 0 and (dc < 1 or abs(x / dc - round(x / dc)) > 1e-6 or round(x / dc) > cap[4]) then bad := bad || 'dash_counter'::text; end if;
  x := public.jn(d, 'dive_counter'); if x <> 0 and (dd < 1 or abs(x / dd - round(x / dd)) > 1e-6 or round(x / dd) > cap[5]) then bad := bad || 'dive_counter'::text; end if;
  if public.jn(d, 'dash_counter') + public.jn(d, 'dive_counter') > cap[6] + eps then bad := bad || 'counters'::text; end if;
  tries := case when not boss then 0 when (s->>'ratio')::float8 >= 2.5 then 1 else 2 end; if ss + sf > tries then bad := bad || 'sig_count'::text; end if;
  if abs(public.jn(d, 'sig') - ss * sig1) > 1 then bad := bad || 'sig'::text; end if;
  if p_win then
    req := hp * case when flow then 0.92 else 1 end + public.g_round(hp * (s->>'heal')::float8) * sf;
    if (m->>'final_hp')::float8 > 0 then bad := bad || 'final_hp'::text; end if;
    if total < req - tol then bad := bad || 'damage'::text; end if;
    cap0 := public.g_caps(s, t - tl, h, mm, calm, guard, dh, dr, df, db, da, dc, dd, pet, ss, sig1, hp);
    if t - tl <= 0 or cap0[7] < req then bad := bad || 'min_time'::text; end if;
  elsif (m->>'final_hp')::float8 > hp then bad := bad || 'final_hp'::text; end if;
  return bad;
end $$;
create or replace function public.g_caps(s jsonb, t float8, h float8, mm int, calm float8, guard boolean, dh float8, dr float8, df float8, db float8, da float8, dc float8, dd float8, pet float8, ss int, sig1 float8, hp float8) returns float8[] language plpgsql immutable set search_path = '' as $$
#variable_conflict use_column
declare n float8 := floor(h * greatest(0, t)) + 1; cc float8 := least(h, 12) * greatest(0, t) + 1; q float8 := floor(cc / (s->>'step')::int); l float8 := 0; m float8 := 2.6 * calm + 1 + 0.4 * (mm - 1); x float8 := greatest(0, t - 2.1); j float8 := 0;
begin
  if db > 0 then l := least(floor(cc / 10), 1 + floor(greatest(0, t) / 0.75)); end if;
  if t >= 2.1 then j := greatest(mm, case when guard then 1.5 else 0 end) * dc + mm * dc * x / m + 1; end if;
  return array[n, q, l, case when t < 2.1 then 0 else mm + floor(mm * x / m) end, case when not guard or t < 5.1 then 0 else 1 + floor((t - 5.1) / (2.6 * calm + 3.75)) end, j,
    (n * dh + n * dr + q * df + l * db + case when da > 0 then (n + 1) * da else 0 end) * (1 + pet) + public.g_round(hp * 0.08 * (s->>'cast')::int) + j + ss * sig1 + case when pet > 0 then 1 + floor(greatest(0, t - 4) / 10) else 0 end];
end $$;

-- 전투 시작 (act에서 부름. 이 아래의 a_ 함수는 모두 저장 데이터를 받아 바뀐 저장 데이터와 결과를 돌려줌)
create or replace function public.a_battle_start(u uuid, c jsonb, st jsonb, a jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
#variable_conflict use_column
declare
  v_map text := a->>'map'; v_depth text := a->>'depth'; v_rough int; v_bait text := coalesce(a->>'bait', 'basic'); v_lv int := public.jn(st, 'level')::int; m jsonb; g jsonb; f public.game_fish; v_id text; v_cm int; sc public.game_school; v_spot int := -1; lesson int := 0; giant boolean := false; rsv boolean := false;
  luck float8; b public.game_battles; v_now timestamptz := public.g_now(); fresh boolean := false; k text; cl public.game_clock;
begin
  select * into b from public.game_battles x where x.uid = u and x.state = 'open';
  if found then if b.ends_at > v_now then perform public.g_fail('BATTLE_ACTIVE', b.id::text); end if; update public.game_battles set state = 'expired', done_at = v_now where id = b.id; end if;
  insert into public.game_clock (uid) values (u) on conflict do nothing; select * into cl from public.game_clock x where x.uid = u for update;
  if cl.start_at > v_now - interval '4 seconds' then perform public.g_fail('TOO_FAST'); end if;
  select x into m from jsonb_array_elements(c->'maps') x where x->>'id' = v_map;
  if m is null or v_depth is null or v_depth not in ('shallow', 'mid', 'deep') or a->>'rough' !~ '^[0-2]$' or not (c->'baits') ? v_bait then perform public.g_fail('BAD_REQUEST'); end if;
  v_rough := (a->>'rough')::int; if v_lv < (m->>'lv')::int or v_rough > public.g_rough(c, st, v_map) then perform public.g_fail('LOCKED'); end if;
  if jsonb_array_length(st->'cargo') >= (c #>> array['items', st #>> '{equipped,boats}', 'cargo'])::int then perform public.g_fail('HOLD_FULL'); end if;
  -- 파괴된 장비를 낀 채로는 싸울 수 없음. 바꿔 낄 것이 하나도 없을 때만 강화하지 않은 능력치로 허용 (골드가 없어도 막다른 길이 되지 않게)
  for k in select * from unnest(array['rods', 'reels', 'lines', 'earrings', 'necklaces', 'bracelets']) loop
    if public.g_broken(st, k, st #>> array['equipped', k]) and (k not in ('rods', 'reels', 'lines') or exists (select 1 from jsonb_array_elements_text(st #> array['owned', k]) y where not public.g_broken(st, k, y))) then perform public.g_fail('BROKEN_GEAR', k); end if; end loop;
  if v_depth = 'deep' and public.jn(st, 'towDebt') > 0 and not (a->'lesson' = 'true'::jsonb and public.jn(st, 'lesson') < 3) then perform public.g_fail('DEBT'); end if; -- 예인 외상이 남아 있으면 깊은 구역에는 갈 수 없음
  if v_bait <> 'basic' then
    if public.jn(st, 'baits', v_bait) < 1 then perform public.g_fail('NO_BAIT'); end if;
    st := public.jinc(st, -1, 'baits', v_bait); if public.jn(st, 'baits', v_bait) < 1 and st->>'equippedBait' = v_bait then st := st || '{"equippedBait": "basic"}'; end if; end if;
  if jsonb_typeof(a->'spot') = 'number' and a->>'spot' ~ '^[0-9]{1,2}$' then v_spot := (a->>'spot')::int; end if;
  if v_spot >= 0 then
    insert into public.game_school (uid, map, spot, stock, fresh) values (u, v_map, v_spot, (c #>> '{school,stock,0}')::int + floor(public.g_rand() * 3)::int, 0) on conflict do nothing;
    select * into sc from public.game_school x where x.uid = u and x.map = v_map and x.spot = v_spot; fresh := sc.fresh > 0; end if;
  g := public.g_gear(c, st); k := v_map || ':' || v_rough;
  if a->'lesson' = 'true'::jsonb and public.jn(st, 'lesson') < 3 then lesson := public.jn(st, 'lesson')::int + 1;
  elsif a->'giant' = 'true'::jsonb then
    if cl.sea_at > v_now - interval '95 seconds' then perform public.g_fail('TOO_FAST', 'sea'); end if; giant := true; update public.game_clock set sea_at = v_now where uid = u; end if;
  if lesson > 0 then v_id := (array['fish_1', 'fish_3', 'fish_4'])[lesson]; v_rough := 0;
  elsif v_rough > 0 and v_depth = 'deep' and public.jn(st, 'pity', k) >= 15 then rsv := true; v_id := m->>'boss';
  elsif v_bait = 'boss' then v_id := m->>'boss';
  elsif giant then v_id := public.g_giant(c, v_map, (g->>'P')::float8, v_rough);
  else v_id := public.g_pick(c, v_map, v_depth, v_rough, (c #>> array['baits', v_bait, 'boost'])::float8, v_spot >= 0, st #>> '{quest,today}' = v_map); end if;
  select * into f from public.game_fish x where x.id = v_id;
  luck := (c #>> array['baits', v_bait, 'boost'])::float8 + case when v_spot >= 0 then 0.3 else 0 end + case when fresh then (c #>> '{school,luck}')::float8 else 0 end + (c #>> array['rough', v_rough::text, 'luck'])::float8 + public.jn(st, 'points', 'luck') * 0.03;
  v_cm := public.g_size(c, f, luck);
  if rsv then -- 천장: 처음 정해진 보스가 잡힐 때까지 그대로
    insert into public.game_reserve (uid, map, rough, fish, cm10) values (u, v_map, v_rough, v_id, v_cm) on conflict do nothing;
    select x.cm10 into v_cm from public.game_reserve x where x.uid = u and x.map = v_map and x.rough = v_rough; end if;
  g := public.g_fight(c, g, f, v_cm, v_rough, 1, lesson > 0) || jsonb_build_object('spot', v_spot, 'lesson', lesson, 'today', st #>> '{quest,today}' = v_map, 'rsv', rsv, 'xp', greatest(1, public.jn(st, 'xpBoost')));
  insert into public.game_battles (uid, kind, map, depth, rough, fish, cm10, max_hp, snap, at, ends_at) values (u, 'fishing', v_map, v_depth, v_rough, v_id, v_cm, (g->>'hp')::bigint, g, v_now, v_now + interval '900 seconds') returning * into b;
  update public.game_clock set start_at = v_now where uid = u;
  return jsonb_build_object('st', st, 'r', jsonb_build_object('battle', b.id, 'fish', v_id, 'hp', b.max_hp, 'rank', c #> array['sizes', public.g_sizeidx(c, f, v_cm)::text, 'k'], 'rough', v_rough, 'reserved', rsv, 'giant', giant, 'lesson', lesson, 'fresh', fresh, 'gear', jsonb_build_object('A', g->'A', 'H', g->'H', 'ratio', g->'ratio', 'flow', g->'flow'), 'rules', 'v3.0', 'started', floor(extract(epoch from b.at) * 1000)::bigint, 'ends', floor(extract(epoch from b.ends_at) * 1000)::bigint));
end $$;

-- 전투 끝. 통과한 포획만 크기를 밝히고 보상을 줌. 놓침·중단·시간 초과·위조는 보상이 없음
-- a: {id, outcome, summary, quest}. quest: 일일 퀘스트에만 쓰는 횟수 {combo, guard, counter}
create or replace function public.a_battle_finish(u uuid, c jsonb, st jsonb, a jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
#variable_conflict use_column
declare
  b public.game_battles; v_now timestamptz := public.g_now(); ms bigint; o text := a->>'outcome'; m jsonb := a->'summary'; bad text[] := '{}'; f public.game_fish; v_cup jsonb; won boolean; n numeric; ex jsonb := coalesce(a->'quest', '{}'); ev jsonb := '{}'; cn numeric; hook8 boolean;
begin
  select * into b from public.game_battles x where x.id::text = a->>'id' and x.uid = u for update;
  if not found then perform public.g_fail('NO_BATTLE'); end if; if b.state <> 'open' then perform public.g_fail('BATTLE_CLOSED', b.state); end if;
  if o is null or o not in ('caught', 'failed', 'abandoned') then perform public.g_fail('BAD_REQUEST'); end if;
  ms := floor(extract(epoch from v_now - b.at) * 1000);
  if v_now > b.ends_at then o := 'expired'; end if;
  if o in ('caught', 'failed') then if not public.g_shape(m) then bad := array['format']; else bad := public.g_judge(b.snap, m, ms, o = 'caught'); end if; end if;
  if cardinality(bad) > 0 then o := 'rejected'; end if;
  update public.game_battles set state = o, done_at = v_now, summary = case when octet_length(coalesce(m::text, '')) < 4000 then m end, note = nullif(array_to_string(bad, ','), '') where id = b.id returning * into b;
  select * into f from public.game_fish x where x.id = b.fish; won := o = 'caught';
  if b.kind = 'cup' then return jsonb_build_object('st', st, 'r', public.cup_done(u, b, o)); end if;
  if o not in ('caught', 'failed') then return jsonb_build_object('st', st, 'r', jsonb_build_object('outcome', o, 'why', to_jsonb(bad))); end if;
  -- 싸우는 동안의 일일·주간 퀘스트 (놓쳐도 셈)
  cn := case when (b.snap->>'c')::float8 > 0 then round(public.jn(m, 'damage_by_source', 'dash_counter') / greatest(1, public.g_round((b.snap->>'hp')::float8 * (b.snap->>'c')::float8))) else 0 end;
  hook8 := public.jn(m, 'damage_by_source', 'hook') > 0 and abs(public.jn(m, 'damage_by_source', 'hook') - public.g_round((b.snap->>'hp')::float8 * 0.08 * (b.snap->>'cast')::int)) < 0.5;
  ev := jsonb_build_object('counter', cn, 'perfect', case when hook8 then 1 else 0 end, 'sig', public.jn(m, 'sig_success_count'), 'combo', least(30, public.jn(m, 'basic_hits'), greatest(0, public.jn(ex, 'combo'))),
    'guard', trunc(least(greatest(0, public.jn(ex, 'guard')), case when ms < 5100 then 0 else 1 + floor((ms / 1000.0 - 5.1) / (2.6 * (b.snap->>'calm')::float8 + 3.75)) end)));
  if not won then return jsonb_build_object('st', public.g_event(c, st, ev), 'r', jsonb_build_object('outcome', 'failed')); end if;
  return public.g_reward(u, c, st, b, f, ev);
end $$;

create or replace function public.g_reward(u uuid, c jsonb, st jsonb, b public.game_battles, f public.game_fish, ev jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
#variable_conflict use_column
declare
  si int := public.g_sizeidx(c, f, b.cm10); sz jsonb := c->'sizes'->si; rk text := sz->>'k'; R jsonb := c->'rough'->b.rough; cm numeric := b.cm10 / 10.0; price bigint; old jsonb := st->'dex'->f.id; lv0 int := public.jn(st, 'level')::int; gold0 numeric := public.jn(st, 'gold'); xp bigint; item jsonb;
  spot int := (b.snap->>'spot')::int; k text := b.map || ':' || b.rough; mats jsonb := '[]'; sk text; big int; n int; found int := 0; first int := 0; pr jsonb; x float8; w jsonb; sc public.game_school; school jsonb; lesson int := (b.snap->>'lesson')::int; opened int := 0; okc boolean; trade numeric := public.jn(st, 'points', 'trade') * 0.01; tx int := public.g_tx(c, st); -- trade: 잡은 순간의 상술. 나중에 포인트를 바꿔도 이 물고기의 값은 그대로
begin
  price := public.g_round(f.price * (sz->>'price')::float8 * (R->>'gold')::float8 * case when (b.snap->>'today')::boolean then (c #>> '{today,gold}')::float8 else 1 end * (c #>> '{rate,gold}')::float8);
  st := public.jset(st, jsonb_build_object('count', public.jn(old, 'count') + 1, 'maxCm', greatest(public.jn(old, 'maxCm'), cm), 'rg', greatest(public.jn(old, 'rg'), b.rough)), 'dex', f.id);
  if f.grade = 4 then st := public.jinc(st, 1, 'legendCaught'); end if; if si = 5 then st := public.jinc(st, 1, 'rec', 'big'); end if;
  ev := ev || jsonb_build_object('catch', 1, 'rankA', case when si >= 2 then 1 else 0 end, 'rankS', case when si >= 3 then 1 else 0 end, 'rare', case when f.grade >= 2 then 1 else 0 end, 'hero', case when f.grade >= 3 then 1 else 0 end, 'spot', case when spot >= 0 then 1 else 0 end, 'boss', case when f.grade = 5 then 1 else 0 end, 'roughBoss', case when f.grade = 5 and b.rough > 0 then 1 else 0 end);
  st := public.g_event(c, st, ev);
  if spot >= 0 then -- 물고기 떼: 몇 마리 잡으면 다른 곳으로 옮겨 감
    update public.game_school q set fresh = case when q.stock <= 1 then (c #>> '{school,fresh}')::int else greatest(0, q.fresh - 1) end, stock = case when q.stock <= 1 then (c #>> '{school,stock,0}')::int + floor(public.g_rand() * 3)::int else q.stock - 1 end
      where q.uid = u and q.map = b.map and q.spot = (b.snap->>'spot')::int returning * into sc;
    school := jsonb_build_object('spot', spot, 'stock', sc.stock, 'fresh', sc.fresh); end if;
  -- 천장: 거친 바다 이상의 깊은 구역에서 보스가 아닌 물고기를 잡을 때만 오르고, 그 바다의 보스를 잡으면 0
  if lesson = 0 and b.rough > 0 then
    if f.grade = 5 then st := public.jset(st, '0', 'pity', k); delete from public.game_reserve q where q.uid = u and q.map = b.map and q.rough = b.rough;
    elsif b.depth = 'deep' then st := public.jset(st, to_jsonb(least(15, public.jn(st, 'pity', k) + 1)), 'pity', k); end if; end if;
  if f.grade = 5 and b.rough > 0 then -- 전리품
    big := public.jn(c, 'drop', 'big', rk)::int; select s.key into sk from jsonb_each(c->'sets') s where s.value->>'boss' = b.map;
    n := ((c #>> array['drop', 'scale', b.rough::text])::int + case when sk is null then big else 0 end) * tx; st := public.jinc(st, n, 'mats', 'scale', b.map); mats := mats || jsonb_build_array(jsonb_build_array('scale', b.map, n));
    if sk is not null then n := ((c #>> array['drop', 'shard', b.rough::text])::int + big) * tx; st := public.jinc(st, n, 'mats', 'shard', sk); mats := mats || jsonb_build_array(jsonb_build_array('shard', sk, n)); end if; end if;
  xp := public.g_round(f.xp * (sz->>'xp')::float8 * (R->>'xp')::float8 * (c #>> '{rate,xp}')::float8 * greatest(tx, (b.snap->>'xp')::float8)); st := public.g_xp(c, st, xp); -- 테스터 모드와 쿠폰은 곱하지 않고 높은 쪽만
  if f.grade = 5 and b.rough < 2 and public.jn(st, 'roughOpen', b.map) < b.rough + 1 then opened := b.rough + 1; st := public.jset(st, to_jsonb(opened), 'roughOpen', b.map); end if;
  if f.grade = 5 then first := case when st->'pearlLog' ? ('boss_' || f.id) then 0 else 10 end; st := public.g_pearl(c, st, 'boss_' || f.id, 10); end if;
  pr := c->'pearl'->'grade'->f.grade;
  if jsonb_typeof(pr) = 'object' and public.g_rand() < (pr->>'p')::float8 * (c #>> array['pearl', 'sea', f.tier::text])::float8 * (c #>> array['pearl', 'rough', b.rough::text])::float8 * (case when f.tier <= public.g_far(c, public.jn(st, 'level')::int) - (c #>> '{pearl,top}')::int then (c #>> '{pearl,low}')::float8 else 1 end) then
    x := public.g_rand(); for w in select q from jsonb_array_elements(pr->'n') q loop found := (w->>0)::int; x := x - (w->>1)::float8; exit when x < 0; end loop;
    found := greatest(0, least(found * (c #>> array['pearl', 'many', b.rough::text])::int * tx, (c #>> '{pearl,day}')::int * tx - public.jn(st, 'quest', 'pearl')::int, (c #>> '{pearl,all}')::int * tx - public.jn(st, 'quest', 'free')::int)); -- 한도를 넘은 만큼은 보관하지 않음
    st := public.jinc(public.jinc(public.jinc(st, found, 'pearls'), found, 'quest', 'pearl'), found, 'quest', 'free'); end if;
  if lesson > 0 then st := st || jsonb_build_object('lesson', greatest(public.jn(st, 'lesson'), lesson)) || case when lesson >= 3 then '{"tutorialVer": 2}'::jsonb else '{}'::jsonb end; end if;
  item := jsonb_build_object('uid', b.id, 'id', f.id, 'img', f.img, 'name', f.name, 'icon', f.icon, 'grade', c->'grades'->f.grade, 'rank', rk, 'cm', cm, 'price', price, 'rough', b.rough, 'trade', trade);
  st := jsonb_set(st, '{cargo}', (st->'cargo') || jsonb_build_array(item));
  okc := lesson = 0 and not coalesce(st->'cheat' = 'true'::jsonb, false) and not public.g_held(c, u);
  insert into public.game_catches (id, uid, fish, cm10, rough, at, season, ok) values (b.id, u, f.id, b.cm10, b.rough, b.done_at, public.g_season(), okc) on conflict do nothing;
  insert into public.game_src (uid, src) values (u, 'catch:' || b.id);
  st := public.g_titles(c, st);
  return jsonb_build_object('st', st, 'r', jsonb_build_object('outcome', 'caught', 'catch', b.id, 'fish', f.id, 'cm', cm, 'rank', rk, 'price', price, 'trade', trade, 'xp', xp, 'from', lv0, 'level', st->'level', 'gold', public.jn(st, 'gold') - gold0, 'first', first, 'pearl', found, 'mats', mats, 'isNew', old is null, 'isRec', old is not null and cm > public.jn(old, 'maxCm'),
    'opened', opened, 'school', school, 'item', item, 'ranked', okc, 'combo', ev->'combo', 'lesson', lesson));
end $$;
create or replace function public.g_season() returns int language sql stable set search_path = '' as $$ select coalesce((select (c.val->>'n')::int from public.game_config c where c.key = 'season'), 2) $$;

-- ---------- 부두와 양식장에서 하는 일 ----------
create or replace function public.g_pay(st jsonb, cur text, n numeric) returns jsonb language plpgsql immutable set search_path = '' as $$
#variable_conflict use_column
begin
  if n < 0 or public.jn(st, cur) < n then perform public.g_fail(case when cur = 'pearls' then 'NO_PEARL' else 'NO_GOLD' end); end if;
  return st || jsonb_build_object(cur, public.jn(st, cur) - n);
end $$;
create or replace function public.g_own(st jsonb, cat text, id text) returns boolean language sql immutable set search_path = '' as $$ select coalesce(st #> array['owned', cat] ? id, false) $$;
-- 물고기 하나를 지금 팔 때의 값. 상술은 잡을 때 적어 둔 값(trade)을 씀. 양식장 물고기(farm)에는 테스터 배율을 곱하지 않음 (게임의 sellMult와 같음)
drop function if exists public.g_sell(jsonb, jsonb);
create or replace function public.g_sell(c jsonb, st jsonb, p_fish jsonb) returns bigint language sql immutable set search_path = '' as $$
  select public.g_round(public.jn(p_fish, 'price')::float8 * ((c #>> '{rate,sell}')::float8 + coalesce((p_fish->>'trade')::float8, public.jn(st, 'points', 'trade')::float8 * 0.01)) * case when p_fish ? 'farm' then 1 else public.g_tx(c, st) end) $$;
-- 예전 물고기: 포인트를 바꾸기 전에 지금의 상술을 적어 둠
create or replace function public.g_stamp(st jsonb) returns jsonb language plpgsql immutable set search_path = '' as $$
#variable_conflict use_column
declare t jsonb := jsonb_build_object('trade', public.jn(st, 'points', 'trade') * 0.01);
begin
  st := jsonb_set(st, '{cargo}', (select coalesce(jsonb_agg(t || e.v order by e.o), '[]') from jsonb_array_elements(st->'cargo') with ordinality e(v, o)));
  return jsonb_set(st, '{farm,pens}', (select coalesce(jsonb_agg(case when jsonb_typeof(e.v->'src') = 'object' then jsonb_set(e.v, '{src}', t || (e.v->'src')) else e.v end order by e.o), '[]') from jsonb_array_elements(st #> '{farm,pens}') with ordinality e(v, o)));
end $$;
-- 물고기로 번 돈(판매·요리·양식)에서는 예인 외상의 몫을 먼저 갚음. g_debt: 이번에 갚을 돈, g_earn: 나머지를 받은 기록 (p_sold: 번 골드의 기록에 더할 값. 테스터 배율을 뺀 것)
create or replace function public.g_debt(c jsonb, st jsonb, n numeric) returns numeric language sql immutable set search_path = '' as $$ select least(public.jn(st, 'towDebt'), ceil(n * (c #>> '{tow,debt}')::int / 100)) $$;
drop function if exists public.g_earn(jsonb, jsonb, numeric);
create or replace function public.g_earn(c jsonb, st jsonb, n numeric, p_sold numeric) returns jsonb language sql immutable set search_path = '' as $$ select public.jinc(public.jinc(public.jinc(st, n - public.g_debt(c, st, n), 'gold'), -public.g_debt(c, st, n), 'towDebt'), p_sold, 'rec', 'sold') $$;
-- 낚시하는 중에는 장비와 포인트를 바꿀 수 없음
create or replace function public.g_idle(u uuid) returns void language plpgsql stable set search_path = '' as $$
#variable_conflict use_column
declare k text;
begin select b.id::text into k from public.game_battles b where b.uid = u and b.state = 'open' and b.ends_at > public.g_now(); if k is not null then perform public.g_fail('BATTLE_ACTIVE', k); end if; end $$;
-- 이번 주에 산 횟수를 세는 칸 (월요일 새벽 5시에 비움)
create or replace function public.g_week(st jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
#variable_conflict use_column
declare w text := public.cup_week(public.cup_day())::text;
begin if st #>> '{farm,week}' is distinct from w then st := jsonb_set(jsonb_set(st, '{farm,week}', to_jsonb(w)), '{farm,buy}', '{}'); end if; return st; end $$;
-- 퀘스트 골드의 기준: 갈 수 있는 해역 가운데 (물고기 평균 값 x 열어 둔 난이도의 시세)가 가장 큰 곳
create or replace function public.g_qfish(c jsonb, st jsonb) returns float8 language sql immutable set search_path = '' as $$
  select max((m->>'avg')::float8 * (c #>> array['rough', public.g_rough(c, st, m->>'id')::text, 'gold'])::float8) from jsonb_array_elements(c->'maps') m where (m->>'lv')::int <= public.jn(st, 'level') $$;
create or replace function public.g_goal(c jsonb, st jsonb, g jsonb) returns boolean language plpgsql stable set search_path = '' as $$
#variable_conflict use_column
declare t text := g->>0; n numeric := (g->>1)::numeric; v numeric; x text := g->>2;
begin
  v := case t when 'total' then (select coalesce(sum(public.jn(e.value, 'count')), 0) from jsonb_each(st->'dex') e) when 'own' then (select sum(jsonb_array_length(st #> array['owned', k]) - 1) from unnest(array['rods','reels','lines','boats']) k)
    when 'boss' then case when st->'dex' ? (select m->>'boss' from jsonb_array_elements(c->'maps') m where m->>'id' = x) then 1 else 0 end when 'kind' then (select count(*) from public.game_fish f where f.map = x and st->'dex' ? f.id)
    when 'forge' then public.jn(st, 'rec', 'top') when 'rest' then public.jn(st, 'restaurantTier') when 'letter' then 1 when 'rough' then (select count(*) from jsonb_each(st->'roughOpen') e where public.jn(st, 'roughOpen', e.key) >= 2)
    when 'rankS' then (select count(*) from public.game_fish f where (public.jn(st, 'dex', f.id, 'maxCm') - f.min) / greatest(0.1, f.max - f.min) + 0.000001 >= 0.75 and st->'dex' ? f.id) when 'dex' then (select count(*) from jsonb_object_keys(st->'dex')) else 0 end;
  return coalesce(v, 0) >= n;
end $$;
-- 강화. 장비마다 기록: enhancements 지금 단계, maxEnh 가장 높이 올라간 단계, forgeFever 실패 횟수(maxEnh의 다음 목표로 셈), broken 파괴됨, brokenAt 파괴될 때의 목표 단계, pearlGate 연 진주 돌파의 수(보스 장비와 악세서리)
drop function if exists public.g_odds(jsonb, text, int, boolean, float8), public.g_odds(jsonb, text, int, boolean, numeric);
create or replace function public.g_fcap(c jsonb, id text) returns int language sql immutable set search_path = '' as $$ select (c #>> array[case when public.g_kind(c, id) = '' then 'shop' else 'pforge' end, 'max'])::int $$;
create or replace function public.g_max(st jsonb, cat text, id text) returns int language sql immutable set search_path = '' as $$ select greatest(public.g_lv(st, cat, id), public.jn(st, 'maxEnh', id)::int) $$;
-- to 단계에 도전하는 1회 강화비(골드)
create or replace function public.g_fcost(c jsonb, id text, lv int) returns numeric language sql immutable set search_path = '' as $$
  select case public.g_kind(c, id) when '' then (c #>> array['shop', 'cost', id, (lv - 1)::text])::numeric when 'boss' then (c #>> array['pforge', 'gold', (lv - 1)::text])::numeric
    else (c #>> array['pforge', 'gold', (lv - 1)::text])::numeric * (c #>> '{pforge,accRate}')::int * (c #>> array['items', id, 'tier'])::int / 100 end $$;
-- lv까지 올라가 있으려면 열려 있어야 하는 진주 돌파의 수
create or replace function public.g_gates(c jsonb, id text, lv int) returns int language sql immutable set search_path = '' as $$ select case when public.g_kind(c, id) = '' then 0 else (select count(*)::int from jsonb_array_elements_text(c #> '{pforge,gate,at}') x where x::int <= lv) end $$;
-- 강화가 아닌 길(우편, 쿠폰)로 단계가 오름. 파괴된 것은 고쳐지고, 넘어선 진주 돌파는 연 것으로 봄
create or replace function public.g_raise(c jsonb, st jsonb, cat text, id text, lv int) returns jsonb language plpgsql immutable set search_path = '' as $$
#variable_conflict use_column
begin
  if lv > public.g_max(st, cat, id) then st := public.jset(public.jset(st, to_jsonb(lv), 'maxEnh', id), '0', 'forgeFever', id); end if;
  st := public.jset(public.jset(st, to_jsonb(lv), 'enhancements', cat, id), 'false', 'broken', cat, id) #- array['brokenAt', id];
  if public.g_gates(c, id, lv) > public.jn(st, 'pearlGate', id) then st := public.jset(st, to_jsonb(public.g_gates(c, id, lv)), 'pearlGate', id); end if; return st;
end $$;
-- 하락과 파괴가 생기기 전의 기록을 한 번만 옮김: 지금 단계를 가장 높은 단계로, 이미 넘어선 진주 돌파는 연 것으로 (다시 내지 않음). forgeVer 3: 돌파 단계가 +4, +6, +8로 바뀜. 이미 연 수는 줄지 않음
create or replace function public.g_forgefix(c jsonb, st jsonb) returns jsonb language plpgsql immutable set search_path = '' as $$
#variable_conflict use_column
declare id text; cat text; mx int;
begin
  if st->'forgeVer' = '3'::jsonb then return st; end if;
  for id, cat in select e.key, e.value->>'cat' from jsonb_each(c->'items') e where e.value->>'cat' <> 'boats' loop
    mx := least(public.g_fcap(c, id), public.g_max(st, cat, id));
    if mx > 0 then st := public.jset(st, to_jsonb(mx), 'maxEnh', id); end if;
    if public.g_gates(c, id, mx) > 0 then st := public.jset(st, to_jsonb(greatest(public.g_gates(c, id, mx), public.jn(st, 'pearlGate', id)::int)), 'pearlGate', id); end if;
    if public.jn(st, 'forgeFever', id) > 0 then st := public.jset(st, to_jsonb(least(public.jn(st, 'forgeFever', id), coalesce((c #>> array[case when public.g_kind(c, id) = '' then 'shop' else 'pforge' end, 'fails', mx::text])::int, 0))), 'forgeFever', id); end if;
    if public.g_broken(st, cat, id) and public.jn(st, 'brokenAt', id) < 1 then st := public.jset(st, to_jsonb(least(public.g_fcap(c, id), public.g_lv(st, cat, id) + 1)), 'brokenAt', id); end if;
  end loop;
  return st || jsonb_build_object('maxEnh', coalesce(st->'maxEnh', '{}'), 'pearlGate', coalesce(st->'pearlGate', '{}'), 'brokenAt', coalesce(st->'brokenAt', '{}'), 'forgeVer', 3);
end $$;
-- 우편과 쿠폰의 보상. had: 이미 가지고 있어 바뀌지 않은 아이템의 번호
create or replace function public.g_gift(c jsonb, st jsonb, r jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
#variable_conflict use_column
declare k text; id text; n int; x jsonb; i int := 0; had jsonb := '[]'; cap int; L jsonb; v int; lv int;
begin
  if r->'tester' = 'true'::jsonb then st := st || '{"cheat": true}'; end if;
  v := least(jsonb_array_length(c->'need'), public.jn(r, 'level')::int); if v > public.jn(st, 'level') then st := st || jsonb_build_object('level', v, 'xp', 0); end if;
  v := least(10, public.jn(r, 'gear')::int);
  if v > 0 then foreach k in array array['rods', 'reels', 'lines'] loop
    for i in 1..v loop id := left(k, -1) || '_' || i; if not public.g_own(st, k, id) then st := jsonb_set(st, array['owned', k], (st #> array['owned', k]) || to_jsonb(id)); end if; end loop;
    st := public.g_raise(c, jsonb_set(st, array['equipped', k], to_jsonb(id)), k, id, greatest(public.g_lv(st, k, id), least(16, public.jn(r, 'enh')::int))); end loop; end if;
  v := least(8, public.jn(r, 'boat')::int); if v > 0 then for i in 1..v loop id := 'boat_' || i; if not public.g_own(st, 'boats', id) then st := jsonb_set(st, '{owned,boats}', (st #> '{owned,boats}') || to_jsonb(id)); end if; end loop; st := jsonb_set(st, '{equipped,boats}', to_jsonb(id)); end if;
  v := least(2, public.jn(r, 'rough')::int); if v > 0 then for x in select * from jsonb_array_elements(c->'maps') loop if (x->>'lv')::int <= public.jn(st, 'level') then st := public.jset(st, to_jsonb(greatest(v, public.jn(st, 'roughOpen', x->>'id'))), 'roughOpen', x->>'id'); end if; end loop; end if;
  st := public.jinc(st, greatest(0, public.jn(r, 'gold')), 'gold'); v := greatest(0, public.jn(r, 'pearls'));
  if r->'tester' = 'true'::jsonb then st := public.jinc(st, v, 'pearls'); else st := public.g_give(c, st, v); end if; -- 테스터 쿠폰은 하루 한도와 상관없음
  for k in select * from jsonb_object_keys(case when jsonb_typeof(r->'bait') = 'object' then r->'bait' else '{}' end) loop if c->'baits' ? k then st := public.jinc(st, greatest(0, public.jn(r, 'bait', k)), 'baits', k); end if; end loop;
  i := 0;
  for x in select * from jsonb_array_elements(case when jsonb_typeof(r->'items') = 'array' then r->'items' else '[]' end) loop
    k := x->>0; id := x->>1; n := greatest(0, coalesce((x->>2)::int, 0));
    if k = 'amulet' then st := public.jinc(st, n, 'amulet'); elsif k = 'bead' then st := public.jinc(st, n, 'farm', 'beads'); elsif k in ('scale', 'shard') then st := public.jinc(st, n, 'mats', k, id);
    elsif k = 'captains' and c->'caps' ? id then if st->'captains' ? id then had := had || to_jsonb(i); else st := jsonb_set(st, '{captains}', (st->'captains') || to_jsonb(id)); end if;
    elsif c #>> array['items', id, 'cat'] = k then
      cap := case when k = 'boats' then 0 when public.g_kind(c, id) = '' then 16 else 9 end; lv := least(cap, n);
      if public.g_own(st, k, id) and lv <= public.g_lv(st, k, id) then had := had || to_jsonb(i);
      else if not public.g_own(st, k, id) then st := jsonb_set(st, array['owned', k], (st #> array['owned', k]) || to_jsonb(id)); end if;
        if lv > public.g_lv(st, k, id) then st := public.g_raise(c, st, k, id, lv); end if; end if; end if;
    i := i + 1;
  end loop;
  if public.jn(r, 'boost') > 0 then st := st || jsonb_build_object('forgeBoost', r->'boost', 'useBoost', true); end if;
  if public.jn(r, 'xp') > 1 then st := st || jsonb_build_object('xpBoost', least(10, public.jn(r, 'xp'))); end if;
  if r ? 'ship' then st := public.jset(st, r->'ship', 'gifts', 'ship'); end if;
  if public.jn(r, 'scale') > 0 then for x in select * from jsonb_array_elements(c->'maps') loop st := public.jinc(st, public.jn(r, 'scale'), 'mats', 'scale', x->>'id'); end loop; end if;
  if public.jn(r, 'shard') > 0 then for k in select * from jsonb_object_keys(c->'sets') loop st := public.jinc(st, public.jn(r, 'shard'), 'mats', 'shard', k); end loop; end if;
  if r->>'title' ~ '^[a-z]{2,12}[0-9]?$' and (not r ? 'until' or public.jn(r, 'until') > public.g_ms()) then
    if r ? 'until' then st := st || jsonb_build_object('king', r->'until'); end if;
    if not st->'titles' ? (r->>'title') then st := jsonb_set(st, '{titles}', (st->'titles') || (r->'title')) || jsonb_build_object('title', r->'title'); end if; end if;
  st := public.g_xp(c, st, 0); -- 레벨로 받는 진주
  return jsonb_build_object('st', st, 'had', had);
end $$;

-- 양식장: 지난 시간만큼 먹이를 먹고 자람. r0 넣을 때의 크기, putAt 넣은 시각, fed 먹이를 준 횟수, ate 실제로 먹은 시간(밀리초)
create or replace function public.g_grow(c jsonb, st jsonb, p_now bigint) returns jsonb language plpgsql stable set search_path = '' as $$
#variable_conflict use_column
declare p jsonb; eat float8; g int; i int; food float8; tx int := public.g_tx(c, st); -- tx: 먹이가 줄어드는 빠르기는 그대로이고 자라는 것만 빨라짐
begin
  for i in 0..jsonb_array_length(st #> '{farm,pens}') - 1 loop
    p := st #> array['farm', 'pens', i::text]; if jsonb_typeof(p) is distinct from 'object' then continue; end if;
    food := public.jn(p, 'food')::float8; eat := least(greatest(0, p_now - public.jn(p, 'at')::float8), food); select f.grade into g from public.game_fish f where f.id = p->>'id';
    if eat > 0 then food := food - eat; p := p || jsonb_build_object('food', case when food < 1 then 0 else food end, 'r', least(1, public.jn(p, 'r')::float8 + eat * greatest(1, public.jn(p, 'k')::float8) * tx / ((c #>> array['farm', 'hours', g::text])::float8 * 3600000)), 'ate', public.jn(p, 'ate')::float8 + eat) || case when food < 1 then '{"k": 1}'::jsonb else '{}'::jsonb end; end if;
    st := jsonb_set(st, array['farm', 'pens', i::text], p || jsonb_build_object('at', p_now));
  end loop;
  return jsonb_set(st, '{farm,clock}', to_jsonb(p_now));
end $$;
-- 놓아줄 때의 보상: 자란 만큼. why가 비어 있어야 놓아줄 수 있음
create or replace function public.g_free(c jsonb, p jsonb, p_now bigint) returns jsonb language plpgsql stable set search_path = '' as $$
#variable_conflict use_column
declare f public.game_fish; r float8 := public.jn(p, 'r')::float8; r0 float8 := public.jn(p, 'r0')::float8; k float8; b bigint; q bigint; sea float8; why text := '';
begin
  select * into f from public.game_fish x where x.id = p->>'id'; sea := (c #>> array['farm', 'sea', f.tier::text])::float8;
  k := least(1, greatest(0, r - r0) / 0.96); b := public.g_round(public.g_round((c #>> array['farm', 'bead', f.grade::text])::float8 * sea) * k); q := public.g_round((c #>> array['farm', 'pearl', f.grade::text])::float8 * sea * k);
  why := case when r < 0.96 - 1e-9 then 'size' when r - r0 < 0.04 - 1e-9 then 'grow' when p_now - public.jn(p, 'putAt') < 21600000 then 'time' when public.jn(p, 'fed') < 1 or public.jn(p, 'ate') <= 0 then 'food' when b < 1 and q < 1 then 'none' else '' end;
  return jsonb_build_object('bead', b, 'pearl', q, 'why', why);
end $$;

-- 테스터의 이야기 단계 이동: n번째 퀘스트를 막 시작하는 때로 맞춤 (게임의 storyPast와 같은 규칙)
-- 레벨(그 해역이 열리는 레벨), 식당, 도감은 모자란 만큼만 올리고 이미 이룬 것은 줄이지 않음. 지나친 퀘스트의 보상은 주지 않음
create or replace function public.g_jump(c jsonb, st jsonb, n int) returns jsonb language plpgsql stable set search_path = '' as $$
#variable_conflict use_column
declare top int := jsonb_array_length(c->'story'); past jsonb; m jsonb; v_lv int; dex jsonb := coalesce(st->'dex', '{}'); need int; f record;
begin
  select coalesce(jsonb_agg(q.v order by q.o), '[]') into past from jsonb_array_elements(c->'story') with ordinality q(v, o) where q.o <= n;
  select q into m from jsonb_array_elements(c->'maps') q where q->>'id' = c #>> array['story', least(n, top - 1)::text, 'map']; v_lv := (m->>'lv')::int;
  -- 도감: 지나온 바다는 보스를 뺀 모두, 지금 바다는 지나온 목표만큼, 보스는 잡는 퀘스트를 지난 곳만. 이미 낚은 것부터 셈
  for f in select * from (
      select g.id, g.min, g.max, g.grade, g.map, g.ord, (y->>'lv')::int as lv, row_number() over (partition by g.map, g.grade = 5 order by dex ? g.id desc, g.ord) as k from public.game_fish g join jsonb_array_elements(c->'maps') y on y->>'id' = g.map) q
    where not dex ? q.id and case when q.grade = 5 then exists (select 1 from jsonb_array_elements(past) p where p #>> '{goal,0}' = 'boss' and p #>> '{goal,2}' = q.map) when n >= top or q.lv < v_lv then true
      else q.k <= (select coalesce(max((p #>> '{goal,1}')::int), 0) from jsonb_array_elements(past) p where p #>> '{goal,0}' = 'kind' and p #>> '{goal,2}' = q.map or p #>> '{goal,0}' = 'total' and p->>'map' = q.map) end
    order by q.ord loop
    dex := dex || jsonb_build_object(f.id, jsonb_build_object('count', 1, 'maxCm', round(f.min + (f.max - f.min) * 0.5, 1), 'rg', 0)); end loop;
  -- 크기 S 이상을 모으는 퀘스트를 지났으면 그 수만큼은 S로
  select coalesce(max((p #>> '{goal,1}')::int), 0) into need from jsonb_array_elements(past) p where p #>> '{goal,0}' = 'rankS';
  for f in select * from (select g.id, g.min, g.max, g.ord, (public.jn(dex, g.id, 'maxCm') - g.min) / greatest(0.1, g.max - g.min) + 0.000001 >= 0.75 as s from public.game_fish g where dex ? g.id) q order by q.s desc, q.ord limit need loop
    if not f.s then dex := public.jset(dex, to_jsonb(least(f.max, ceil((f.min + (f.max - f.min) * 0.8) * 10) / 10)), f.id, 'maxCm'); end if; end loop;
  if public.jn(st, 'level') < v_lv then st := st || jsonb_build_object('level', v_lv, 'xp', 0); end if;
  if n > 0 then st := st || '{"lesson": 3, "tutorialVer": 2}'; end if;
  return st || jsonb_build_object('story', n, 'heard', n, 'currentMapId', m->'id', 'dex', dex,
    'restaurantTier', greatest(1, public.jn(st, 'restaurantTier'), (select max((p #>> '{goal,1}')::int) from jsonb_array_elements(past) p where p #>> '{goal,0}' = 'rest')),
    'letters', (select coalesce(jsonb_agg(q.p #> '{goal,2}' order by q.o), '[]') from jsonb_array_elements(past) with ordinality q(p, o) where q.p #>> '{goal,0}' = 'letter'),
    'pages', case when n > 0 then '["open"]'::jsonb else '[]'::jsonb end || (select coalesce(jsonb_agg(x order by q.o), '[]') from jsonb_array_elements(past) with ordinality q(p, o), jsonb_array_elements(q.p->'pages') x));
end $$;

create or replace function public.a_do(u uuid, c jsonb, st jsonb, act text, a jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
#variable_conflict use_column
declare
  v_ms bigint := public.g_ms(); v_id text := a->>'id'; v_cat text := a->>'cat'; it jsonb; n int; k text; x jsonb; L jsonb; i int; cost numeric; r jsonb := '{}'; lv int; kind text; p numeric; z float8; outc text; cnt int; gmax int; used boolean; f public.game_fish; g bigint; cap int; had int; cl public.game_clock; t float8; mx int; again boolean; down numeric; boom numeric; tx int := public.g_tx(c, st); -- tx: 테스터 모드의 배율
begin
  if act = 'bait_buy' then
    x := c->'baits'->v_id; if x is null or x ? 'gift' or x ? 'inf' or a->>'n' !~ '^[1-9][0-9]?$' or jsonb_typeof(a->'n') <> 'number' then perform public.g_fail('BAD_REQUEST'); end if; n := (a->>'n')::int;
    if v_id = 'unique' and (public.jn(st, 'level') < 12 or (select count(*) from jsonb_object_keys(st->'dex')) < 30 or public.jn(st, 'legendCaught') < 1 or not exists (select 1 from public.game_fish q where q.grade = 5 and st->'dex' ? q.id)) then perform public.g_fail('LOCKED'); end if;
    cost := greatest((x->>'price')::numeric, case when x ? 'worth' then ceil((x->>'worth')::numeric * (c #>> array['maps', public.g_far(c, public.jn(st, 'level')::int)::text, 'worth'])::numeric / 100) * 100 else 0 end); -- 갈 수 있는 가장 먼 해역의 시세를 따름
    st := public.g_pay(st, 'gold', cost * n); st := public.jinc(st, (x->>'qty')::int * n, 'baits', v_id) || jsonb_build_object('equippedBait', v_id);
  elsif act in ('item_buy', 'equip', 'forge', 'repair', 'pearl_unlock', 'craft') then
    it := c->'items'->v_id; if act = 'equip' and v_id is null and v_cat in ('earrings', 'necklaces', 'bracelets') then return jsonb_build_object('st', jsonb_set(st, array['equipped', v_cat], 'null'), 'r', r); end if;
    if it is null or it->>'cat' is distinct from v_cat then perform public.g_fail('NO_ITEM'); end if; kind := public.g_kind(c, v_id); lv := public.g_lv(st, v_cat, v_id);
    if act = 'item_buy' then
      if it ? 'set' then perform public.g_fail('NO_ITEM'); end if; if public.g_own(st, v_cat, v_id) then perform public.g_fail('OWNED'); end if;
      if kind = '' and public.jn(st, 'level') < (c #>> array['buyLv', case when v_cat = 'boats' then 'boats' else 'gear' end, ((it->>'n')::int - 1)::text])::int then perform public.g_fail('LOCKED'); end if;
      st := public.g_pay(st, case when kind = 'acc' then 'pearls' else 'gold' end, (it->>'price')::numeric);
      st := jsonb_set(jsonb_set(st, array['owned', v_cat], (st #> array['owned', v_cat]) || to_jsonb(v_id)), array['equipped', v_cat], to_jsonb(v_id));
    elsif act = 'craft' then
      x := c->'craft'->(it->>'set'); if x is null then perform public.g_fail('NO_ITEM'); end if; if public.g_own(st, v_cat, v_id) then perform public.g_fail('OWNED'); end if;
      if x ? 'from' then select e.key into k from jsonb_each(c->'items') e where e.value->>'cat' = v_cat and e.value->>'set' = x->>'from'; if k is null or not public.g_own(st, v_cat, k) then perform public.g_fail('NO_BASE'); end if; end if;
      if k is not null and public.g_broken(st, v_cat, k) then perform public.g_fail('BROKEN'); end if;
      for i in 0..(x->>'maps')::int - 1 loop if public.jn(st, 'mats', 'scale', c #>> array['maps', i::text, 'id']) < (x->>'scale')::int then perform public.g_fail('NO_MATS'); end if; st := public.jinc(st, -(x->>'scale')::int, 'mats', 'scale', c #>> array['maps', i::text, 'id']); end loop;
      if public.jn(st, 'mats', 'shard', it->>'set') < (x->>'shard')::int then perform public.g_fail('NO_MATS'); end if; st := public.jinc(st, -(x->>'shard')::int, 'mats', 'shard', it->>'set');
      st := public.g_pay(public.g_pay(st, 'gold', (x->>'gold')::numeric), 'pearls', (x->>'pearl')::numeric); n := 0;
      if k is not null then n := greatest(0, public.g_lv(st, v_cat, k) - (c->>'loss')::int); st := public.jset(public.jset(st, to_jsonb(n), 'enhancements', v_cat, v_id), '0', 'enhancements', v_cat, k);
        st := public.jset(public.jset(st, to_jsonb(greatest(n, public.jn(st, 'maxEnh', k)::int)), 'maxEnh', v_id), '0', 'maxEnh', k); st := public.jset(public.jset(st, to_jsonb(public.jn(st, 'pearlGate', k)), 'pearlGate', v_id), '0', 'pearlGate', k);
        st := public.jset(st, 'false', 'broken', v_cat, v_id) #- array['brokenAt', v_id]; st := public.jset(public.jset(st, to_jsonb(public.jn(st, 'forgeFever', k)), 'forgeFever', v_id), '0', 'forgeFever', k); end if; -- 강화 단계, 가장 높은 단계, 실패 횟수, 진주 돌파를 그대로 옮김
      st := jsonb_set(jsonb_set(st, array['owned', v_cat], (st #> array['owned', v_cat]) || to_jsonb(v_id)), array['equipped', v_cat], to_jsonb(v_id)); r := jsonb_build_object('to', n, 'base', k);
    else
      if not public.g_own(st, v_cat, v_id) then perform public.g_fail('NO_ITEM'); end if;
      if act = 'equip' then
        perform public.g_idle(u); if public.g_broken(st, v_cat, v_id) then perform public.g_fail('BROKEN'); end if;
        st := jsonb_set(st, array['equipped', v_cat], to_jsonb(v_id));
      else
        if v_cat = 'boats' then perform public.g_fail('NO_ITEM'); end if;
        cap := public.g_fcap(c, v_id);
        if act = 'repair' then
          if not public.g_broken(st, v_cat, v_id) then perform public.g_fail('BAD_REQUEST'); end if;
          cost := public.g_fcost(c, v_id, case when public.jn(st, 'brokenAt', v_id) between 1 and cap then public.jn(st, 'brokenAt', v_id)::int else least(cap, lv + 1) end) * (c #>> '{repair,times}')::int; -- 파괴될 때 도전하던 단계의 강화비로 셈
          st := public.jinc(public.g_pay(st, 'gold', cost), cost, 'rec', 'forge');
          st := public.jset(st, 'false', 'broken', v_cat, v_id) #- array['brokenAt', v_id]; r := jsonb_build_object('lv', lv, 'cost', cost); -- 단계, 가장 높은 단계, 실패 횟수, 진주 돌파는 그대로
        elsif act = 'pearl_unlock' then -- 진주 돌파 {gate: 열 번호}. 순서대로 하나씩, 반드시 성공. 골드는 들지 않음
          if kind = '' or a->>'gate' !~ '^[1-3]$' or jsonb_typeof(a->'gate') is distinct from 'number' then perform public.g_fail('BAD_REQUEST'); end if; if public.g_broken(st, v_cat, v_id) then perform public.g_fail('BROKEN'); end if;
          n := (a->>'gate')::int; cnt := public.jn(st, 'pearlGate', v_id)::int; if n <= cnt then perform public.g_fail('ALREADY'); end if;
          if n > cnt + 1 or public.g_max(st, v_cat, v_id) < (c #>> array['pforge', 'gate', 'at', (n - 1)::text])::int - 1 then perform public.g_fail('GATE_ORDER'); end if;
          cost := (c #>> array['pforge', 'gate', kind, (n - 1)::text])::numeric; st := public.jset(public.g_pay(st, 'pearls', cost), to_jsonb(n), 'pearlGate', v_id); r := jsonb_build_object('gate', n, 'pearl', cost);
        else -- 강화: 누르는 순간 결과까지 정함
          if public.g_broken(st, v_cat, v_id) then perform public.g_fail('BROKEN'); end if; if lv >= cap then perform public.g_fail('MAX'); end if;
          if public.g_gates(c, v_id, lv + 1) > public.jn(st, 'pearlGate', v_id) then perform public.g_fail('GATE'); end if;
          x := c->case when kind = '' then 'shop' else 'pforge' end; mx := public.g_max(st, v_cat, v_id); again := lv < mx; cost := public.g_fcost(c, v_id, lv + 1);
          st := public.jinc(public.g_pay(st, 'gold', cost), cost, 'rec', 'forge');
          gmax := coalesce((x #>> array['fails', mx::text])::int, 0); cnt := least(gmax, public.jn(st, 'forgeFever', v_id)::int); n := lv; used := false; outc := 'success';
          if not again and not (gmax > 0 and cnt >= gmax) then -- 떨어진 뒤 다시 올리는 강화와 실패 횟수가 가득 찬 강화는 반드시 성공
            p := least(1, (x #>> array['odds', lv::text, '0'])::numeric / 100 * (1 + public.jn(st, 'points', 'hand') * 0.02) * case when a->'boost' is distinct from 'false'::jsonb then greatest(1, public.jn(st, 'forgeBoost')) else 1 end);
            down := least(1 - p, (x #>> array['odds', lv::text, '1'])::numeric / 100); boom := least(1 - p - down, (x #>> array['odds', lv::text, '2'])::numeric / 100); -- 오른 성공 확률은 단계 유지에서 먼저 뺌
            if a->'amulet' = 'true'::jsonb and down + boom > 0 and public.jn(st, 'amulet') < 1 then perform public.g_fail('NO_ITEM', 'amulet'); end if; -- 지켜 줄 부적이 없는데 켜 둔 채로 도전하지 않게
            z := public.g_rand(); outc := case when z < p then 'success' when z < p + down then 'down' when z < p + down + boom then 'break' else 'hold' end;
            if outc in ('down', 'break') and a->'amulet' = 'true'::jsonb then used := true; outc := 'guard'; st := public.jinc(st, -1, 'amulet'); end if; -- 막았을 때만 하나 씀
          end if;
          if outc = 'success' then n := lv + 1; elsif outc = 'down' then n := lv - 1; elsif outc = 'break' then st := public.jset(public.jset(st, 'true', 'broken', v_cat, v_id), to_jsonb(lv + 1), 'brokenAt', v_id); end if;
          if n > mx then mx := n; cnt := 0; gmax := coalesce((x #>> array['fails', mx::text])::int, 0); elsif outc <> 'success' then cnt := least(gmax, cnt + 1); end if;
          st := public.jset(public.jset(public.jset(st, to_jsonb(cnt), 'forgeFever', v_id), to_jsonb(mx), 'maxEnh', v_id), to_jsonb(n), 'enhancements', v_cat, v_id);
          st := public.g_event(c, public.jset(st, to_jsonb(greatest(public.jn(st, 'rec', 'top'), n)), 'rec', 'top'), '{"forge": 1}');
          r := jsonb_build_object('outcome', outc, 'from', lv, 'lv', n, 'max', mx, 'again', again, 'fever', cnt, 'amulet', case when used then 1 else 0 end, 'cost', cost, 'full', gmax > 0 and cnt >= gmax);
        end if; end if; end if;
  elsif act = 'inherit' then -- 상점 장비 계승: 바로 앞 단계 장비의 강화를 정해진 만큼 낮춰 옮김. 받는 장비마다 한 번, 비용 없음
    it := c->'items'->v_id; if it is null or it->>'cat' is distinct from v_cat or v_cat not in ('rods', 'reels', 'lines') or it ? 'set' then perform public.g_fail('NO_ITEM'); end if;
    select e.key into k from jsonb_each(c->'items') e where e.value->>'cat' = v_cat and not e.value ? 'set' and (e.value->>'n')::int = (it->>'n')::int - 1;
    if k is null or not public.g_own(st, v_cat, v_id) or not public.g_own(st, v_cat, k) then perform public.g_fail('NO_ITEM'); end if; if public.g_broken(st, v_cat, v_id) or public.g_broken(st, v_cat, k) then perform public.g_fail('BROKEN'); end if;
    if public.jn(st, 'inherit', v_id) > 0 then perform public.g_fail('ALREADY'); end if; lv := public.g_lv(st, v_cat, v_id); n := greatest(lv, public.g_lv(st, v_cat, k) - (c->>'inherit')::int); if n <= lv then perform public.g_fail('NO_RISE'); end if;
    st := public.jset(public.jset(public.jset(st, to_jsonb(n), 'enhancements', v_cat, v_id), '0', 'enhancements', v_cat, k), '1', 'inherit', v_id); st := public.jset(public.jset(st, to_jsonb(greatest(n, public.jn(st, 'maxEnh', v_id)::int)), 'maxEnh', v_id), '0', 'maxEnh', k); st := public.jset(public.jset(st, '0', 'forgeFever', v_id), '0', 'forgeFever', k); r := jsonb_build_object('from', lv, 'lv', n, 'base', k);
  elsif act = 'captain_buy' then
    x := c->'caps'->v_id; if x is null or (x->>'price')::int <= 0 then perform public.g_fail('NO_ITEM'); end if; if st->'captains' ? v_id then perform public.g_fail('OWNED'); end if;
    st := jsonb_set(public.g_pay(st, 'pearls', (x->>'price')::numeric), '{captains}', (st->'captains') || to_jsonb(v_id)) || jsonb_build_object('captainId', v_id);
  elsif act = 'captain_set' then if not coalesce(st->'captains' ? v_id, false) then perform public.g_fail('NO_ITEM'); end if; st := st || jsonb_build_object('captainId', v_id);
  elsif act = 'amulet_buy' then st := public.g_week(st); if public.jn(st, 'farm', 'buy', 'amulet') >= (c #>> '{amulet,week}')::int then perform public.g_fail('LIMIT'); end if; -- 구슬 상점에서 바꾼 것과 함께 셈
    st := public.jinc(public.jinc(public.g_pay(st, 'gold', (c #>> '{amulet,gold}')::numeric), 1, 'farm', 'buy', 'amulet'), 1, 'amulet');
  elsif act = 'point' then perform public.g_idle(u); st := public.g_stamp(st);
    if not coalesce(c->'points' ? v_id, false) then perform public.g_fail('BAD_REQUEST'); end if; if public.jn(st, 'points', v_id) >= (c #>> array['points', v_id, 'max'])::int then perform public.g_fail('MAX'); end if;
    if (select coalesce(sum(public.jn(st, 'points', e)), 0) from jsonb_object_keys(st->'points') e) >= least(50, public.jn(st, 'level')) then perform public.g_fail('NO_POINT'); end if; st := public.jinc(st, 1, 'points', v_id);
  elsif act = 'point_reset' then -- 한 주에 한 번. 쓰지 않은 초기화는 쌓이지 않음
    perform public.g_idle(u); k := public.cup_week(public.cup_day())::text; if st->>'ptWeek' = k then perform public.g_fail('LIMIT'); end if; if not exists (select 1 from jsonb_object_keys(st->'points') e where public.jn(st, 'points', e) > 0) then perform public.g_fail('BAD_REQUEST'); end if;
    st := public.g_stamp(st) || jsonb_build_object('points', '{}'::jsonb, 'ptWeek', k);
  elsif act = 'sell' then -- {uids: [...], sum: 화면에서 확인한 금액} 화면에 보인 것만 팖
    if jsonb_typeof(a->'uids') is distinct from 'array' or jsonb_array_length(a->'uids') not between 1 and 100 then perform public.g_fail('BAD_REQUEST'); end if;
    select coalesce(jsonb_agg(e.v order by e.o) filter (where not a->'uids' ? (e.v->>'uid')), '[]'), coalesce(sum(public.g_sell(c, st, e.v)) filter (where a->'uids' ? (e.v->>'uid')), 0), count(*) filter (where a->'uids' ? (e.v->>'uid')), count(*) filter (where a->'uids' ? (e.v->>'uid') and e.v ? 'lock'),
      coalesce(sum(public.g_sell(c, st, e.v)::numeric / case when e.v ? 'farm' then 1 else tx end) filter (where a->'uids' ? (e.v->>'uid')), 0) into L, g, n, i, cost from jsonb_array_elements(st->'cargo') with ordinality e(v, o);
    if n = 0 or n <> (select count(distinct q) from jsonb_array_elements_text(a->'uids') q) then perform public.g_fail('NO_FISH'); end if; if i > 0 then perform public.g_fail('FISH_LOCKED'); end if; if a ? 'sum' and public.jn(a, 'sum') <> g then perform public.g_fail('QUOTE', g::text); end if;
    r := jsonb_build_object('gold', g, 'n', n, 'debt', public.g_debt(c, st, g)); st := public.g_event(c, public.g_earn(c, st || jsonb_build_object('cargo', L), g, cost), jsonb_build_object('sell', n));
  elsif act = 'fish_lock' then -- {uid, on} 잠근 물고기는 팔거나 요리하거나 양식장에 넣을 수 없음
    select e.o - 1 into i from jsonb_array_elements(st->'cargo') with ordinality e(v, o) where e.v->>'uid' = a->>'uid' limit 1; if i is null then perform public.g_fail('NO_FISH'); end if;
    if a->'on' = 'true'::jsonb then st := jsonb_set(st, array['cargo', i::text, 'lock'], '1'); else st := st #- array['cargo', i::text, 'lock']; end if;
  elsif act = 'cook_start' then
    select e.v, e.o - 1 into x, i from jsonb_array_elements(st->'cargo') with ordinality e(v, o) where e.v->>'uid' = a->>'uid' limit 1; if x is null then perform public.g_fail('NO_FISH'); end if; if x ? 'lock' then perform public.g_fail('FISH_LOCKED'); end if; k := a->>'type'; if k is null or k not in ('sushi', 'grill') then perform public.g_fail('BAD_REQUEST'); end if;
    L := c #> array['rest', (public.jn(st, 'restaurantTier')::int - 1)::text]; if jsonb_array_length(st->'cookingJobs') >= (L->>'slots')::int then perform public.g_fail('FULL'); end if;
    g := public.g_sell(c, st, x); cost := (select (c->'cook'->>q.grade)::numeric from public.game_fish q where q.id = x->>'id'); g := g + case k when 'sushi' then floor(g * cost / 10000) else floor(3 * g * cost / 100000) end; -- 원래 판매가 + 등급마다 정한 몫 (구이는 그 30%)
    st := jsonb_set(jsonb_set(st, '{cargo}', (st->'cargo') - i), '{cookingJobs}', (st->'cookingJobs') || jsonb_build_array(jsonb_build_object('uid', x->>'uid', 'fishId', x->>'id', 'img', x->'img', 'fishName', x->'name', 'icon', x->'icon', 'dishType', k, 'reward', g, 'x', case when x ? 'farm' then 1 else tx end, 'startTime', v_ms, 'durationMs', public.g_round(case k when 'sushi' then 600000 else 120000 end * (L->>'time')::float8))));
    if k = 'sushi' then st := public.g_event(c, st, '{"sushi": 1}'); end if;
  elsif act = 'cook_claim' then -- {uid} 또는 {all: true}
    L := '[]'; g := 0; n := 0; cost := 0; -- cost: 시작할 때 곱한 테스터 배율(x)을 뺀 값
    for x in select * from jsonb_array_elements(st->'cookingJobs') loop
      if (a->'all' = 'true'::jsonb or x->>'uid' = a->>'uid') and v_ms >= public.jn(x, 'startTime') + public.jn(x, 'durationMs') then
        insert into public.game_src (uid, src) values (u, 'cook:' || (x->>'uid')) on conflict do nothing; if found then g := g + public.jn(x, 'reward')::bigint; cost := cost + public.jn(x, 'reward') / greatest(1, public.jn(x, 'x')); n := n + 1; end if; else L := L || jsonb_build_array(x); end if; end loop;
    if n = 0 then perform public.g_fail('NOT_READY'); end if; r := jsonb_build_object('gold', g, 'n', n, 'debt', public.g_debt(c, st, g)); st := public.jinc(public.g_earn(c, st || jsonb_build_object('cookingJobs', L), g, cost), n, 'rec', 'cook');
  elsif act = 'bistro_up' then n := public.jn(st, 'restaurantTier')::int; x := c->'rest'->n; if x is null then perform public.g_fail('MAX'); end if; st := public.g_pay(st, 'gold', (x->>'cost')::numeric) || jsonb_build_object('restaurantTier', n + 1);
  elsif act = 'quest_claim' then
    k := a->>'k'; i := (a->>'i')::int; if k is null or k not in ('daily', 'weekly') or i not between 0 and 9 then perform public.g_fail('BAD_REQUEST'); end if; L := st->'quest'->k->i; if L is null or L->>0 is distinct from v_id then perform public.g_fail('NOT_READY'); end if;
    select q into x from jsonb_array_elements(case k when 'daily' then c->'daily' else (c->'weekly'->0) || (c->'weekly'->1) || (c->'weekly'->2) end) q where q->>'id' = v_id; if (L->>1)::numeric < (x->>'n')::numeric or (L->>2)::int <> 0 then perform public.g_fail('NOT_READY'); end if;
    insert into public.game_src (uid, src) values (u, 'quest:' || (st #>> array['quest', case k when 'daily' then 'day' else 'week' end]) || ':' || v_id); st := jsonb_set(st, array['quest', k, i::text, '2'], '1');
    g := case k when 'daily' then public.g_round(public.g_qfish(c, st) * (c #>> '{dailyR,fish}')::float8 / 10) * 10 else public.g_round(public.g_qfish(c, st) * (c #>> '{weeklyR,fish}')::float8 / 100) * 100 end * tx; n := public.jn(x, 'p')::int * tx;
    st := public.g_give(c, public.jinc(st, g, 'gold'), n); r := jsonb_build_object('gold', g, 'pearl', n);
  elsif act = 'quest_all' then
    k := a->>'k'; if k is null or k not in ('daily', 'weekly') then perform public.g_fail('BAD_REQUEST'); end if; L := st->'quest'->k; if public.jn(st, 'quest', case k when 'daily' then 'dayAll' else 'weekAll' end) <> 0 or jsonb_array_length(L) = 0 or exists (select 1 from jsonb_array_elements(L) q where (q->>2)::int = 0) then perform public.g_fail('NOT_READY'); end if;
    insert into public.game_src (uid, src) values (u, 'questall:' || (st #>> array['quest', case k when 'daily' then 'day' else 'week' end]) || ':' || k); st := jsonb_set(st, array['quest', case k when 'daily' then 'dayAll' else 'weekAll' end], '1');
    if k = 'daily' then n := (c #>> '{dailyR,pearl}')::int; x := c->'dailyR'->case when public.jn(st, 'level') >= (c #>> '{dailyR,lv2}')::int then 'bait2' else 'bait' end; else n := (c #>> '{weeklyR,pearl}')::int; x := c->'weeklyR'->'bait'; for k in select * from jsonb_object_keys(c->'sets') loop st := public.jinc(st, (c #>> '{weeklyR,shard}')::int * tx, 'mats', 'shard', k); end loop; end if; n := n * tx;
    st := public.jinc(public.g_give(c, st, n), (x->>1)::int, 'baits', x->>0);
  elsif act = 'pearl_take' then n := greatest(0, least(public.jn(st, 'pearlDue'), public.jn(c, 'pearl', 'all') * tx - public.jn(st, 'quest', 'free')))::int; if n < 1 then perform public.g_fail('LIMIT'); end if; -- 보관해 둔 진주를 오늘 남은 만큼 받음
    st := public.g_give(c, public.jinc(st, -n, 'pearlDue'), n); r := jsonb_build_object('pearl', n);
  elsif act = 'story_claim' then
    i := public.jn(st, 'story')::int; x := c->'story'->i; if x is null or x->>'id' is distinct from v_id or public.jn(st, 'heard') <= i or not public.g_goal(c, st, x->'goal') then perform public.g_fail('NOT_READY'); end if;
    insert into public.game_src (uid, src) values (u, 'story:' || v_id) on conflict do nothing; used := found; r := jsonb_build_object('paid', used); -- used: 처음 받는 것인지. story_jump로 되돌아가 다시 마친 이야기는 진행만 함
    if x #>> '{goal,0}' = 'letter' and not st->'letters' ? (x #>> '{goal,2}') then st := jsonb_set(st, '{letters}', (st->'letters') || (x #> '{goal,2}')); end if;
    if used then st := public.jinc(st, (x->>'g')::numeric, 'gold'); end if; if (x->>'p')::int > 0 then st := public.g_pearl(c, st, 'story_' || v_id, (x->>'p')::int); end if; if used and jsonb_typeof(x->'b') = 'array' then st := public.jinc(st, (x #>> '{b,1}')::int, 'baits', x #>> '{b,0}'); end if;
    st := st || jsonb_build_object('story', i + 1, 'pages', (select coalesce(jsonb_agg(distinct q), '[]') from jsonb_array_elements((st->'pages') || (x->'pages')) q));
  elsif act = 'story_jump' then -- 테스터 모드에서만 {step: 옮길 퀘스트의 순서 (0부터, 끝 번호는 1부를 마친 뒤) 또는 "next"}
    if not public.g_tester(c, st) then perform public.g_fail('NOT_ALLOWED'); end if; perform public.g_idle(u); i := public.jn(st, 'story')::int;
    if a->'step' = '"next"'::jsonb then n := i + 1; elsif jsonb_typeof(a->'step') = 'number' and a->>'step' ~ '^[0-9]{1,3}$' then n := (a->>'step')::int; else perform public.g_fail('BAD_REQUEST'); end if;
    if n > jsonb_array_length(c->'story') then perform public.g_fail('MAX'); end if;
    st := public.g_jump(c, st, n); r := jsonb_build_object('from', i, 'step', n, 'level', st->'level', 'rest', st->'restaurantTier', 'map', st->'currentMapId');
  elsif act = 'crate' then -- 표류 상자
    insert into public.game_clock (uid) values (u) on conflict do nothing; select * into cl from public.game_clock q where q.uid = u for update; if cl.sea_at > public.g_now() - interval '95 seconds' then perform public.g_fail('TOO_FAST', 'sea'); end if; update public.game_clock set sea_at = public.g_now() where uid = u;
    select q into x from jsonb_array_elements(c->'maps') q where q->>'id' = a->>'map'; if x is null or a->>'rough' !~ '^[0-2]$' or (x->>'lv')::int > public.jn(st, 'level') or (a->>'rough')::int > public.g_rough(c, st, a->>'map') then perform public.g_fail('BAD_REQUEST'); end if;
    if public.jn(st, 'level') > 1 and public.g_rand() < 0.4 then k := case when public.jn(st, 'level') >= 16 then 'epic' else 'rare' end; n := case k when 'epic' then 1 else 2 end; st := public.jinc(st, n, 'baits', k); r := jsonb_build_object('bait', jsonb_build_array(k, n));
    else g := public.g_round((x->>'avg')::float8 * 2 * (c #>> array['rough', a->>'rough', 'gold'])::float8 / 10) * 10 * tx; st := public.jinc(st, g, 'gold'); r := jsonb_build_object('gold', g); end if;
  elsif act = 'tow' then -- {voyage} 항해마다 한 번. 예인비는 어창 전체 가치의 10%이고, 골드가 모자라면 외상으로 남음
    if coalesce(a->>'voyage', '') !~ '^[0-9a-f-]{36}$' then perform public.g_fail('BAD_REQUEST'); end if;
    select case when st->>'towId' = a->>'voyage' then 0 else ceil(coalesce(sum(public.g_sell(c, st, q)), 0) * (c #>> '{tow,fee}')::int / 100) end into cost from jsonb_array_elements(st->'cargo') q; g := least(public.jn(st, 'gold'), cost)::bigint;
    st := public.jinc(public.g_pay(st, 'gold', g), cost - g, 'towDebt') || jsonb_build_object('towId', a->>'voyage'); r := jsonb_build_object('fee', cost, 'paid', g, 'debt', cost - g);
  elsif act = 'debt_pay' then -- {n} 외상 갚기
    if jsonb_typeof(a->'n') is distinct from 'number' or a->>'n' !~ '^[1-9][0-9]{0,14}$' then perform public.g_fail('BAD_REQUEST'); end if; g := least((a->>'n')::bigint, public.jn(st, 'towDebt'))::bigint; if g < 1 then perform public.g_fail('ALREADY'); end if;
    st := public.jinc(public.g_pay(st, 'gold', g), -g, 'towDebt'); r := jsonb_build_object('paid', g);
  elsif act = 'title' then if coalesce(v_id, '') <> '' and not st->'titles' ? v_id then perform public.g_fail('NO_ITEM'); end if; st := st || jsonb_build_object('title', coalesce(v_id, '')); update public.rank_players set title = coalesce(v_id, '') where uid = u;
    update public.cup_players set title = coalesce(v_id, '') where uid = u and week = public.cup_week(public.cup_day());
  elsif act like 'farm_%' or act in ('egg_open', 'pet_pick') then
    if public.jn(st, 'level') < (c #>> '{farm,lv}')::int then perform public.g_fail('LOCKED'); end if; st := public.g_grow(c, st, v_ms); i := case when a->>'i' ~ '^[0-7]$' then (a->>'i')::int else -1 end; x := st #> array['farm', 'pens', i::text]; if jsonb_typeof(x) is distinct from 'object' then x := null; end if;
    if act = 'farm_open' then n := public.jn(st, 'farm', 'open')::int; if n >= 8 then perform public.g_fail('MAX'); end if; st := public.jinc(public.g_pay(st, 'gold', (c #>> array['farm', 'cost', n::text])::numeric), 1, 'farm', 'open');
    elsif act = 'farm_put' then
      if i < 0 or i >= public.jn(st, 'farm', 'open') or x is not null then perform public.g_fail('FULL'); end if; select e.v, e.o - 1 into L, n from jsonb_array_elements(st->'cargo') with ordinality e(v, o) where e.v->>'uid' = a->>'uid' limit 1; if L is null then perform public.g_fail('NO_FISH'); end if; if L ? 'lock' then perform public.g_fail('FISH_LOCKED'); end if;
      select * into f from public.game_fish q where q.id = L->>'id'; if f.id is null or f.grade = 5 then perform public.g_fail('NO_FARM', 'boss'); end if; t := greatest(0, least(1, ((public.jn(L, 'cm') - f.min) / greatest(0.1, f.max - f.min))::float8)); if t >= 0.96 - 1e-9 then perform public.g_fail('NO_FARM', 'size'); end if;
      st := jsonb_set(jsonb_set(st, '{cargo}', (st->'cargo') - n), array['farm', 'pens', i::text], jsonb_build_object('id', f.id, 'r', t, 'r0', t, 's', t, 'putAt', v_ms, 'at', v_ms, 'food', (c #>> '{farm,meal}')::int * 3600000, 'k', 1, 'fed', 1, 'ate', 0, 'src', L));
    elsif act = 'farm_feed' then -- {i, boost} 또는 {all: true}
      n := 0; for i in 0..7 loop
        if not (a->'all' = 'true'::jsonb or a->'i' = to_jsonb(i)) then continue; end if; x := st #> array['farm', 'pens', i::text]; if jsonb_typeof(x) is distinct from 'object' or public.jn(x, 'r') >= 0.96 - 1e-9 or public.jn(x, 'food') > (c #>> '{farm,meal}')::int * 0.9 * 3600000 then continue; end if;
        if a->'boost' = 'true'::jsonb then if public.jn(st, 'baits', 'rare') < 1 then perform public.g_fail('NO_BAIT'); end if; st := public.jinc(st, -1, 'baits', 'rare'); end if; n := n + 1;
        st := jsonb_set(st, array['farm', 'pens', i::text], x || jsonb_build_object('food', (c #>> '{farm,meal}')::int * 3600000, 'k', case when a->'boost' = 'true'::jsonb then (c #>> '{farm,boost}')::numeric else 1 end, 'fed', public.jn(x, 'fed') + 1)); end loop;
      if n = 0 then perform public.g_fail('NOT_HUNGRY'); end if; st := public.g_event(c, st, jsonb_build_object('feed', n)); r := jsonb_build_object('n', n);
    elsif act = 'farm_take' then
      if x is null then perform public.g_fail('NO_FISH'); end if; select * into f from public.game_fish q where q.id = x->>'id'; k := a->>'way'; t := public.jn(x, 'r')::float8; r := public.g_free(c, x, v_ms);
      select (q->>'price')::float8, q->>'k' into z, outc from jsonb_array_elements(c->'sizes') q where t + 1e-6 >= (q->>'from')::float8 order by (q->>'from')::float8 desc limit 1; cost := public.g_round(f.price * z * (c #>> '{farm,sell}')::float8);
      L := jsonb_build_object('price', cost, 'farm', 1) || case when x->'src' ? 'trade' then jsonb_build_object('trade', x #> '{src,trade}') else '{}'::jsonb end; -- 상술은 잡을 때의 값
      if k = 'sell' then g := public.g_sell(c, st, L); r := jsonb_build_object('gold', g, 'debt', public.g_debt(c, st, g)); st := public.g_earn(c, st, g, g);
      elsif k = 'cargo' then
        if jsonb_array_length(st->'cargo') >= (c #>> array['items', st #>> '{equipped,boats}', 'cargo'])::int then perform public.g_fail('HOLD_FULL'); end if;
        if t >= 0.96 - 1e-9 or jsonb_typeof(x->'src') is distinct from 'object' then L := L || jsonb_build_object('uid', gen_random_uuid(), 'id', f.id, 'img', f.img, 'name', f.name, 'icon', f.icon, 'grade', c->'grades'->f.grade, 'rank', outc, 'cm', round(f.min + (f.max - f.min) * t::numeric, 1), 'rough', 0, 'farm', 1); else L := x->'src'; end if; -- 다 자라기 전에 꺼내면 넣을 때의 물고기로
        st := jsonb_set(st, '{cargo}', (st->'cargo') || jsonb_build_array(L)); r := jsonb_build_object('item', L);
      elsif k = 'free' then
        if r->>'why' <> '' then perform public.g_fail('NO_REWARD', r->>'why'); end if;
        n := greatest(0, least((r->>'pearl')::int, (c #>> '{pearl,farm}')::int * tx - public.jn(st, 'quest', 'farm')::int, (c #>> '{pearl,all}')::int * tx - public.jn(st, 'quest', 'free')::int)); if n < (r->>'pearl')::int and a->'ok' is distinct from 'true'::jsonb then perform public.g_fail('PEARL_CAP', n::text); end if;
        st := public.jinc(public.jinc(public.jinc(public.jinc(public.jinc(st, (r->>'bead')::int, 'farm', 'beads'), n, 'pearls'), n, 'quest', 'farm'), n, 'quest', 'free'), 1, 'farm', 'freed'); had := 0;
        if public.jn(st, 'farm', 'gift') = 0 then had := 1; st := public.jinc(public.jset(st, '1', 'farm', 'gift'), 1, 'farm', 'eggs'); end if; st := public.g_event(c, st, '{"release": 1}'); r := jsonb_build_object('bead', r->'bead', 'pearl', n, 'egg', had);
      else perform public.g_fail('BAD_REQUEST'); end if;
      if t >= 0.96 - 1e-9 and public.jn(x, 'r0') < 0.96 - 1e-9 then st := public.jinc(st, 1, 'rec', 'grown'); end if; st := jsonb_set(st, array['farm', 'pens', i::text], 'null');
    elsif act = 'farm_buy' then
      x := c #> array['farm', 'shop', v_id]; if x is null then perform public.g_fail('NO_ITEM'); end if; st := public.g_week(st);
      if x ? 'week' and public.jn(st, 'farm', 'buy', v_id) >= (x->>'week')::int then perform public.g_fail('LIMIT'); end if; if public.jn(st, 'farm', 'beads') < (x->>'bead')::int then perform public.g_fail('NO_BEAD'); end if;
      st := public.jinc(public.jinc(st, 1, 'farm', 'buy', v_id), -(x->>'bead')::int, 'farm', 'beads'); if x ? 'egg' then st := public.jinc(st, (x->>'egg')::int, 'farm', 'eggs'); elsif x ? 'amulet' then st := public.jinc(st, (x->>'amulet')::int, 'amulet'); else st := public.jinc(st, (x->>'n')::int, 'baits', x->>'bait'); end if;
    elsif act = 'egg_open' then
      if public.jn(st, 'farm', 'eggs') < 1 then perform public.g_fail('NO_EGG'); end if; n := public.jn(st, 'farm', 'miss')::int; k := c #>> '{pets,-1,id}';
      if n < (c #>> '{pet,sure}')::int - 1 then z := public.g_rand() * 100; for x in select * from jsonb_array_elements(c->'pets') loop z := z - (x->>'rate')::float8; if z < 0 then k := x->>'id'; exit; end if; end loop; end if;
      had := public.jn(st, 'farm', 'stars', k)::int; st := public.jinc(public.jinc(public.jset(st, to_jsonb(case when k = c #>> '{pets,-1,id}' then 0 else n + 1 end), 'farm', 'miss'), -1, 'farm', 'eggs'), 1, 'farm', 'opened');
      if had >= (c #>> '{pet,star}')::int then st := public.jinc(st, (c #>> '{pet,back}')::int, 'farm', 'beads'); else st := public.jinc(st, 1, 'farm', 'stars', k); end if; if jsonb_typeof(st #> '{farm,pet}') is distinct from 'string' then st := jsonb_set(st, '{farm,pet}', to_jsonb(k)); end if; r := jsonb_build_object('pet', k, 'had', had);
    elsif act = 'pet_pick' then if v_id is not null and public.jn(st, 'farm', 'stars', v_id) < 1 then perform public.g_fail('NO_ITEM'); end if; st := jsonb_set(st, '{farm,pet}', coalesce(to_jsonb(v_id), 'null'));
    else perform public.g_fail('BAD_REQUEST'); end if;
  else perform public.g_fail('BAD_REQUEST', 'action'); end if;
  return jsonb_build_object('st', st, 'r', r);
end $$;

-- ---------- 낚시 대회 ----------
-- 도전 시작: 하루 5번 (게임의 CUP.tries와 같은 값). 모두 같은 장비로 겨루고, 크기는 끝날 때까지 알려 주지 않음
create or replace function public.a_cup_start(u uuid, c jsonb, st jsonb, a jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
#variable_conflict use_column
declare v_day date := public.cup_day(); w date := public.cup_week(v_day); f public.game_fish; g jsonb; t int; e int; k float8; r float8 := public.g_rand() * 100; v_cm int; b public.game_battles; v_now timestamptz := public.g_now(); n int; cl public.game_clock;
begin
  if public.jn(st, 'level') < (c #>> '{cup,lv}')::int then perform public.g_fail('LOCKED'); end if;
  if st->'cheat' = 'true'::jsonb or public.g_held(c, u) then perform public.g_fail('NOT_ALLOWED'); end if;
  select * into b from public.game_battles x where x.uid = u and x.state = 'open'; if found then if b.ends_at > v_now then perform public.g_fail('BATTLE_ACTIVE', b.id::text); end if; update public.game_battles set state = 'expired', done_at = v_now where id = b.id; end if;
  insert into public.game_clock (uid) values (u) on conflict do nothing; select * into cl from public.game_clock x where x.uid = u for update; if cl.start_at > v_now - interval '4 seconds' then perform public.g_fail('TOO_FAST'); end if;
  select count(*) into n from public.cup_tries q where q.uid = u and q.day = v_day; if n >= (c #>> '{cup,tries}')::int then perform public.g_fail('LIMIT'); end if;
  select * into f from public.game_fish x where x.id = public.cup_fish(w); t := (c #>> array['cup', 'gear', f.map, '0'])::int; e := (c #>> array['cup', 'gear', f.map, '1'])::int;
  k := case when r < 25 then public.g_rand() * 0.30 when r < 53 then 0.30 + public.g_rand() * 0.25 when r < 77 then 0.55 + public.g_rand() * 0.20 when r < 91 then 0.75 + public.g_rand() * 0.13 when r < 97.5 then 0.88 + public.g_rand() * 0.08 else 0.96 + public.g_rand() * 0.04 end;
  v_cm := greatest(ceil(f.min * 10), least(floor(f.max * 10), round((f.min + (f.max - f.min) * k::numeric) * 10)))::int;
  g := public.g_gear(c, jsonb_build_object('captainId', 'char_sera', 'points', '{}'::jsonb, 'broken', '{}'::jsonb, 'equipped', jsonb_build_object('rods', 'rod_' || t, 'reels', 'reel_' || t, 'lines', 'line_' || t), 'enhancements', jsonb_build_object('rods', jsonb_build_object('rod_' || t, e), 'reels', jsonb_build_object('reel_' || t, e), 'lines', jsonb_build_object('line_' || t, e))));
  g := public.g_fight(c, g, f, v_cm, 0, (c #>> '{cup,hp}')::float8, false);
  insert into public.game_battles (uid, kind, map, depth, rough, fish, cm10, max_hp, snap, at, ends_at, week) values (u, 'cup', f.map, 'deep', 0, f.id, v_cm, (g->>'hp')::bigint, g, v_now, v_now + interval '900 seconds', w) returning * into b;
  insert into public.cup_tries (id, week, day, uid, cm, at) values (b.id, w, v_day, u, v_cm / 10.0, v_now); update public.game_clock set start_at = v_now where uid = u;
  insert into public.cup_players as p (week, uid, nick, title) select w, u, q.nick, coalesce(st->>'title', '') from public.game_players q where q.uid = u on conflict (week, uid) do update set nick = excluded.nick, title = excluded.title;
  return jsonb_build_object('st', st, 'r', jsonb_build_object('battle', b.id, 'fish', f.id, 'hp', b.max_hp, 'rank', c #> array['sizes', public.g_sizeidx(c, f, v_cm)::text, 'k'], 'rough', 0, 'cup', true, 'left', (c #>> '{cup,tries}')::int - n - 1, 'gear', jsonb_build_object('A', g->'A', 'H', g->'H', 'ratio', g->'ratio', 'flow', g->'flow'), 'rules', 'v3.0', 'started', floor(extract(epoch from b.at) * 1000)::bigint, 'ends', floor(extract(epoch from b.ends_at) * 1000)::bigint));
end $$;
-- 도전 끝. 통과한 승리와 패배만 참여 횟수에 들어감. 마감이 지난 주의 기록은 바뀌지 않음
create or replace function public.cup_done(u uuid, b public.game_battles, o text) returns jsonb language plpgsql volatile set search_path = '' as $$
#variable_conflict use_column
declare v_now timestamptz := public.g_now(); ok boolean := o in ('caught', 'failed') and floor(extract(epoch from v_now) * 1000) < public.cup_ends(b.week);
begin
  update public.cup_tries set win = (o = 'caught' and ok), done = ok where id = b.id;
  if ok then update public.cup_players p set tries = p.tries + 1, at = case when o = 'caught' and (p.cm is null or p.cm < b.cm10 / 10.0) then v_now else p.at end, cm = case when o = 'caught' then greatest(coalesce(p.cm, 0), b.cm10 / 10.0) else p.cm end where p.week = b.week and p.uid = u; end if;
  return jsonb_build_object('outcome', case when o in ('caught', 'failed') and not ok then 'closed' else o end, 'win', o = 'caught' and ok, 'fish', b.fish, 'cm', case when o = 'caught' then b.cm10 / 10.0 end);
end $$;

-- ---------- 요청 하나를 처리하는 곳 ----------
-- p_op: 요청마다 새로 만드는 번호, p_rev: 게임이 마지막으로 본 기록 번호. 줄을 잠그고 한 번에 모두 바꾸거나, 아무것도 바꾸지 않음
create or replace function public.act(p_op uuid, p_rev int, p_action text, p_args jsonb default '{}'::jsonb) returns json language plpgsql volatile security definer set search_path = '' as $$
#variable_conflict use_column
declare
  u uuid := public.g_me(); s public.game_saves; o public.game_ops; h text; c jsonb; st jsonb; x jsonb; v_code text; v_more text; v_state text; patch jsonb; a jsonb := coalesce(p_args, '{}'::jsonb);
begin
  if auth.uid() is null or u is null then return json_build_object('error', 'AUTH_REQUIRED'); end if;
  if p_op is null or p_rev is null or p_action is null or jsonb_typeof(a) <> 'object' or octet_length(a::text) > 16384 then return json_build_object('error', 'BAD_REQUEST'); end if;
  if public.game_gone(u) then return json_build_object('error', 'GONE'); end if;
  select * into s from public.game_saves q where q.uid = u for update; if not found or s.mig < 3 then return json_build_object('error', 'HELLO_FIRST'); end if;
  h := md5(p_action || ':' || a::text); select * into o from public.game_ops q where q.uid = u and q.op = p_op;
  if found then if o.hash <> h then return json_build_object('error', 'OPERATION_CONFLICT'); end if; return json_build_object('ok', true, 'again', true, 'rev', s.rev, 'now', public.g_ms(), 'state', s.save, 'r', o.result); end if;
  if s.rev <> p_rev then return json_build_object('error', 'REVISION_CONFLICT', 'rev', s.rev, 'now', public.g_ms(), 'state', s.save); end if;
  c := public.g_c(); st := public.g_forgefix(c, public.g_roll(c, s.save));
  if st->'titles' ? 'king' and public.jn(st, 'king') <= public.g_ms() then st := st || jsonb_build_object('titles', (st->'titles') - 'king'); if st->>'title' = 'king' then st := st || jsonb_build_object('title', public.g_best(st)); end if; end if;
  begin
    x := case p_action when 'battle_start' then public.a_battle_start(u, c, st, a) when 'battle_finish' then public.a_battle_finish(u, c, st, a) when 'cup_start' then public.a_cup_start(u, c, st, a) when 'mail_take' then public.a_mail(u, c, st, a) when 'coupon' then public.a_coupon(u, c, st, a) else public.a_do(u, c, st, p_action, a) end;
  exception
    when raise_exception then get stacked diagnostics v_code = message_text, v_more = pg_exception_detail; return json_build_object('error', v_code, 'more', v_more, 'rev', s.rev, 'now', public.g_ms());
    when unique_violation then return json_build_object('error', 'ALREADY', 'rev', s.rev, 'now', public.g_ms());
    when invalid_text_representation or numeric_value_out_of_range or null_value_not_allowed or datatype_mismatch or invalid_parameter_value or cannot_coerce then return json_build_object('error', 'BAD_REQUEST', 'rev', s.rev, 'now', public.g_ms());
  end;
  st := public.g_titles(c, x->'st');
  if least(public.jn(st, 'gold'), public.jn(st, 'pearls')) < 0 then return json_build_object('error', 'BAD_REQUEST', 'rev', s.rev, 'now', public.g_ms()); end if;
  select coalesce(jsonb_object_agg(e.key, e.value), '{}') into patch from jsonb_each(st) e where e.value is distinct from s.save->e.key;
  perform public.g_commit(s, st); insert into public.game_ops (uid, op, action, hash, rev, result) values (u, p_op, p_action, h, s.rev + 1, x->'r');
  return json_build_object('ok', true, 'rev', s.rev + 1, 'now', public.g_ms(), 'patch', patch, 'r', x->'r');
end $$;
create or replace function public.g_commit(s public.game_saves, st jsonb) returns void language plpgsql volatile set search_path = '' as $$
#variable_conflict use_column
declare v_now timestamptz := clock_timestamp(); d date := (s.at at time zone 'Asia/Seoul')::date;
begin
  if d < (v_now at time zone 'Asia/Seoul')::date then
    insert into public.game_saves_daily (uid, day, save) values (s.uid, d, s.save) on conflict (uid, day) do update set save = excluded.save; delete from public.game_saves_daily x where x.uid = s.uid and x.day < (v_now at time zone 'Asia/Seoul')::date - 7; end if;
  update public.game_saves set save = st, rev = s.rev + 1, lv = public.jn(st, 'level')::int, gold = public.jn(st, 'gold'), pearls = public.jn(st, 'pearls'), at = v_now where uid = s.uid;
  perform public.g_metric(s.uid, st);
  perform public.g_tm(s.uid, st);
  if public.jn(s.save, 'level') < 20 and public.jn(st, 'level') >= 20 then perform public.g_route(s.uid, st); end if;
end $$;
create or replace function public.g_metric(u uuid, st jsonb) returns void language sql volatile set search_path = '' as $$
  insert into public.game_metrics as m (uid, story, dex, equip, enh, forge, cook, farm) values (u, public.jn(st, 'story')::int, (select count(*) from jsonb_object_keys(coalesce(st->'dex', '{}'))), st->'equipped', public.jn(st, 'rec', 'top')::int, public.jn(st, 'rec', 'forge') > 0, public.jn(st, 'rec', 'cook') > 0 or jsonb_array_length(coalesce(st->'cookingJobs', '[]')) > 0, public.jn(st, 'farm', 'freed') > 0 or jsonb_path_exists(st, '$.farm.pens[*] ? (@.id != null)'))
    on conflict (uid) do update set story = excluded.story, dex = excluded.dex, equip = excluded.equip, enh = excluded.enh, forge = excluded.forge, cook = excluded.cook, farm = excluded.farm $$;

-- 우편 받기 {ids: [...]}. 한 번에 여러 통
create or replace function public.a_mail(u uuid, c jsonb, st jsonb, a jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
#variable_conflict use_column
declare m public.game_mail; v_id bigint; x jsonb; L jsonb := '[]';
begin
  if jsonb_typeof(a->'ids') is distinct from 'array' then perform public.g_fail('BAD_REQUEST'); end if;
  for v_id in select distinct q::bigint from jsonb_array_elements_text(a->'ids') q where q ~ '^[0-9]{1,15}$' order by 1 limit 60 loop
    select * into m from public.game_mail g where g.id = v_id and (g.to_uid = u or g.to_uid is null) and not g.off and g.ends_at > clock_timestamp(); if not found then continue; end if;
    insert into public.game_mail_got (mail, uid) values (v_id, u) on conflict do nothing; if not found then continue; end if;
    -- 관리자가 보낸 진주는 하루 한도와 상관없이 바로 모두 줌. 대회 보상처럼 저절로 나가는 우편은 그대로 g_give의 한도를 따름
    x := public.g_gift(c, st, case when m.by_admin then m.reward - 'pearls' else m.reward end); st := x->'st';
    if m.by_admin then st := public.jinc(st, greatest(0, public.jn(m.reward, 'pearls')), 'pearls'); end if;
    L := L || jsonb_build_object('id', v_id, 'reward', m.reward, 'had', x->'had');
  end loop;
  return jsonb_build_object('st', st, 'r', jsonb_build_object('mails', L));
end $$;
-- 쿠폰 쓰기 {code, ok}. ok: 테스터 쿠폰의 주의 사항에 동의했는지. 틀린 시도는 g_try로 따로 셈
create or replace function public.a_coupon(u uuid, c jsonb, st jsonb, a jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
#variable_conflict use_column
declare v_code text := upper(regexp_replace(coalesce(a->>'code', ''), '[^A-Za-z0-9가-힣-]', '', 'g')); q public.coupons; n int; x jsonb; no jsonb := null;
begin
  if (select count(*) from public.game_tries t where t.key = 'c:' || u and t.expires_at > clock_timestamp()) >= 20 then return jsonb_build_object('st', st, 'r', '{"error": "slow"}'::jsonb); end if; -- 10분에 20번까지
  insert into public.game_tries (key, at, expires_at) values ('c:' || u, clock_timestamp(), clock_timestamp() + interval '10 minutes');
  select * into q from public.coupons y where y.code = v_code for update; select count(*) into n from public.coupon_uses y where y.code = v_code and y.uid = u;
  no := case when q.code is null or not q.active then '{"error": "none"}' when q.starts_at > clock_timestamp() then '{"error": "early"}' when q.ends_at < clock_timestamp() then '{"error": "ended"}' when q.per_user > 0 and n >= q.per_user then '{"error": "used"}' when q.max_uses is not null and q.used >= q.max_uses then '{"error": "full"}'
    when coalesce(q.reward->'tester' = 'true'::jsonb, false) and a->'ok' is distinct from 'true'::jsonb then '{"need": "tester"}' end::jsonb;
  if no is not null then return jsonb_build_object('st', st, 'r', no); end if;
  insert into public.coupon_uses (code, uid) values (v_code, u); update public.coupons set used = used + 1 where code = v_code; x := public.g_gift(c, st, q.reward);
  return jsonb_build_object('st', x->'st', 'r', jsonb_build_object('reward', q.reward, 'had', x->'had'));
end $$;

-- ---------- 설정 저장과 불러오기 ----------
create or replace function public.save_get() returns json language sql stable security definer set search_path = '' as $$
  select coalesce((select json_build_object('rev', s.rev, 'at', s.at, 'now', public.g_ms(), 'state', s.save) from public.game_saves s where s.uid = public.g_me() and s.mig >= 3), json_build_object('error', 'HELLO_FIRST')) $$;
-- 재화와 상관없는 설정만 받음. 목록에 없는 것이 하나라도 있으면 모두 거절
create or replace function public.save_put(p_set jsonb) returns json language plpgsql volatile security definer set search_path = '' as $$
#variable_conflict use_column
declare u uuid := public.g_me(); s public.game_saves; k text; v jsonb; c jsonb; ok boolean; m jsonb;
begin
  if u is null then return json_build_object('error', 'AUTH_REQUIRED'); end if; if jsonb_typeof(p_set) is distinct from 'object' or octet_length(p_set::text) > 16384 then return json_build_object('error', 'INVALID_FIELD'); end if;
  select * into s from public.game_saves q where q.uid = u for update; if not found or s.mig < 3 then return json_build_object('error', 'HELLO_FIRST'); end if; c := public.g_c();
  for k, v in select * from jsonb_each(p_set) loop
    ok := case when k in ('gfxManual', 'noFlash', 'calmCam', 'forgeSkip', 'passAsk', 'useAmulet', 'useBoost', 'farmSeen') then jsonb_typeof(v) = 'boolean' when k = 'gfx' then v #>> '{}' in ('high', 'mid', 'low', 'medium', 'ultra') when k = 'vol' then jsonb_typeof(v) = 'array' and jsonb_array_length(v) = 2 and not exists (select 1 from jsonb_array_elements(v) x where jsonb_typeof(x) <> 'number' or (x::text)::numeric not between 0 and 100)
      when k = 'testMode' then jsonb_typeof(v) = 'boolean' and c #> '{test,open}' = 'true'::jsonb -- 테스터 모드는 열려 있는 동안만
      when k = 'vfxAlpha' then jsonb_typeof(v) = 'number' and v::text ~ '^(100|[1-9]?[0-9])$'
      when k = 'tutorialVer' then v in ('0'::jsonb, '2'::jsonb) when k = 'lesson' then v = '3'::jsonb when k = 'equippedBait' then jsonb_typeof(v) = 'string' and c->'baits' ? (v #>> '{}')
      when k = 'currentMapId' then exists (select 1 from jsonb_array_elements(c->'maps') x where x->'id' = v and (x->>'lv')::int <= public.jn(s.save, 'level'))
      when k = 'roughSel' then jsonb_typeof(v) = 'object' and not exists (select 1 from jsonb_each(v) e where e.value not in ('0'::jsonb, '1'::jsonb, '2'::jsonb) or not exists (select 1 from jsonb_array_elements(c->'maps') x where x->>'id' = e.key))
      when k = 'heard' then jsonb_typeof(v) = 'number' and (v::text)::numeric between 0 and public.jn(s.save, 'story') + 1 else false end;
    if not coalesce(ok, false) then return json_build_object('error', 'INVALID_FIELD', 'more', left(k, 40)); end if;
  end loop;
  if p_set ? 'testMode' and p_set->'testMode' is distinct from s.save->'testMode' then s.save := public.g_grow(c, s.save, public.g_ms()); end if; -- 바꾸기 전까지 자란 것은 그때의 배율로
  if p_set ? 'farmSeen' then s.save := public.jset(s.save, '1', 'farm', 'seen'); p_set := p_set - 'farmSeen'; end if;
  if public.jn(p_set, 'heard') > public.jn(s.save, 'heard') then -- 그 해역에 가야 시작되는 이야기
    m := c->'story'->public.jn(s.save, 'story')::int; if m->'at' = '1'::jsonb and coalesce(p_set->>'currentMapId', s.save->>'currentMapId') is distinct from m->>'map' then p_set := p_set - 'heard'; elsif public.jn(s.save, 'story') = 0 and not s.save->'pages' ? 'open' then p_set := p_set || jsonb_build_object('pages', (s.save->'pages') || '"open"'::jsonb); end if;
  else p_set := p_set - 'heard'; end if;
  perform public.g_tm(u, s.save); perform public.g_tm(u, s.save || p_set); -- 끄는 경우에도 켜져 있던 것을 남김
  update public.game_saves set save = s.save || p_set where uid = u; return json_build_object('ok', true, 'rev', s.rev);
end $$;

-- ---------- 예전 기록 옮기기 (계정마다 한 번) ----------
-- 원본을 그대로 남기고, 가진 것은 모두 옮김. 범위를 벗어난 값은 한도로 줄이고 game_quarantine에 적어 관리자가 확인 (그동안 순위와 대회만 쉼)
create or replace function public.g_migrate(c jsonb, p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
#variable_conflict use_column
declare
  st jsonb; why text[] := '{}'; k text; id text; v jsonb; n numeric; cap int; x jsonb; L jsonb; i int; f public.game_fish; v_ms bigint := public.g_ms(); z jsonb; mx float8; e record;
begin
  for k, id in select * from (values ('shoes', 'necklaces'), ('gloves', 'earrings'), ('watches', 'bracelets')) q loop -- 이름이 바뀐 악세서리
    if p->'owned' ? k then p := jsonb_set(jsonb_set(p, array['owned', id], coalesce(p #> array['owned', id], '[]') || coalesce((select jsonb_agg(replace(y, k || '_', id || '_')) from jsonb_array_elements_text(p #> array['owned', k]) y), '[]')), '{owned}', (jsonb_set(p, array['owned', id], coalesce(p #> array['owned', id], '[]') || coalesce((select jsonb_agg(replace(y, k || '_', id || '_')) from jsonb_array_elements_text(p #> array['owned', k]) y), '[]'))->'owned') - k); end if;
    if p #>> array['equipped', k] is not null then p := jsonb_set(p, array['equipped', id], to_jsonb(replace(p #>> array['equipped', k], k || '_', id || '_'))); end if; end loop;
  if p->'cheat' = 'true'::jsonb or p->'devMode' = 'true'::jsonb then why := why || 'cheat'::text; end if; if p->'testMode' = 'true'::jsonb and c #> '{test,open}' is distinct from 'true'::jsonb then why := why || 'test'::text; end if;
  if p->'storyVer' is distinct from '2'::jsonb then p := p || '{"storyVer": 2, "story": 0, "heard": 0, "pages": [], "letters": []}'; end if; if p->'ptVer' is distinct from '2'::jsonb then p := p || '{"ptVer": 2, "points": {}}'; end if; if p->'couponVer' is distinct from '2'::jsonb then p := p || '{"couponVer": 2, "coupons": {}, "forgeBoost": 0, "xpBoost": 1}'; end if;
  if p->'roughVer' is distinct from '3'::jsonb then p := p || jsonb_build_object('roughVer', 3, 'roughSel', '{}'::jsonb, 'roughOpen', (select coalesce(jsonb_object_agg(q.key, case when public.jn(p, 'roughOpen', q.key) > 2 then 2 when public.jn(p, 'roughOpen', q.key) > 0 then 1 else 0 end), '{}') from jsonb_each(coalesce(p->'roughOpen', '{}')) q)); end if;
  st := public.g_norm(c, p);
  foreach k in array array['gold', 'pearls', 'xp', 'amulet', 'legendCaught', 'story', 'heard', 'restaurantTier', 'level'] loop
    n := public.jn(st, k); cap := case k when 'level' then jsonb_array_length(c->'need') when 'restaurantTier' then jsonb_array_length(c->'rest') when 'story' then jsonb_array_length(c->'story') when 'heard' then public.jn(st, 'story')::int + 1 end;
    if n < 0 or n > coalesce(cap, 1e13) then why := why || k; end if; st := st || jsonb_build_object(k, least(coalesce(cap, 1e13), greatest(case when k in ('level', 'restaurantTier') then 1 else 0 end, n))); end loop;
  for k in select * from jsonb_object_keys(c->'new'->'owned') loop -- 장비와 강화 단계
    if exists (select 1 from jsonb_array_elements_text(st #> array['owned', k]) y where c #>> array['items', y, 'cat'] is distinct from k) then why := why || ('owned.' || k); end if;
    st := jsonb_set(st, array['owned', k], (select coalesce(jsonb_agg(distinct y), '[]') from jsonb_array_elements((st #> array['owned', k]) || (c #> array['new', 'owned', k])) y where c #>> array['items', y #>> '{}', 'cat'] = k));
    if st #>> array['equipped', k] is not null and not public.g_own(st, k, st #>> array['equipped', k]) then st := jsonb_set(st, array['equipped', k], c #> array['new', 'equipped', k]); end if;
    if st->'enhancements' ? k then L := '{}'; for id, v in select * from jsonb_each(st #> array['enhancements', k]) loop
      if c #>> array['items', id, 'cat'] is distinct from k then continue; end if; cap := case when public.g_kind(c, id) = '' then 16 else 9 end; n := public.jn(st, 'enhancements', k, id); if n < 0 or n > cap or n <> trunc(n) then why := why || ('enh.' || id); end if; L := L || jsonb_build_object(id, trunc(least(cap, greatest(0, n)))); end loop; st := jsonb_set(st, array['enhancements', k], L); end if; end loop;
  st := st || jsonb_build_object('captains', (select jsonb_agg(distinct y) from jsonb_array_elements((st->'captains') || (c->'new'->'captains')) y where c->'caps' ? (y #>> '{}'))); if not st->'captains' ? (st->>'captainId') then st := st || '{"captainId": "char_sera"}'; end if;
  if exists (select 1 from jsonb_object_keys(st->'points') y where not c->'points' ? y or public.jn(st, 'points', y) not between 0 and 10 or public.jn(st, 'points', y) <> trunc(public.jn(st, 'points', y))) or (select coalesce(sum(public.jn(st, 'points', y)), 0) from jsonb_object_keys(st->'points') y) > public.jn(st, 'level') then why := why || 'points'::text; st := st || '{"points": {}}'; end if;
  st := jsonb_set(st, '{baits}', (c #> '{new,baits}') || (select coalesce(jsonb_object_agg(y.key, trunc(greatest(0, public.jn(st, 'baits', y.key)))), '{}') from jsonb_each(st->'baits') y where c->'baits' ? y.key));
  foreach k in array array['scale', 'shard'] loop st := jsonb_set(st, array['mats', k], (select coalesce(jsonb_object_agg(y.key, trunc(greatest(0, public.jn(st, 'mats', k, y.key)))), '{}') from jsonb_each(coalesce(st #> array['mats', k], '{}')) y)); end loop;
  st := jsonb_set(st, '{forgeFever}', (select coalesce(jsonb_object_agg(y.key, trunc(greatest(0, public.jn(st, 'forgeFever', y.key)))), '{}') from jsonb_each(st->'forgeFever') y where c->'items' ? y.key));
  st := public.g_forgefix(c, (st - 'forgeVer') || '{"maxEnh": {}, "pearlGate": {}, "brokenAt": {}}'); -- 가장 높은 단계와 진주 돌파는 옮긴 강화 단계에서 정함
  st := st || '{"inherit": {}, "towDebt": 0, "pearlDue": 0, "ptWeek": ""}'; -- v3.1에서 생긴 것은 처음부터 셈
  st := st || jsonb_build_object('pity', '{}'::jsonb, 'roughOpen', (select coalesce(jsonb_object_agg(y->>'id', least(2, greatest(0, public.jn(st, 'roughOpen', y->>'id')))), '{}') from jsonb_array_elements(c->'maps') y where public.jn(st, 'roughOpen', y->>'id') > 0));
  L := '{}'; for k, v in select * from jsonb_each(st->'dex') loop -- 도감. 크기는 어종의 범위 안으로
    select * into f from public.game_fish q where q.id = k; if f.id is null then continue; end if; n := public.jn(v, 'maxCm'); if p->'sizeVersion' = '3'::jsonb and n > f.max + 0.1 then why := why || ('dex.' || k); end if;
    L := L || jsonb_build_object(k, jsonb_build_object('count', greatest(1, trunc(public.jn(v, 'count'))), 'maxCm', least(f.max, greatest(f.min, n)), 'rg', least(2, greatest(0, public.jn(v, 'rg'))))); end loop; st := st || jsonb_build_object('dex', L);
  L := '[]'; for v in select * from jsonb_array_elements(st->'cargo') limit 80 loop -- 어창. 값은 그 크기와 난이도에서 나올 수 있는 가장 큰 값까지
    select * into f from public.game_fish q where q.id = v->>'id'; if f.id is null then continue; end if; n := least(f.max, greatest(f.min, public.jn(v, 'cm'))); i := public.g_sizeidx(c, f, round(n * 10)::int);
    mx := public.g_round(f.price * (c #>> array['sizes', i::text, 'price'])::float8 * (c #>> array['rough', least(2, greatest(0, public.jn(v, 'rough')))::int::text, 'gold'])::float8 * 1.3); if public.jn(v, 'price') > mx * 1.01 + 1 then why := why || 'cargo'::text; end if;
    L := L || jsonb_build_array((v - 'trade') || jsonb_build_object('uid', coalesce(nullif(v->>'uid', ''), gen_random_uuid()::text), 'cm', n, 'rank', c #> array['sizes', i::text, 'k'], 'price', least(mx, greatest(0, public.jn(v, 'price'))), 'grade', c->'grades'->f.grade, 'name', f.name, 'img', f.img, 'icon', f.icon, 'rough', least(2, greatest(0, public.jn(v, 'rough')))::int)); end loop; st := st || jsonb_build_object('cargo', L);
  L := '[]'; for v in select * from jsonb_array_elements(st->'cookingJobs') limit 6 loop
    select * into f from public.game_fish q where q.id = v->>'fishId'; if f.id is null then continue; end if; mx := f.price * 3 * 7 * 1.3 * 2 * 1.2; if public.jn(v, 'reward') > mx then why := why || 'cook'::text; end if;
    L := L || jsonb_build_array(v || jsonb_build_object('uid', coalesce(nullif(v->>'uid', ''), gen_random_uuid()::text), 'reward', least(mx, greatest(0, public.jn(v, 'reward'))), 'startTime', least(v_ms, public.jn(v, 'startTime')), 'durationMs', least(600000, greatest(0, public.jn(v, 'durationMs'))), 'x', 1)); end loop; st := st || jsonb_build_object('cookingJobs', L);
  -- 양식장: 넣을 때의 크기를 서버가 확인한 적이 없으므로 지금 크기부터 새로 잼
  z := st->'farm'; if public.jn(z, 'v') < 2 then z := z || jsonb_build_object('eggs', case when jsonb_typeof(z->'pets') = 'array' then jsonb_array_length(z->'pets') else 0 end, 'pet', null, 'buy', '{}'::jsonb) - 'pets' - 'petDay'; end if;
  L := '[]'; for i in 0..7 loop v := z->'pens'->i; select * into f from public.game_fish q where q.id = v->>'id'; if f.id is null then L := L || 'null'::jsonb; continue; end if;
    if f.grade = 5 then if public.jn(st, 'farm', 'v') < 2 then z := public.jinc(z, 30, 'beads'); end if; L := L || 'null'::jsonb; continue; end if; n := least(1, greatest(0, public.jn(v, 'r')));
    L := L || jsonb_build_array(jsonb_build_object('id', f.id, 'r', n, 'r0', n, 's', n, 'putAt', v_ms, 'at', least(v_ms, greatest(v_ms - 28800000, public.jn(v, 'at'))), 'food', least(28800000, greatest(0, public.jn(v, 'food'))), 'k', least(1.5, greatest(1, public.jn(v, 'k'))), 'fed', 0, 'ate', 0)); end loop;
  foreach k in array array['beads', 'eggs', 'opened', 'miss', 'freed'] loop n := public.jn(z, k); if n < 0 or k = 'miss' and n > 19 then why := why || ('farm.' || k); end if; z := z || jsonb_build_object(k, trunc(least(case k when 'miss' then 19 else 1e9 end, greatest(0, n)))); end loop;
  if exists (select 1 from jsonb_object_keys(z->'stars') y where public.jn(z, 'stars', y) > 5) then why := why || 'farm.stars'::text; end if; z := z || jsonb_build_object('stars', (select coalesce(jsonb_object_agg(y.key, least(5, greatest(0, public.jn(z, 'stars', y.key)))), '{}') from jsonb_each(z->'stars') y where exists (select 1 from jsonb_array_elements(c->'pets') q where q->>'id' = y.key)));
  if z->>'pet' is not null and public.jn(z, 'stars', z->>'pet') < 1 then z := z || '{"pet": null}'; end if; st := st || jsonb_build_object('farm', z || jsonb_build_object('v', 3, 'pens', L, 'open', least(8, greatest(3, public.jn(z, 'open'))), 'gift', case when public.jn(z, 'gift') > 0 then 1 else 0 end, 'clock', v_ms));
  st := st || jsonb_build_object('titles', (select coalesce(jsonb_agg(distinct y), '[]') from jsonb_array_elements(st->'titles') y where y #>> '{}' ~ '^[a-z]{2,12}[1-5]?$'), 'cheat', 'cheat' = any(why), 'testMode', public.g_tester(c, p), 'devMode', false, 'era', public.game_era(), 'sizeVersion', 3) - 'mail' - 'coupons' || '{"mail": {}, "coupons": {}}';
  if public.jn(st, 'rec', 'v') < 1 then st := jsonb_set(st, '{rec}', (st->'rec') || jsonb_build_object('v', 1, 'top', (select coalesce(max((y.value #>> '{}')::numeric), 0) from jsonb_each(st->'enhancements') q, jsonb_each(q.value) y))); end if; -- 기록을 재기 전의 저장 데이터
  return jsonb_build_object('st', st, 'why', to_jsonb(why));
end $$;

-- ---------- 접속 ----------
-- 선착순 이벤트: 자리마다 번호 하나, 한 사람은 한 번. 줄을 잠그므로 한꺼번에 들어와도 정원을 넘지 않음
create table if not exists public.game_event (key text primary key, cap int not null, n int not null default 0);
create table if not exists public.game_event_got (event text not null references public.game_event(key) on delete cascade, uid uuid not null, n int not null, primary key (event, uid), unique (event, n));
alter table public.game_event enable row level security; alter table public.game_event_got enable row level security; revoke all on public.game_event, public.game_event_got from anon, authenticated;
-- 선장의 의견함 회차 식별자. 바꾸면 설문을 새로 받음
create or replace function public.g_fb_tag() returns text language sql immutable set search_path = '' as $$ select 'Alpha_1'::text $$;
-- 테스터 모드를 켠 채 플레이한 설문 회차를 남김 (나중에 꺼도 설문에는 8배로 적힘)
create or replace function public.g_tm(u uuid, st jsonb) returns void language sql volatile set search_path = '' as $$
  update public.game_players p set tm_tag = public.g_fb_tag() where p.uid = u and public.g_tester(public.g_c(), st) and p.tm_tag is distinct from public.g_fb_tag() $$;

-- 첫 뱃길을 연 자: 테스트 중 레벨 20(일곱 해역)에 닿는 순간의 순서로 5명. g_commit에서 부름
create or replace function public.g_route(u uuid, st jsonb) returns void language plpgsql volatile set search_path = '' as $$
declare n int; r text;
begin
  if not public.test_on() or st->'cheat' = 'true'::jsonb or public.g_held(public.g_c(), u) or not exists (select 1 from public.game_players p where p.uid = u and not p.skip and not p.dev) then return; end if;
  r := 't' || (public.test_now()->>'round') || '_';
  n := public.g_join(r || 'route', 5, u);
  if n > 0 then insert into public.game_mail (key, to_uid, title, body, reward, ends_at) values (r || 'route_' || u, u, case when n = 1 then '가장 먼저 모든 바다를 연 선장님' else n || '번째로 모든 바다를 연 선장님' end, E'일곱 해역을 모두 열었습니다.\n지도에 없던 뱃길을 먼저 낸 다섯 분께만 드리는 칭호입니다.', '{"title": "route"}', clock_timestamp() + interval '30 days') on conflict (key) do nothing; end if;
end $$;

create or replace function public.g_join(p_key text, p_cap int, u uuid) returns int language plpgsql volatile set search_path = '' as $$
#variable_conflict use_column
declare e public.game_event;
begin
  if exists (select 1 from public.game_event_got g where g.event = p_key and g.uid = u) then return 0; end if;
  insert into public.game_event (key, cap, n) values (p_key, p_cap, 0) on conflict do nothing; select * into e from public.game_event x where x.key = p_key for update;
  if e.n >= e.cap or exists (select 1 from public.game_event_got g where g.event = p_key and g.uid = u) then return 0; end if;
  update public.game_event set n = e.n + 1 where key = p_key; insert into public.game_event_got (event, uid, n) values (p_key, u, e.n + 1); return e.n + 1;
end $$;

-- 게임이 켜질 때와 부두에 돌아올 때 부름. 믿는 것은 이름과 버전뿐이고, 레벨과 기록은 서버에 있는 것을 씀
-- p_old: 이 브라우저에 남아 있던 예전 비밀 번호 (예전 기록의 주인이라는 증거), p_new: 지워진 기록 대신 새로 시작
create or replace function public.player_hello(p_nick text, p_ver text default '', p_rev int default 0, p_old uuid default null, p_new boolean default false) returns json language plpgsql volatile security definer set search_path = '' as $$
#variable_conflict use_column
declare
  a uuid := auth.uid(); u uuid; p public.game_players; s public.game_saves; c jsonb := public.g_c(); x jsonb; v_nick text := left(btrim(regexp_replace(coalesce(p_nick, ''), '[[:cntrl:]<>]', '', 'g')), 10); v_day date := public.cup_day(); v_on boolean := public.test_on(); r text := 't' || (public.test_now()->>'round') || '_';
  v_lv int; v_sold numeric; v_caught int; n int; v_no int; v_ms bigint := public.g_ms(); v_keep timestamptz := clock_timestamp() + interval '30 days'; v_ok boolean; L jsonb; v_king bigint;
begin
  if a is null then return json_build_object('error', 'AUTH_REQUIRED'); end if;
  perform pg_advisory_xact_lock(73120281, hashtext(a::text)); u := public.g_me();
  if u is not null and public.game_gone(u) then if not p_new then return json_build_object('error', 'GONE'); end if; delete from public.game_auth where auth_uid = a; u := null; p_old := null; end if;
  if u is null then
    if p_old is not null and public.game_gone(p_old) then if not p_new then return json_build_object('error', 'GONE'); end if; p_old := null; end if;
    if p_old is not null and (exists (select 1 from public.game_players q where q.uid = p_old) or exists (select 1 from public.game_saves q where q.uid = p_old)) then u := p_old; else u := gen_random_uuid(); end if;
    insert into public.game_auth (auth_uid, uid) values (a, u) on conflict do nothing; u := public.g_me();
  end if;
  if v_nick = '' then select q.nick into v_nick from public.game_players q where q.uid = u; v_nick := coalesce(v_nick, '선장'); end if; perform public.g_tidy(); -- 이름을 보내지 않으면 쓰던 이름 그대로
  -- 선장 번호: 100000~999999에서 비어 있는 번호
  for i in 1..30 loop
    exit when exists (select 1 from public.game_players q where q.uid = u);
    v_no := 100000 + floor(random() * 900000)::int; continue when exists (select 1 from public.game_trash t where t.no = v_no); -- 지운 유저의 번호는 복구할 수 있게 비워 둠
    insert into public.game_players (uid, no, nick) values (u, v_no, v_nick) on conflict do nothing;
  end loop;
  insert into public.game_saves (uid, save, mig) values (u, public.g_roll(c, public.g_norm(c, jsonb_build_object('era', public.game_era()))), 3) on conflict do nothing;
  select * into s from public.game_saves q where q.uid = u for update;
  if s.mig < 3 then
    insert into public.game_backup_v2 (uid, save, rev) values (u, s.save, s.rev) on conflict do nothing; x := public.g_migrate(c, s.save);
    if jsonb_array_length(x->'why') > 0 or s.watch > 0 then insert into public.game_quarantine (uid, why) values (u, (select coalesce(array_agg(distinct q), '{}') from jsonb_array_elements_text((x->'why') || case when s.watch > 0 then '["watch"]'::jsonb else '[]'::jsonb end) q)) on conflict do nothing; end if;
    update public.game_saves set save = public.g_titles(c, public.g_roll(c, x->'st')), mig = 3, rev = s.rev + 1, lv = public.jn(x->'st', 'level')::int, gold = public.jn(x->'st', 'gold'), pearls = public.jn(x->'st', 'pearls') where uid = u returning * into s;
  end if;
  x := public.g_forgefix(c, public.g_grow(c, public.g_roll(c, s.save), v_ms)); -- 날짜와 양식장을 지금 시각으로
  -- 우편으로 받은 칭호는 기록을 초기화해도 다시 돌려받음. 낚시왕은 끝나는 시각까지만
  select coalesce(jsonb_agg(distinct q.t), '[]') into L from (select jsonb_array_elements(x->'titles') as t union select m.reward->'title' from public.game_mail_got g join public.game_mail m on m.id = g.mail where g.uid = u and not m.off and m.reward ? 'title' and ((m.reward->>'until') is null or (m.reward->>'until')::bigint > v_ms)) q;
  select coalesce(max((m.reward->>'until')::bigint), 0) into v_king from public.game_mail_got g join public.game_mail m on m.id = g.mail where g.uid = u and not m.off and m.reward->>'title' = 'king'; if v_king <= v_ms then L := L - 'king'; end if;
  x := x || jsonb_build_object('titles', L, 'nickname', v_nick, 'king', v_king); if coalesce(x->>'title', '') <> '' and not L ? (x->>'title') then x := x || jsonb_build_object('title', public.g_best(x)); end if;
  if x is distinct from s.save then update public.game_saves set save = x where uid = u returning * into s; end if; perform public.g_metric(u, s.save);
  v_lv := public.jn(s.save, 'level')::int; v_sold := public.jn(s.save, 'rec', 'sold'); v_caught := (select coalesce(sum(public.jn(e.value, 'count')), 0) from jsonb_each(s.save->'dex') e)::int; v_ok := s.save->'cheat' is distinct from 'true'::jsonb and not public.g_held(c, u);
  update public.game_players q set nick = v_nick, lv = v_lv, sold = v_sold, caught = v_caught, cheat = not v_ok, seen_at = clock_timestamp(), sold0 = case when v_on then coalesce(q.sold0, v_sold) else q.sold0 end, caught0 = case when v_on then coalesce(q.caught0, v_caught) else q.caught0 end,
    days = case when v_on and q.day is distinct from v_day then q.days + 1 else q.days end, day = case when v_on then v_day else q.day end where q.uid = u returning * into p;
  update public.rank_players set nick = v_nick where uid = u and nick <> v_nick; perform public.visit_mark(u, v_lv);
  if v_on then
    insert into public.game_mail (key, to_uid, title, body, reward, ends_at) values (r || 'alpha_' || u, u, '테스트에 와 주셔서 감사합니다',
      E'첫 물결을 함께 타 주신 선장님께 칭호를 드립니다.\n\n오류를 찾거나 의견이 있으면 꼭 알려 주세요. 설정에 있는 선장 번호를 함께 적어 주시면 확인하기가 쉽습니다.', '{"title": "alpha"}', v_keep) on conflict (key) do nothing;
    if not p.skip and not p.dev then -- 새벽 부두의 선장: 테스트를 시작한 뒤 먼저 접속한 20명
      n := public.g_join(r || 'dawn', 20, u); if n > 0 then insert into public.game_mail (key, to_uid, title, body, reward, ends_at) values (r || 'dawn_' || u, u, case when n = 1 then '가장 먼저 부두에 나온 선장님' else n || '번째로 부두에 나온 선장님' end, E'해가 뜨기도 전에 부두에 나와 주셨습니다.\n가장 먼저 도착한 스무 분께만 드리는 칭호입니다.', '{"title": "dawn"}', v_keep) on conflict (key) do nothing; end if; end if;
    if p.days >= 7 then -- 매일 켜진 등불: 테스트 기간에 7일 접속
      insert into public.game_mail (key, to_uid, title, body, reward, ends_at) values (r || 'lantern_' || u, u, '7일 동안 켜진 등불', E'누적 7일 이상 부두에 불을 밝혀 주셨습니다.\n그 등불을 칭호로 돌려 드립니다.', '{"title": "lantern"}', v_keep) on conflict (key) do nothing; end if;
  end if;
  return json_build_object('no', p.no, 'era', public.game_era(), 'rev', s.rev, 'now', public.g_ms(), 'state', s.save, 'test', v_on, 'days', p.days, 'ranked', v_ok, 'fb', json_build_object('tag', public.g_fb_tag(), 'done', exists (select 1 from public.game_surveys q where q.uid = u and q.tag = public.g_fb_tag()), 'asked', p.fb_seen is not distinct from public.g_fb_tag()), 'dev', p.dev, 'tester', c->'test', 'pw', (select case when g.temp then 'temp' else 'set' end from public.game_pass g where g.uid = u), -- pw: 비밀번호를 정했는지, dev: 개발자 모드를 켤 수 있는지, tester: 테스터 모드가 열려 있는지와 배율
    'battle', (select b.id from public.game_battles b where b.uid = u and b.state = 'open' and b.ends_at > public.g_now()), 'sea', (select greatest(0, 95000 - (v_ms - floor(extract(epoch from q.sea_at) * 1000)))::bigint from public.game_clock q where q.uid = u),
    'mails', coalesce((select json_agg(json_build_object('id', t.id, 'title', t.title, 'body', t.body, 'reward', t.reward, 'at', t.at, 'ends', t.ends_at, 'got', t.got_at is not null) order by t.id desc) from (
      select m.*, g.at as got_at from public.game_mail m left join public.game_mail_got g on g.mail = m.id and g.uid = u where (m.to_uid = u or m.to_uid is null) and not m.off and m.ends_at > clock_timestamp() order by m.id desc limit 60) t), '[]'::json));
end $$;

-- 비밀번호 정하기와 바꾸기. 로그인한 기기에서만. p_key: 브라우저가 선장 번호와 비밀번호를 섞어 만든 64자리 값
create or replace function public.pass_set(p_key text) returns json language plpgsql volatile security definer set search_path = '' as $$
#variable_conflict use_column
declare u uuid := public.g_me(); v_no int; v_at timestamptz;
begin
  if u is null then return json_build_object('error', 'AUTH_REQUIRED'); end if; if coalesce(p_key, '') !~ '^[0-9a-f]{64}$' then return json_build_object('error', 'BAD_REQUEST'); end if;
  select p.no into v_no from public.game_players p where p.uid = u; if not found then return json_build_object('error', 'HELLO_FIRST'); end if;
  select g.at into v_at from public.game_pass g where g.uid = u; if v_at > clock_timestamp() - interval '3 seconds' then return json_build_object('error', 'TOO_FAST'); end if;
  insert into public.game_pass (uid, hash) values (u, public.pass_hash(p_key)) on conflict (uid) do update set hash = excluded.hash, temp = false, at = clock_timestamp(); return json_build_object('ok', true, 'no', v_no);
end $$;
-- 선장 번호와 비밀번호로 이어하기. 번호가 없든 비밀번호가 없든 틀렸든 답은 같고, 걸리는 시간도 비슷함
-- 로그인과 번호마다 10분에 5번까지 틀릴 수 있음. p_ok: 지금 기기에 있던 기록을 두고 옮겨 가는 것에 동의했는지
create or replace function public.save_login(p_no int, p_key text, p_ok boolean default false) returns json language plpgsql volatile security definer set search_path = '' as $$
#variable_conflict use_column
declare a uuid := auth.uid(); me uuid := public.g_me(); u uuid; g public.game_pass; s public.game_saves; k1 text := 'u:' || coalesce(a::text, ''); k2 text := 'n:' || md5(coalesce(p_no, 0)::text); good boolean; d text; v_nick text;
begin
  if a is null then return json_build_object('error', 'AUTH_REQUIRED'); end if;
  perform pg_advisory_xact_lock(73120271, hashtext(k1)); perform pg_advisory_xact_lock(73120272, hashtext(k2)); -- 한꺼번에 많이 보내 횟수를 넘기는 것 막기
  if (select count(*) from public.game_tries t where t.key = k1 and t.expires_at > clock_timestamp()) >= 5 or (select count(*) from public.game_tries t where t.key = k2 and t.expires_at > clock_timestamp()) >= 5 then return json_build_object('error', 'AUTH_LIMIT'); end if;
  select p.uid, p.nick into u, v_nick from public.game_players p where p.no = p_no; select * into g from public.game_pass x where x.uid = u;
  select val #>> '{}' into d from public.game_config where key = 'dummy'; if d is null then d := public.pass_hash(gen_random_uuid()::text); insert into public.game_config (key, val) values ('dummy', to_jsonb(d)) on conflict do nothing; end if;
  good := public.pass_same(coalesce(p_key, ''), coalesce(g.hash, d)) and g.hash is not null and coalesce(p_key, '') ~ '^[0-9a-f]{64}$' and not public.game_gone(u);
  if not coalesce(good, false) then insert into public.game_tries (key, at, expires_at) select k, clock_timestamp(), clock_timestamp() + interval '10 minutes' from unnest(array[k1, k2]) k; return json_build_object('error', 'AUTH_FAILED'); end if;
  if me = u then return json_build_object('ok', true, 'same', true, 'temp', g.temp); end if;
  select * into s from public.game_saves x where x.uid = me; if s.uid is not null and not coalesce(p_ok, false) and (public.jn(s.save, 'level') > 1 or s.save->'dex' <> '{}'::jsonb) then return json_build_object('need', 'switch', 'nick', v_nick, 'lv', (select x.lv from public.game_saves x where x.uid = u), 'mine', s.lv, 'pw', exists (select 1 from public.game_pass x where x.uid = me)); end if;
  insert into public.game_auth (auth_uid, uid) values (a, u) on conflict (auth_uid) do update set uid = excluded.uid, at = clock_timestamp(); delete from public.game_tries t where t.key in (k1, k2);
  return json_build_object('ok', true, 'nick', v_nick, 'temp', g.temp);
end $$;

-- ---------- 순위표 ----------
-- 지금 시즌의 기록만 겨룸. 예전 기록은 지난 시즌으로 남겨 둠 (읽기만)
create or replace function public.rank_board(u uuid, p_fish text, p_season int) returns jsonb language sql stable set search_path = '' as $$
  with mine as (select r.cm10, r.at, r.uid from public.rank_records r where r.season = p_season and r.fish = p_fish and r.uid = u)
  select jsonb_build_object('season', p_season, 'total', (select count(*) from public.rank_records r where r.season = p_season and r.fish = p_fish),
    'me', (select jsonb_build_object('cm', m.cm10 / 10.0, 'place', 1 + (select count(*) from public.rank_records r where r.season = p_season and r.fish = p_fish and (r.cm10 > m.cm10 or (r.cm10 = m.cm10 and (r.at, r.uid) < (m.at, m.uid))))) from mine m),
    'top', coalesce((select jsonb_agg(jsonb_build_object('place', t.n, 'nick', t.nick, 'title', t.title, 'cm', t.cm10 / 10.0, 'me', t.uid is not distinct from u) order by t.n) from (
      select row_number() over (order by r.cm10 desc, r.at, r.uid) as n, p.nick, p.title, r.cm10, r.uid from public.rank_records r join public.rank_players p on p.uid = r.uid where r.season = p_season and r.fish = p_fish order by r.cm10 desc, r.at, r.uid limit 10) t), '[]')) $$;
create or replace function public.rank_top(p_fish text, p_season int default null) returns json language sql stable security definer set search_path = '' as $$ select public.rank_board(public.g_me(), p_fish, coalesce(p_season, public.g_season()))::json $$;
-- 모든 어종의 1위와 내 순위
create or replace function public.rank_champions() returns json language sql stable security definer set search_path = '' as $$
  with me as (select public.g_me() as u, public.g_season() as n), best as (select distinct on (r.fish) r.fish, r.uid, r.cm10 from public.rank_records r, me where r.season = me.n order by r.fish, r.cm10 desc, r.at, r.uid),
    cnt as (select r.fish, count(*) as total from public.rank_records r, me where r.season = me.n group by r.fish), mine as (select r.fish, 1 + (select count(*) from public.rank_records x where x.season = r.season and x.fish = r.fish and (x.cm10 > r.cm10 or (x.cm10 = r.cm10 and (x.at, x.uid) < (r.at, r.uid)))) as place from public.rank_records r, me where r.season = me.n and r.uid = me.u)
  select coalesce(json_agg(json_build_object('fish', b.fish, 'nick', p.nick, 'title', p.title, 'cm', b.cm10 / 10.0, 'champ', b.uid is not distinct from me.u, 'total', cnt.total, 'place', mine.place)), '[]'::json)
  from best b join public.rank_players p on p.uid = b.uid join cnt on cnt.fish = b.fish left join mine on mine.fish = b.fish, me $$;
-- 기록 올리기. 서버가 인정한 내 포획의 번호만 받고, 크기와 시각은 그 기록의 것을 씀. 같거나 작은 기록은 바꾸지 않음
create or replace function public.rank_submit(p_catch uuid) returns json language plpgsql volatile security definer set search_path = '' as $$
#variable_conflict use_column
declare u uuid := public.g_me(); k public.game_catches; n bigint;
begin
  if u is null then return json_build_object('error', 'AUTH_REQUIRED'); end if; select * into k from public.game_catches x where x.id = p_catch and x.uid = u; if not found then return json_build_object('error', 'NO_CATCH'); end if;
  if not k.ok or k.season <> public.g_season() or public.game_gone(u) or exists (select 1 from public.game_players p where p.uid = u and (p.skip or p.cheat)) or not exists (select 1 from public.game_fish f where f.id = k.fish and k.cm10 between ceil(f.min * 10) and floor(f.max * 10)) then return json_build_object('error', 'NOT_ALLOWED'); end if;
  insert into public.rank_players (uid, nick, title) select u, p.nick, coalesce(s.save->>'title', '') from public.game_players p join public.game_saves s on s.uid = p.uid where p.uid = u on conflict (uid) do update set nick = excluded.nick, title = excluded.title, last_at = now();
  select 1 + count(*) into n from public.rank_records r where r.season = k.season and r.fish = k.fish and r.uid <> u and r.cm10 >= k.cm10;
  insert into public.rank_records as r (season, fish, uid, cm10, cm, rough, at, catch) values (k.season, k.fish, u, k.cm10, k.cm10 / 10.0, k.rough, k.at, k.id) on conflict (season, fish, uid) do update set cm10 = excluded.cm10, cm = excluded.cm, rough = excluded.rough, at = excluded.at, catch = excluded.catch where r.cm10 < excluded.cm10;
  return (public.rank_board(u, k.fish, k.season) || jsonb_build_object('now', n))::json;
end $$;
-- 이번 주 대회
create or replace function public.cup_info() returns json language plpgsql volatile security definer set search_path = '' as $$
#variable_conflict use_column
declare u uuid := public.g_me(); v_day date := public.cup_day(); w date := public.cup_week(v_day);
begin
  perform public.cup_settle(); return (public.cup_board(u, w) || jsonb_build_object('week', w, 'ends', public.cup_ends(w), 'now', public.g_ms(), 'left', greatest(0, 5 - (select count(*) from public.cup_tries t where t.uid = u and t.day = v_day))))::json;
end $$;

-- 한 시간에 한 번 하는 정리. 한 번에 5000개까지만 지워 게임을 느리게 하지 않음
create or replace function public.g_tidy() returns void language plpgsql volatile set search_path = '' as $$
#variable_conflict use_column
declare v_now timestamptz := clock_timestamp();
begin
  insert into public.game_config as q (key, val) values ('tidy', to_jsonb(extract(epoch from v_now))) on conflict (key) do update set val = excluded.val where (q.val::text)::numeric < extract(epoch from v_now) - 3600; if not found then return; end if;
  delete from public.game_tries where ctid in (select t.ctid from public.game_tries t where t.expires_at < v_now limit 5000); delete from public.game_ops where ctid in (select t.ctid from public.game_ops t where t.at < v_now - interval '35 days' limit 5000);
  update public.game_battles set state = 'expired', done_at = v_now where id in (select b.id from public.game_battles b where b.state = 'open' and b.ends_at < v_now limit 5000); delete from public.game_battles where id in (select b.id from public.game_battles b where b.state <> 'open' and b.at < v_now - interval '60 days' limit 5000);
  delete from public.cup_tries where id in (select t.id from public.cup_tries t where t.day < public.cup_day() - 60 limit 5000); perform public.cup_settle();
end $$;

-- 설문 제출 때의 기록. play_secs는 접속과 부두 복귀 사이가 6분 안일 때만 쌓여 실제보다 적음
create or replace function public.g_survey_stats(u uuid) returns jsonb language plpgsql stable set search_path = '' as $$
#variable_conflict use_column
declare c jsonb := public.g_c(); st jsonb; v_lv int;
begin
  select s.save into st from public.game_saves s where s.uid = u;
  v_lv := public.jn(st, 'level')::int;
  return jsonb_build_object(
    'level', v_lv,
    'maps', (select count(*) from jsonb_array_elements(c->'maps') m where (m->>'lv')::int <= v_lv),
    'power', public.g_round((public.g_gear(c, st)->>'P')::float8),
    'caught', (select coalesce(sum(public.jn(e.value, 'count')), 0) from jsonb_each(coalesce(st->'dex', '{}')) e),
    'play_secs', (select sum(v.secs) from public.game_visits v where v.uid = u),
    'boss_tries', (select count(*) from public.game_battles b join public.game_fish f on f.id = b.fish where b.uid = u and b.kind = 'fishing' and f.grade = 5),
    'boss_wins', (select coalesce(sum(public.jn(st, 'dex', m->>'boss', 'count')), 0) from jsonb_array_elements(c->'maps') m),
    'forge_tries', (select count(*) from public.game_ops o where o.uid = u and o.action = 'forge'),
    'tester_mode_used', public.g_tester(c, st) or exists (select 1 from public.game_players p where p.uid = u and p.tm_tag = public.g_fb_tag()));
end $$;
-- 적은 글: 제어 문자를 지우고 앞뒤 공백을 뺌. 글이 아니면 빈 글
create or replace function public.g_text(v jsonb) returns text language sql immutable set search_path = '' as $$
  select case when jsonb_typeof(v) = 'string' then btrim(regexp_replace(v #>> '{}', '[\x01-\x08\x0B-\x1F\x7F]', '', 'g'), E' \t\n\u00a0\u3000') else '' end $$;
-- 간편 설문의 답: q1 q5는 1~5, q2 q3은 1~5 또는 'na'(미경험), q4는 1~2개('none'은 혼자), q6은 1000자까지(선택)
create or replace function public.g_survey_ok(a jsonb) returns boolean language plpgsql immutable set search_path = '' as $$
declare q4 jsonb; n int;
begin
  if jsonb_typeof(a) is distinct from 'object' or exists (select 1 from jsonb_object_keys(a) k where k not in ('q1', 'q2', 'q3', 'q4', 'q5', 'q6')) then return false; end if;
  if not coalesce((a->'q1') in ('1', '2', '3', '4', '5') and (a->'q5') in ('1', '2', '3', '4', '5') and (a->'q2') in ('1', '2', '3', '4', '5', '"na"') and (a->'q3') in ('1', '2', '3', '4', '5', '"na"'), false) then return false; end if;
  q4 := a->'q4'; if jsonb_typeof(q4) is distinct from 'array' then return false; end if;
  n := jsonb_array_length(q4); if n < 1 or n > 2 then return false; end if;
  if exists (select 1 from jsonb_array_elements(q4) e where e.value not in ('"gfx"', '"ui"', '"control"', '"battle"', '"story"', '"growth"', '"balance"', '"sound"', '"perf"', '"content"', '"none"', '"etc"')) then return false; end if;
  if n = 2 and (q4->0 = q4->1 or q4 ? 'none') then return false; end if;
  return not a ? 'q6' or jsonb_typeof(a->'q6') = 'string' and char_length(a->>'q6') <= 1000;
end $$;
-- 설문 보내기. 계정마다, 회차마다 한 번. 보상은 없음
create or replace function public.survey_send(p_answers jsonb) returns json language plpgsql volatile security definer set search_path = '' as $$
declare u uuid := public.g_me(); v_no int; a jsonb;
begin
  if auth.uid() is null or u is null then return json_build_object('error', 'AUTH_REQUIRED'); end if;
  if public.game_gone(u) then return json_build_object('error', 'GONE'); end if;
  if octet_length(p_answers::text) > 16384 or not public.g_survey_ok(p_answers) then return json_build_object('error', 'BAD_REQUEST'); end if;
  select p.no into v_no from public.game_players p where p.uid = u; if not found then return json_build_object('error', 'HELLO_FIRST'); end if;
  perform 1 from public.game_saves s where s.uid = u for update; -- 진행 중인 행동이 끝난 뒤의 기록을 남김
  a := case when p_answers ? 'q6' then jsonb_set(p_answers, '{q6}', to_jsonb(public.g_text(p_answers->'q6'))) else p_answers end;
  insert into public.game_surveys (uid, round, tag, no, answers, stats) values (u, coalesce((public.test_now()->>'round')::int, 0), public.g_fb_tag(), v_no, a, public.g_survey_stats(u)) on conflict do nothing;
  if not found then return json_build_object('error', 'ALREADY'); end if;
  return json_build_object('ok', true);
end $$;
-- 버그 제보와 아이디어 제안. 여러 번 보낼 수 있되 30초에 한 번, 하루 20번까지. 칭호는 관리자가 확인하고 우편으로 줌
create or replace function public.report_send(p_id uuid, p_kind text, p_body jsonb) returns json language plpgsql volatile security definer set search_path = '' as $$
declare u uuid := public.g_me(); v_no int; v_key text; v_what text; v_how text; v_body jsonb;
begin
  if auth.uid() is null or u is null then return json_build_object('error', 'AUTH_REQUIRED'); end if;
  if public.game_gone(u) then return json_build_object('error', 'GONE'); end if;
  if p_id is null or p_kind is null or p_kind not in ('bug', 'idea') or jsonb_typeof(p_body) is distinct from 'object' or octet_length(p_body::text) > 40000 then return json_build_object('error', 'BAD_REQUEST'); end if;
  v_key := public.g_text(p_body->(case p_kind when 'bug' then 'where' else 'area' end)); v_what := public.g_text(p_body->'what'); v_how := public.g_text(p_body->'how');
  if v_key = '' or v_what = '' or greatest(char_length(v_key), char_length(v_what), char_length(v_how)) > 2000
    or p_kind = 'idea' and v_key not in ('battle', 'fish', 'sea', 'gear', 'captain', 'farm', 'story', 'ui', 'etc') then return json_build_object('error', 'BAD_REQUEST'); end if;
  v_body := case p_kind when 'bug' then jsonb_build_object('where', v_key, 'what', v_what, 'how', v_how) else jsonb_build_object('area', v_key, 'what', v_what) end;
  select p.no into v_no from public.game_players p where p.uid = u; if not found then return json_build_object('error', 'HELLO_FIRST'); end if;
  perform 1 from public.game_saves s where s.uid = u for update; -- 같은 계정의 동시 요청은 차례로
  if exists (select 1 from public.game_reports r where r.uid = u and r.id = p_id) then return json_build_object('ok', true); end if;
  if exists (select 1 from public.game_reports r where r.uid = u and r.at > clock_timestamp() - interval '30 seconds') then return json_build_object('error', 'TOO_FAST'); end if;
  if (select count(*) from public.game_reports r where r.uid = u and r.at > clock_timestamp() - interval '24 hours') >= 20 then return json_build_object('error', 'LIMIT'); end if;
  insert into public.game_reports (uid, id, no, tag, kind, body) values (u, p_id, v_no, public.g_fb_tag(), p_kind, v_body);
  return json_build_object('ok', true);
end $$;
-- 의견함 안내 팝업: 회차마다 처음 한 번만 first. 설문을 이미 냈으면 안 보여 줌
create or replace function public.survey_asked() returns json language plpgsql volatile security definer set search_path = '' as $$
declare u uuid := public.g_me();
begin
  if auth.uid() is null or u is null then return json_build_object('error', 'AUTH_REQUIRED'); end if;
  update public.game_players p set fb_seen = public.g_fb_tag() where p.uid = u and p.fb_seen is distinct from public.g_fb_tag()
    and not exists (select 1 from public.game_surveys q where q.uid = u and q.tag = public.g_fb_tag());
  return json_build_object('ok', true, 'first', found);
end $$;

-- 게임이 부를 수 있는 함수는 아래뿐. 나머지는 모두 막음
do $do$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and (p.proname ~ '^(g|a)_' or p.proname in ('jn', 'jset', 'jinc', 'act', 'save_get', 'save_put', 'pass_set', 'save_login', 'player_hello', 'rank_board', 'rank_top', 'rank_champions', 'rank_submit', 'cup_info', 'cup_done', 'cup_day', 'cup_week', 'cup_ends', 'cup_fish', 'cup_prize', 'cup_board', 'cup_settle', 'survey_send', 'report_send', 'survey_asked')) loop
    execute format('revoke execute on function %s from public, anon, authenticated', f.sig); end loop;
end $do$;
grant execute on function public.act(uuid, int, text, jsonb), public.save_get(), public.save_put(jsonb), public.pass_set(text), public.save_login(int, text, boolean), public.player_hello(text, text, int, uuid, boolean), public.rank_top(text, int), public.rank_champions(), public.rank_submit(uuid), public.cup_info(), public.survey_send(jsonb), public.report_send(uuid, text, jsonb), public.survey_asked() to authenticated;

-- =====================================================================
-- 7. 관리자 (admin.html에서 씀)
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
    'sold', coalesce((select json_agg(json_build_object('no', x.no, 'nick', x.nick, 'n', x.n) order by x.n desc, x.joined_at) from public.test_rank('sold', 10) x), '[]'::json));
end $$;
-- 테스트 기간의 순위. 개발자 기능을 쓴 기록과 뺀 계정은 제외
create or replace function public.test_rank(p_what text, p_n int) returns table (uid uuid, no int, nick text, n numeric, joined_at timestamptz) language sql stable security definer set search_path = '' as $$
  select t.uid, t.no, t.nick, t.n, t.joined_at from (select p.uid, p.no, p.nick, p.joined_at, floor(case when p_what = 'sold' then p.sold - p.sold0 else p.caught - p.caught0 end) as n
    from public.game_players p where p.sold0 is not null and not p.skip and not p.cheat and not p.dev) t where t.n > 0 order by t.n desc, t.joined_at limit p_n $$;

-- 유저 찾기: 선장 번호나 닉네임. 비워 두면 최근에 접속한 순서
create or replace function public.admin_find(p_q text default '') returns json language plpgsql stable security definer set search_path = '' as $$
declare q text := lower(btrim(coalesce(p_q, '')));
begin
  if not public.admin_ok() then return json_build_object('error', 'admin'); end if;
  return coalesce((select json_agg(json_build_object('no', t.no, 'nick', t.nick, 'lv', t.lv, 'gold', s.gold, 'pearls', s.pearls, 'watch', s.watch, 'saved', s.at, 'caught', t.caught, 'days', t.days, 'joined', t.joined_at, 'seen', t.seen_at, 'cheat', t.cheat, 'skip', t.skip, 'dev', t.dev, 'pw', (select case when g.temp then 'temp' else 'set' end from public.game_pass g where g.uid = t.uid),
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
  if p_skip then
    delete from public.game_mail m where m.key in (r || 'dawn_' || u, r || 'route_' || u);
    update public.game_event e set cap = e.cap + 1 where exists (select 1 from public.game_event_got g where g.event = e.key and g.uid = u) and e.key in (r || 'dawn', r || 'route'); delete from public.game_event_got g where g.uid = u and g.event in (r || 'dawn', r || 'route'); end if;
  return json_build_object('ok', true);
end $$;

-- 개발자 모드 허용과 해제
create or replace function public.admin_dev(p_no int, p_dev boolean) returns json language plpgsql volatile security definer set search_path = '' as $$
begin
  if not public.admin_ok() then return json_build_object('error', 'admin'); end if;
  update public.game_players set dev = coalesce(p_dev, false) where no = p_no; if not found then return json_build_object('error', 'none'); end if;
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
  delete from public.game_tries t where t.key = 'n:' || md5(p_no::text);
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
    k := 'sold';
    insert into public.game_mail (key, to_uid, title, body, reward, ends_at)
      select r || k || '_' || x.uid, x.uid, '판매로 번 골드 ' || x.place || '위',
        '테스트 기간에 ' || to_char(x.n, 'FM999,999,999,999,999') || ' G를 벌어 ' || x.place || E'위에 올랐습니다.\n어창이 황금빛으로 빛날 만합니다.',
        jsonb_build_object('title', 'hold'), clock_timestamp() + interval '60 days'
      from (select q.*, row_number() over (order by q.n desc, q.joined_at) as place from public.test_rank(k, 3) q) x on conflict (key) do nothing;
    v_n := (select count(*) from public.game_mail m where starts_with(m.key, r || k || '_'));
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
    'visits', (select jsonb_agg(to_jsonb(x)) from public.game_visits x where x.uid = p_uid), 'game_src', (select jsonb_agg(to_jsonb(x)) from public.game_src x where x.uid = p_uid), 'game_catches', (select jsonb_agg(to_jsonb(x)) from public.game_catches x where x.uid = p_uid), 'game_reserve', (select jsonb_agg(to_jsonb(x)) from public.game_reserve x where x.uid = p_uid), 'game_school', (select jsonb_agg(to_jsonb(x)) from public.game_school x where x.uid = p_uid), 'game_quarantine', (select jsonb_agg(to_jsonb(x)) from public.game_quarantine x where x.uid = p_uid)))
    || jsonb_build_object('save', (select to_jsonb(x) from public.game_saves x where x.uid = p_uid), 'daily', (select jsonb_agg(to_jsonb(x)) from public.game_saves_daily x where x.uid = p_uid))
    || case when p_all then jsonb_build_object('pass', (select to_jsonb(x) from public.game_pass x where x.uid = p_uid), 'mail', (select jsonb_agg(to_jsonb(x)) from public.game_mail x where x.to_uid = p_uid),
      'got', (select jsonb_agg(to_jsonb(x)) from public.game_mail_got x where x.uid = p_uid)) else '{}'::jsonb end $$;
-- 묶음에서 표로 되돌리기
create or replace function public.pack_list(p jsonb, k text) returns jsonb language sql immutable set search_path = '' as $$ select case jsonb_typeof(p->k) when 'array' then p->k when 'object' then jsonb_build_array(p->k) else '[]'::jsonb end $$;
create or replace function public.user_unpack(p jsonb) returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  insert into public.game_players as g select r.* from jsonb_populate_recordset(null::public.game_players, (select coalesce(jsonb_agg('{"dev": false}'::jsonb || y), '[]') from jsonb_array_elements(public.pack_list(p, 'player')) y)) r -- dev: 이 칸이 생기기 전에 묶은 것
    on conflict (uid) do update set lv = excluded.lv, sold = excluded.sold, caught = excluded.caught, sold0 = excluded.sold0, caught0 = excluded.caught0, day = excluded.day, days = excluded.days, cheat = excluded.cheat;
  insert into public.game_saves as g (uid, save, rev, lv, gold, pearls, watch, at, mig) select r.uid, r.save, r.rev, r.lv, r.gold, r.pearls, r.watch, r.at, coalesce(r.mig, 0) from jsonb_populate_recordset(null::public.game_saves, public.pack_list(p, 'save')) r
    on conflict (uid) do update set save = excluded.save, rev = g.rev + 1, lv = excluded.lv, gold = excluded.gold, pearls = excluded.pearls, watch = excluded.watch, mig = excluded.mig;
  insert into public.game_saves_daily select r.* from jsonb_populate_recordset(null::public.game_saves_daily, public.pack_list(p, 'daily')) r on conflict do nothing;
  insert into public.game_pass select r.* from jsonb_populate_recordset(null::public.game_pass, public.pack_list(p, 'pass')) r on conflict do nothing;
  insert into public.rank_players select r.* from jsonb_populate_recordset(null::public.rank_players, public.pack_list(p, 'rank')) r on conflict do nothing;
  insert into public.rank_records (season, fish, uid, cm10, cm, rough, at, catch) select coalesce(r.season, 1), r.fish, r.uid, coalesce(r.cm10, round(r.cm * 10)), r.cm, r.rough, r.at, r.catch from jsonb_populate_recordset(null::public.rank_records, public.pack_list(p, 'records')) r on conflict do nothing;
  insert into public.cup_players select r.* from jsonb_populate_recordset(null::public.cup_players, public.pack_list(p, 'cup')) r on conflict do nothing;
  insert into public.cup_tries select r.* from jsonb_populate_recordset(null::public.cup_tries, public.pack_list(p, 'tries')) r on conflict do nothing;
  insert into public.coupon_uses select r.* from jsonb_populate_recordset(null::public.coupon_uses, public.pack_list(p, 'coupons')) r where exists (select 1 from public.coupons c where c.code = r.code);
  insert into public.game_visits select r.* from jsonb_populate_recordset(null::public.game_visits, public.pack_list(p, 'visits')) r on conflict do nothing;
  insert into public.game_src select r.* from jsonb_populate_recordset(null::public.game_src, public.pack_list(p, 'game_src')) r on conflict do nothing;
  insert into public.game_catches select r.* from jsonb_populate_recordset(null::public.game_catches, public.pack_list(p, 'game_catches')) r on conflict do nothing;
  insert into public.game_reserve select r.* from jsonb_populate_recordset(null::public.game_reserve, public.pack_list(p, 'game_reserve')) r on conflict do nothing;
  insert into public.game_school select r.* from jsonb_populate_recordset(null::public.game_school, public.pack_list(p, 'game_school')) r on conflict do nothing;
  insert into public.game_quarantine select r.* from jsonb_populate_recordset(null::public.game_quarantine, public.pack_list(p, 'game_quarantine')) r on conflict do nothing;
  insert into public.game_mail overriding system value select r.* from jsonb_populate_recordset(null::public.game_mail, public.pack_list(p, 'mail')) r on conflict do nothing;
  insert into public.game_mail_got select r.* from jsonb_populate_recordset(null::public.game_mail_got, public.pack_list(p, 'got')) r where exists (select 1 from public.game_mail m where m.id = r.mail) on conflict do nothing;
end $$;
-- 진행도만 지우기. 선장 번호, 비밀번호, 우편은 남음
create or replace function public.user_clear(p_uid uuid) returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  delete from public.rank_records where uid = p_uid; delete from public.rank_players where uid = p_uid; delete from public.cup_players where uid = p_uid; delete from public.cup_tries where uid = p_uid;
  delete from public.coupon_uses where uid = p_uid; delete from public.game_saves_daily where uid = p_uid; delete from public.game_visits where uid = p_uid;
  delete from public.game_src where uid = p_uid; delete from public.game_catches where uid = p_uid; delete from public.game_reserve where uid = p_uid; delete from public.game_school where uid = p_uid; delete from public.game_quarantine where uid = p_uid; delete from public.game_battles where uid = p_uid; delete from public.game_clock where uid = p_uid; delete from public.game_ops where uid = p_uid; delete from public.game_metrics where uid = p_uid;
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
  delete from public.game_src where true; delete from public.game_catches where true; delete from public.game_reserve where true; delete from public.game_school where true; delete from public.game_quarantine where true; delete from public.game_battles where true; delete from public.game_clock where true; delete from public.game_ops where true; delete from public.game_metrics where true;
  update public.game_players set lv = 1, sold = 0, caught = 0, cheat = false, day = null, days = 0, sold0 = case when public.test_on() then 0 end, caught0 = case when public.test_on() then 0 end where true;
  update public.game_saves s set rev = s.rev + 1, lv = 1, gold = 120, pearls = 0, watch = 0, mig = 3, at = clock_timestamp() - interval '1 minute',
    save = public.g_norm(public.g_c(), jsonb_strip_nulls(jsonb_build_object('era', v_era, 'level', 1, 'nickname', s.save->'nickname', 'gfx', s.save->'gfx', 'vol', s.save->'vol', 'noFlash', s.save->'noFlash'))) where true;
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
  return json_build_object('day', public.cup_day(), 'test', public.test_now(),
    'surveys', coalesce((select json_agg(json_build_object('no', v.no, 'nick', p.nick, 'round', v.round, 'tag', v.tag, 'at', v.at, 'stats', v.stats, 'answers', v.answers, 'out', p.uid is null or p.skip or p.cheat or p.dev) order by v.at desc) from public.game_surveys v left join public.game_players p on p.uid = v.uid), '[]'::json),
    'reports', coalesce((select json_agg(json_build_object('no', r.no, 'nick', p.nick, 'tag', r.tag, 'kind', r.kind, 'body', r.body, 'at', r.at) order by r.at desc) from (select * from public.game_reports x order by x.at desc limit 500) r left join public.game_players p on p.uid = r.uid), '[]'::json),
    'users', coalesce((select json_agg(json_build_object('no', p.no, 'nick', p.nick, 'lv', p.lv, 'seen', p.seen_at, 'skip', p.skip, 'cheat', p.cheat, 'dev', p.dev, 'caught', p.caught, 'sold', p.sold,
      'gold', s.gold, 'pearls', s.pearls, 'story', coalesce(m.story, 0), 'dex', coalesce(m.dex, 0), 'equip', m.equip, 'enh', coalesce(m.enh, 0), 'forge', coalesce(m.forge, false), 'cook', coalesce(m.cook, false), 'farm', coalesce(m.farm, false), 'fast', coalesce(s.save->'testMode' = 'true'::jsonb, false),
      'cup', exists (select 1 from public.cup_players c where c.uid = p.uid and c.tries > 0), 'pw', exists (select 1 from public.game_pass g where g.uid = p.uid),
      'days', coalesce((select json_agg(json_build_array(v.day, v.secs, v.lv) order by v.day) from public.game_visits v where v.uid = p.uid), '[]'::json)) order by p.seen_at desc)
    from (select * from public.game_players x order by x.seen_at desc limit 3000) p left join public.game_saves s on s.uid = p.uid left join public.game_metrics m on m.uid = p.uid), '[]'::json));
end $$;
-- 유저 한 명의 저장 데이터와 랭킹 기록 수
create or replace function public.admin_user(p_no int) returns json language plpgsql stable security definer set search_path = '' as $$
declare u uuid;
begin
  if not public.admin_ok() then return json_build_object('error', 'admin'); end if;
  select p.uid into u from public.game_players p where p.no = p_no; if not found then return json_build_object('error', 'none'); end if;
  return json_build_object('save', (select s.save from public.game_saves s where s.uid = u), 'why', (select q.why from public.game_quarantine q where q.uid = u and not q.ok), 'saved', (select s.at from public.game_saves s where s.uid = u), 'joined', (select p.joined_at from public.game_players p where p.uid = u),
    'records', (select count(*) from public.rank_records r where r.uid = u), 'mails', coalesce((select json_agg(json_build_object('title', m.title, 'reward', m.reward, 'at', g.at) order by g.at desc) from public.game_mail_got g join public.game_mail m on m.id = g.mail where g.uid = u), '[]'::json));
end $$;
-- 관리: 예전 기록을 옮길 때 확인이 필요하다고 적힌 유저 보기와 풀어 주기 (그동안 순위와 대회에서만 빠짐)
--   select p.no, p.nick, q.why, q.at from public.game_quarantine q join public.game_players p on p.uid = q.uid where not q.ok;
--   update public.game_quarantine set ok = true where uid = (select uid from public.game_players where no = 123456);
-- 접속 기록을 세기 전부터 있던 유저: 처음 온 날과 마지막으로 온 날만 채움 (한 번만)
do $do$ begin
  if not exists (select 1 from public.game_config where key = 'visits') then
    insert into public.game_visits (uid, day, lv, at) select p.uid, ((p.joined_at at time zone 'Asia/Seoul') - interval '5 hours')::date, 1, p.joined_at from public.game_players p on conflict do nothing;
    insert into public.game_visits (uid, day, lv, at) select p.uid, ((p.seen_at at time zone 'Asia/Seoul') - interval '5 hours')::date, p.lv, p.seen_at from public.game_players p on conflict do nothing;
    insert into public.game_config (key, val) values ('visits', jsonb_build_object('from', clock_timestamp()));
  end if;
end $do$;

revoke execute on function public.admin_ok(), public.test_rank(text, int), public.admin_home(), public.admin_find(text), public.admin_send(jsonb, text, text, jsonb, int), public.admin_mails(), public.admin_mail_off(bigint), public.admin_skip(int, boolean), public.admin_dev(int, boolean), public.admin_pass(int), public.admin_test(text), public.mail_items(jsonb), public.user_pack(uuid, boolean), public.pack_list(jsonb, text), public.user_unpack(jsonb), public.user_clear(uuid), public.json_count(jsonb),
  public.admin_delete(jsonb), public.admin_trash(), public.admin_restore(int), public.admin_reset(text), public.admin_unreset(), public.admin_stats(), public.admin_user(int) from public, anon, authenticated;
grant execute on function public.admin_home(), public.admin_find(text), public.admin_send(jsonb, text, text, jsonb, int), public.admin_mails(), public.admin_mail_off(bigint), public.admin_skip(int, boolean), public.admin_dev(int, boolean), public.admin_pass(int), public.admin_test(text),
  public.admin_delete(jsonb), public.admin_trash(), public.admin_restore(int), public.admin_reset(text), public.admin_unreset(), public.admin_stats(), public.admin_user(int) to authenticated;

-- 관리자 정하기: 아직 관리자가 없고 확인된 계정이 딱 하나면 그 계정이 관리자가 됨
insert into public.game_admins (uid, email) select u.id, coalesce(u.email, '') from auth.users u
  where u.email_confirmed_at is not null and not exists (select 1 from public.game_admins) and (select count(*) from auth.users x where x.email_confirmed_at is not null) = 1 on conflict do nothing;
-- 계정이 여러 개라면 아래 줄의 이메일을 바꿔서 한 번 실행
--   insert into public.game_admins (uid, email) select id, email from auth.users where email = '내이메일@example.com';

notify pgrst, 'reload schema'; -- 새 함수를 게임이 바로 부를 수 있게
select case when exists (select 1 from public.game_admins) then '설치 완료. 관리자: ' || (select string_agg(a.email, ', ') from public.game_admins a)
  when not exists (select 1 from auth.users u where u.email is not null) then '설치 완료. 관리자 계정이 아직 없습니다. 왼쪽 메뉴 Authentication > Users > Add user로 계정을 만든 뒤 이 파일을 한 번 더 실행하세요.'
  else '설치 완료. 관리자가 정해지지 않았습니다 (이메일이 확인되지 않았거나 계정이 여러 개입니다). 파일 끝의 안내를 따라 주세요.' end as "결과";
