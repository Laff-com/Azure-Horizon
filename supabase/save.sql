-- Azure Horizon 서버 저장 (Supabase)
-- 사용법: Supabase 대시보드 > SQL Editor > New query 에 이 파일 내용을 모두 붙여 넣고 Run 을 누르세요.
-- 여러 번 실행해도 저장된 기록은 지워지지 않습니다. 실행하기 전까지는 게임이 예전처럼 브라우저에만 저장합니다.

-- 유저마다 가장 최근 기록 하나. rev: 저장할 때마다 1씩 오르는 번호, watch: 짧은 시간에 진주가 너무 많이 늘어난 횟수
create table if not exists public.game_saves (
  uid uuid primary key, save jsonb not null, rev int not null default 1, lv int not null default 1, gold numeric not null default 0, pearls numeric not null default 0,
  watch int not null default 0, at timestamptz not null default clock_timestamp());
-- 되돌리기용: 하루의 마지막 기록을 7일 동안 보관
create table if not exists public.game_saves_daily (uid uuid not null, day date not null, save jsonb not null, primary key (uid, day));
-- 이어하기 코드. 코드 자체는 저장하지 않고 해시만 보관
create table if not exists public.game_codes (uid uuid primary key references public.game_saves(uid) on delete cascade, hash text not null unique, at timestamptz not null default clock_timestamp());
create table if not exists public.game_code_tries (uid uuid not null, at timestamptz not null default clock_timestamp());
create index if not exists game_code_tries_who on public.game_code_tries (uid, at);

-- 표는 밖에서 읽거나 고칠 수 없고, 아래 함수로만 씀
alter table public.game_saves enable row level security;
alter table public.game_saves_daily enable row level security;
alter table public.game_codes enable row level security;
alter table public.game_code_tries enable row level security;
revoke all on public.game_saves, public.game_saves_daily, public.game_codes, public.game_code_tries from anon, authenticated;

create or replace function public.save_num(p jsonb, k text, top numeric) returns numeric
language sql immutable set search_path = '' as $$
  select case when jsonb_typeof(p->k) = 'number' then least(top, greatest(0, (p->>k)::numeric)) else 0 end;
$$;

-- 서버 기록의 정보만
create or replace function public.save_info(p_uid uuid) returns json
language sql stable security definer set search_path = '' as $$
  select coalesce((select json_build_object('rev', s.rev, 'at', s.at, 'lv', s.lv, 'gold', s.gold, 'pearls', s.pearls) from public.game_saves s where s.uid = p_uid), json_build_object('none', true));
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
  v_lv := greatest(1, public.save_num(p_save, 'level', 99))::int; v_gold := public.save_num(p_save, 'gold', 1e15); v_pearl := public.save_num(p_save, 'pearls', 1e9);

  select * into s from public.game_saves where uid = p_uid for update;
  if not found then
    insert into public.game_saves (uid, save, lv, gold, pearls) values (p_uid, p_save, v_lv, v_gold, v_pearl) on conflict (uid) do nothing;
    if found then return json_build_object('rev', 1, 'at', v_now); end if;
    select * into s from public.game_saves where uid = p_uid for update;
  end if;
  if s.rev is distinct from p_rev and not coalesce(p_force, false) then
    return json_build_object('conflict', true, 'rev', s.rev, 'at', s.at, 'lv', s.lv, 'gold', s.gold, 'pearls', s.pearls); end if;
  if s.at > v_now - interval '4 seconds' then return json_build_object('error', 'slow'); end if;

  -- 한 시간에 얻을 수 있는 진주는 200개 안팎. 크게 넘으면 막지는 않고 표시만 남김 (쿠폰으로 받은 경우도 있으므로)
  if v_pearl - s.pearls > 400 + 400 * extract(epoch from v_now - s.at) / 3600 then v_bad := 1; end if;
  if (s.at at time zone 'Asia/Seoul')::date < (v_now at time zone 'Asia/Seoul')::date then
    insert into public.game_saves_daily (uid, day, save) values (p_uid, (s.at at time zone 'Asia/Seoul')::date, s.save) on conflict (uid, day) do update set save = excluded.save;
    delete from public.game_saves_daily d where d.uid = p_uid and d.day < (v_now at time zone 'Asia/Seoul')::date - 7;
  end if;
  update public.game_saves set save = p_save, rev = s.rev + 1, lv = v_lv, gold = v_gold, pearls = v_pearl, watch = s.watch + v_bad, at = v_now where uid = p_uid;
  return json_build_object('rev', s.rev + 1, 'at', v_now);
