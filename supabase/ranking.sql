-- Azure Horizon 온라인 랭킹 (Supabase)
-- 사용법: Supabase 대시보드 > SQL Editor > New query 에 이 파일 내용을 모두 붙여 넣고 Run 을 누르세요.
-- 여러 번 실행해도 기존 기록은 지워지지 않습니다. 물고기 크기 범위를 바꿨다면 다시 실행하세요.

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

-- 칭호 바꾸기. 기록을 한 번이라도 올린 유저만 순위표에 보이므로 없는 유저는 넘어감
create or replace function public.title_set(p_uid uuid, p_title text) returns json language plpgsql volatile security definer set search_path = '' as $$
begin
  update public.rank_players set title = case when p_title ~ '^[a-z0-9]{0,12}$' then p_title else '' end where uid = p_uid; return json_build_object('ok', found);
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
