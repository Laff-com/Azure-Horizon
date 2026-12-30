-- Azure Horizon 쿠폰 (Supabase)
-- 이 파일에는 구조만 있습니다. 깃허브는 누구나 볼 수 있으니 실제 쿠폰 코드는 여기에 적지 마세요.
-- 사용법: Supabase 대시보드 > SQL Editor > New query 에 모두 붙여 넣고 Run. 여러 번 실행해도 안전합니다.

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
  if p_uid is null then return json_build_object('error', 'none'); end if;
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