end $$;

-- 이어하기 코드 만들기 (12자리). 새로 만들면 예전 코드는 쓸 수 없음
create or replace function public.save_code(p_uid uuid) returns json
language plpgsql volatile security definer set search_path = '' as $$
declare
  abc constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; -- 헷갈리는 I, O, 0, 1은 뺌
  a bytea := decode(replace(gen_random_uuid()::text, '-', ''), 'hex'); b bytea := decode(replace(gen_random_uuid()::text, '-', ''), 'hex'); v text := '';
begin
  if not exists (select 1 from public.game_saves where uid = p_uid) then return json_build_object('error', 'none'); end if;
  for i in 0..5 loop v := v || substr(abc, 1 + (get_byte(a, i) & 31), 1) || substr(abc, 1 + (get_byte(b, i) & 31), 1); end loop;
  insert into public.game_codes (uid, hash) values (p_uid, encode(sha256(convert_to(v, 'UTF8')), 'hex')) on conflict (uid) do update set hash = excluded.hash, at = clock_timestamp();
  return json_build_object('code', substr(v, 1, 4) || '-' || substr(v, 5, 4) || '-' || substr(v, 9, 4));
end $$;

-- 코드로 기록 찾기
create or replace function public.save_claim(p_uid uuid, p_code text) returns json
language plpgsql volatile security definer set search_path = '' as $$
declare
  v text := upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g')); s public.game_saves;
begin
  if p_uid is null then return json_build_object('error', 'none'); end if;
  -- 마구 넣어 보는 것 막기: 10분에 10번까지
  delete from public.game_code_tries where at < clock_timestamp() - interval '10 minutes';
  if (select count(*) from public.game_code_tries t where t.uid = p_uid) >= 10 then return json_build_object('error', 'slow'); end if;
  insert into public.game_code_tries (uid) values (p_uid);
  select g.* into s from public.game_codes c join public.game_saves g on g.uid = c.uid where c.hash = encode(sha256(convert_to(v, 'UTF8')), 'hex');
  if not found then return json_build_object('error', 'none'); end if;
  return json_build_object('uid', s.uid, 'rev', s.rev, 'at', s.at, 'lv', s.lv, 'gold', s.gold, 'pearls', s.pearls);
end $$;

revoke execute on function public.save_num(jsonb, text, numeric), public.save_info(uuid), public.save_get(uuid), public.save_put(uuid, int, jsonb, boolean), public.save_code(uuid), public.save_claim(uuid, text) from public, anon, authenticated;
grant execute on function public.save_info(uuid), public.save_get(uuid), public.save_put(uuid, int, jsonb, boolean), public.save_code(uuid), public.save_claim(uuid, text) to anon, authenticated;

-- 서버 시계: 양식장의 물고기가 자란 시간을 기기 시계 대신 이것으로 잼 (기기 시계를 앞으로 돌려도 자라지 않음)
create or replace function public.game_now() returns bigint language sql volatile security definer set search_path = '' as $$ select (extract(epoch from clock_timestamp()) * 1000)::bigint $$;
revoke execute on function public.game_now() from public;
grant execute on function public.game_now() to anon, authenticated;

-- 관리: 진주가 이상하게 늘어난 기록 보기
--   select uid, lv, gold, pearls, watch, at from public.game_saves where watch > 0 order by watch desc;
-- 관리: 어제 기록으로 되돌리기 (유저 번호를 바꿔서 실행)
--   update public.game_saves s set save = d.save, rev = s.rev + 1 from public.game_saves_daily d where d.uid = s.uid and s.uid = '유저번호' and d.day = current_date - 1;
