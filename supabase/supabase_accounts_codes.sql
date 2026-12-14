-- MAAIQ ログイン（人事・運営）と、ギフト交換キーの発行をサーバー側で行うしくみ
-- Supabase の SQL Editor に貼り付けて「Run」を押してください（1回だけ。何度実行しても壊れません）。
-- 先に supabase_exchange_codes.sql と supabase_hr_issue.sql を実行しておいてください。
--
-- 役割
--   利用者（ログインなし）… キーの確認と、ギフトの申し込みだけ
--   人事（会社ごとにログイン）… 自社のキーの発行と「未使用・使用済み・期限切れ」の確認だけ
--                               （どのギフトを選んだかは見えません）
--   運営（MAAIQ だけがログイン）… 全社の会社・人事アカウント・キー・申込を管理
--
-- キーは画面（ブラウザ）ではなく、この下の関数の中で作ります。
-- 有効期限つき・1回だけ使える・入力ミスが続くと 15 分間止まる、の3つを守ります。

-- ───────── 会社と、ログインできる人 ─────────

create table if not exists public.maaiq_companies (
  id          uuid primary key default gen_random_uuid(),
  name        text not null unique check (char_length(btrim(name)) between 1 and 100),
  valid_days  integer not null default 365 check (valid_days between 1 and 1095), -- 発行したキーの有効日数
  created_at  timestamptz not null default now()
);

-- user_id は Supabase の Authentication に登録された人。role が admin なら運営、hr なら人事
create table if not exists public.maaiq_staff (
  user_id     uuid primary key references auth.users(id) on delete cascade,
  role        text not null check (role in ('admin', 'hr')),
  company_id  uuid references public.maaiq_companies(id) on delete cascade,
  created_at  timestamptz not null default now(),
  check ((role = 'hr' and company_id is not null) or (role = 'admin' and company_id is null))
);

-- どちらも画面から直接は読めない（ポリシーを作らない）。下の関数からだけ使う
alter table public.maaiq_companies enable row level security;
alter table public.maaiq_staff     enable row level security;

-- ───────── キーに会社・有効期限を持たせる ─────────

alter table public.maaiq_codes add column if not exists company_id uuid references public.maaiq_companies(id);
alter table public.maaiq_codes add column if not exists expires_at timestamptz; -- 空欄＝これまでに作った試作のキー（期限なし）
alter table public.maaiq_codes add column if not exists issued_by  uuid;
create index if not exists maaiq_codes_company_idx on public.maaiq_codes (company_id, created_at desc);

-- 入力ミスの記録（どのキーを試したかは残さない。15分より古いものは自動で消す）
create table if not exists public.maaiq_code_attempts (
  id          bigint generated always as identity primary key,
  client_key  text not null,
  tried_at    timestamptz not null default now()
);
create index if not exists maaiq_code_attempts_idx on public.maaiq_code_attempts (client_key, tried_at);
alter table public.maaiq_code_attempts enable row level security;

-- ───────── 内部で使う小さな関数 ─────────

-- ログイン中の人の役割（admin / hr / null）
create or replace function public.maaiq_my_role()
returns text language sql stable security definer set search_path = public as $$
  select role from maaiq_staff where user_id = auth.uid();
$$;

create or replace function public.maaiq_my_company()
returns uuid language sql stable security definer set search_path = public as $$
  select company_id from maaiq_staff where user_id = auth.uid() and role = 'hr';
$$;

-- 推測されにくいキーを作る（MAAIQ-XXXX-XXXX。見まちがえやすい 0 O 1 I L は使わない）
create or replace function public.maaiq_new_code()
returns text language plpgsql volatile set search_path = public as $$
declare
  v_chars constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  v_bytes bytea;
  v_out   text := '';
  v_b     integer;
  v_i     integer := 0;
begin
  -- 偏りが出ないよう 248 以上のバイトは捨てる（31 × 8 = 248）
  while char_length(v_out) < 8 loop
    if v_i % 16 = 0 then
      v_bytes := uuid_send(gen_random_uuid()) || uuid_send(gen_random_uuid());
      v_i := 0;
    end if;
    v_b := get_byte(v_bytes, v_i);
    v_i := v_i + 1;
    if v_b < 248 then
      v_out := v_out || substr(v_chars, (v_b % 31) + 1, 1);
    end if;
  end loop;
  return 'MAAIQ-' || substr(v_out, 1, 4) || '-' || substr(v_out, 5, 4);
end;
$$;

-- 利用者を区別するための値（IP アドレス。保存するのはミスの回数を数える 15 分間だけ）
create or replace function public.maaiq_client_key()
returns text language plpgsql stable set search_path = public as $$
declare v_headers json;
begin
  begin
    v_headers := current_setting('request.headers', true)::json;
  exception when others then
    v_headers := null;
  end;
  return coalesce(
    nullif(btrim(split_part(coalesce(v_headers->>'x-forwarded-for', ''), ',', 1)), ''),
    nullif(v_headers->>'cf-connecting-ip', ''),
    'unknown');
end;
$$;

-- 直近 15 分の入力ミスが 10 回以上なら true
create or replace function public.maaiq_is_locked(p_key text)
returns boolean language sql stable security definer set search_path = public as $$
  select count(*) >= 10 from maaiq_code_attempts
   where client_key = p_key and tried_at > now() - interval '15 minutes';
$$;

create or replace function public.maaiq_record_miss(p_key text)
returns void language sql security definer set search_path = public as $$
  delete from maaiq_code_attempts where tried_at < now() - interval '15 minutes';
  insert into maaiq_code_attempts (client_key) values (p_key);
$$;

-- キーを n 件作って登録し、照合番号を付けて返す（人事・運営の発行から呼ぶ）
create or replace function public.maaiq_issue_for_company(p_company_id uuid, p_count integer)
returns table (code text, ref_no text, expires_at timestamptz)
language plpgsql security definer set search_path = public as $$
declare
  v_company maaiq_companies%rowtype;
  v_day     text := to_char(now() at time zone 'Asia/Tokyo', 'YYYYMMDD');
  v_start   integer;
  v_code    text;
  v_ref     text;
  v_exp     timestamptz;
  v_i       integer;
begin
  if p_count is null or p_count < 1 or p_count > 100 then
    raise exception '発行できるのは 1〜100 件です';
  end if;
  select * into v_company from maaiq_companies where id = p_company_id;
  if not found then
    raise exception '会社が見つかりません';
  end if;
  v_exp := now() + make_interval(days => v_company.valid_days);

  -- 同じ日の照合番号が重ならないよう、日付ごとに順番待ちにする
  perform pg_advisory_xact_lock(hashtext('maaiq_ref_' || v_day));
  select count(*) into v_start from maaiq_codes c where c.ref_no like 'R-' || v_day || '-%';

  for v_i in 1..p_count loop
    v_ref := 'R-' || v_day || '-' || lpad((v_start + v_i)::text, 4, '0');
    loop
      v_code := maaiq_new_code();
      begin
        insert into maaiq_codes (code, memo, company, company_id, ref_no, expires_at, issued_by)
        values (v_code, v_company.name, v_company.name, v_company.id, v_ref, v_exp, auth.uid());
        exit;
      exception when unique_violation then
        -- まれにキーが重なったら作り直す
      end;
    end loop;
    code := v_code; ref_no := v_ref; expires_at := v_exp;
    return next;
  end loop;

  -- スプレッドシート用の記録（会社名・人数・最初の照合番号だけ。キー本体は入れない）
  insert into maaiq_issue_log (company, count, ref_no)
  values (v_company.name, p_count, 'R-' || v_day || '-' || lpad((v_start + 1)::text, 4, '0'));
end;
$$;

-- ───────── 利用者用（ログインなし） ─────────

-- キーの状態：unused / used / expired / not_found / locked（入力ミスが続いて一時停止中）
create or replace function public.maaiq_check_code(p_code text)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_key  text := maaiq_client_key();
  v_row  maaiq_codes%rowtype;
begin
  if maaiq_is_locked(v_key) then
    return 'locked';
  end if;
  select * into v_row from maaiq_codes where code = upper(btrim(coalesce(p_code, '')));
  if not found then
    perform maaiq_record_miss(v_key);
    return 'not_found';
  end if;
  if v_row.used_at is not null then
    return 'used';
  end if;
  if v_row.expires_at is not null and v_row.expires_at < now() then
    return 'expired';
  end if;
  return 'unused';
end;
$$;

-- ギフトを1つ選んで申し込む。使える状態のキーだけを使用済みにし、申込番号を返す（だめなら null）
create or replace function public.maaiq_redeem_code(p_code text, p_gift_id text, p_option_id text, p_choice_title text)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_key   text := maaiq_client_key();
  v_order text;
begin
  if maaiq_is_locked(v_key) then
    return null;
  end if;
  v_order := 'M' || to_char(now() at time zone 'Asia/Tokyo', 'YYYYMMDD') || '-' || lpad(floor(random() * 10000)::int::text, 4, '0');
  update maaiq_codes
     set used_at = now(), gift_id = left(p_gift_id, 100), option_id = left(p_option_id, 100),
         choice_title = left(p_choice_title, 200), order_no = v_order
   where code = upper(btrim(coalesce(p_code, '')))
     and used_at is null
     and (expires_at is null or expires_at >= now());
  if not found then
    perform maaiq_record_miss(v_key);
    return null;
  end if;
  return v_order;
end;
$$;

-- ───────── ログインした人が「自分は誰か」を知る ─────────

create or replace function public.maaiq_whoami()
returns table (role text, company_id uuid, company_name text)
language sql stable security definer set search_path = public as $$
  select s.role, s.company_id, c.name
    from maaiq_staff s left join maaiq_companies c on c.id = s.company_id
   where s.user_id = auth.uid();
$$;

-- ───────── 人事用（自社の分だけ） ─────────

create or replace function public.maaiq_hr_issue_codes(p_count integer default 1)
returns table (code text, ref_no text, expires_at timestamptz)
language plpgsql security definer set search_path = public as $$
declare v_company uuid := maaiq_my_company();
begin
  if v_company is null then
    raise exception '人事としてログインしてください';
  end if;
  return query select * from maaiq_issue_for_company(v_company, p_count);
end;
$$;

-- 状態だけを返す（どのギフトを選んだか・申込番号は返さない）
create or replace function public.maaiq_hr_list_codes()
returns table (code text, ref_no text, created_at timestamptz, expires_at timestamptz, status text)
language plpgsql stable security definer set search_path = public as $$
declare v_company uuid := maaiq_my_company();
begin
  if v_company is null then
    raise exception '人事としてログインしてください';
  end if;
  return query
    select c.code, c.ref_no, c.created_at, c.expires_at,
           case when c.used_at is not null then 'used'
                when c.expires_at is not null and c.expires_at < now() then 'expired'
                else 'unused' end
      from maaiq_codes c
     where c.company_id = v_company
     order by c.created_at desc, c.ref_no;
end;
$$;

-- ───────── 運営用（全社） ─────────

create or replace function public.maaiq_assert_admin()
returns void language plpgsql stable security definer set search_path = public as $$
begin
  if coalesce(maaiq_my_role(), '') <> 'admin' then
    raise exception '運営としてログインしてください';
  end if;
end;
$$;

create or replace function public.maaiq_admin_list_companies()
returns table (id uuid, name text, valid_days integer, created_at timestamptz, unused_count bigint, used_count bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  perform maaiq_assert_admin();
  return query
    select c.id, c.name, c.valid_days, c.created_at,
           count(k.code) filter (where k.used_at is null and (k.expires_at is null or k.expires_at >= now())),
           count(k.code) filter (where k.used_at is not null)
      from maaiq_companies c left join maaiq_codes k on k.company_id = c.id
     group by c.id
     order by c.created_at;
end;
$$;

-- 会社の追加・変更（p_id が空なら追加）
create or replace function public.maaiq_admin_save_company(p_id uuid, p_name text, p_valid_days integer default 365)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  perform maaiq_assert_admin();
  if p_id is null then
    insert into maaiq_companies (name, valid_days) values (btrim(p_name), coalesce(p_valid_days, 365))
    returning id into v_id;
  else
    update maaiq_companies set name = btrim(p_name), valid_days = coalesce(p_valid_days, valid_days)
     where id = p_id returning id into v_id;
  end if;
  return v_id;
end;
$$;

-- 人事アカウントを会社にひも付ける。
-- 先に Supabase ダッシュボードの Authentication → Users →「Invite user」でその人を招待しておく。
create or replace function public.maaiq_admin_set_hr(p_email text, p_company_id uuid)
returns void language plpgsql security definer set search_path = public, auth as $$
declare v_user uuid;
begin
  perform maaiq_assert_admin();
  select id into v_user from auth.users where lower(email) = lower(btrim(p_email));
  if v_user is null then
    raise exception 'このメールアドレスはまだ招待されていません';
  end if;
  if exists (select 1 from maaiq_staff where user_id = v_user and role = 'admin') then
    raise exception '運営のアカウントは人事にできません';
  end if;
  insert into maaiq_staff (user_id, role, company_id) values (v_user, 'hr', p_company_id)
  on conflict (user_id) do update set company_id = excluded.company_id;
end;
$$;

create or replace function public.maaiq_admin_remove_hr(p_email text)
returns void language plpgsql security definer set search_path = public, auth as $$
begin
  perform maaiq_assert_admin();
  delete from maaiq_staff s using auth.users u
   where s.user_id = u.id and lower(u.email) = lower(btrim(p_email)) and s.role = 'hr';
end;
$$;

create or replace function public.maaiq_admin_list_hr()
returns table (email text, company_id uuid, company_name text, last_sign_in_at timestamptz)
language plpgsql stable security definer set search_path = public, auth as $$
begin
  perform maaiq_assert_admin();
  return query
    select u.email::text, s.company_id, c.name, u.last_sign_in_at
      from maaiq_staff s
      join auth.users u on u.id = s.user_id
      join maaiq_companies c on c.id = s.company_id
     where s.role = 'hr'
     order by c.name, u.email;
end;
$$;

create or replace function public.maaiq_admin_issue_codes(p_company_id uuid, p_count integer)
returns table (code text, ref_no text, expires_at timestamptz)
language plpgsql security definer set search_path = public as $$
begin
  perform maaiq_assert_admin();
  return query select * from maaiq_issue_for_company(p_company_id, p_count);
end;
$$;

-- 申込一覧（選ばれたギフトを含む。運営だけ）
create or replace function public.maaiq_admin_list_codes()
returns table (code text, ref_no text, company_name text, created_at timestamptz, expires_at timestamptz,
               used_at timestamptz, gift_id text, option_id text, choice_title text, order_no text)
language plpgsql stable security definer set search_path = public as $$
begin
  perform maaiq_assert_admin();
  return query
    select k.code, k.ref_no, coalesce(c.name, k.company), k.created_at, k.expires_at,
           k.used_at, k.gift_id, k.option_id, k.choice_title, k.order_no
      from maaiq_codes k left join maaiq_companies c on c.id = k.company_id
     order by k.created_at desc, k.code;
end;
$$;

-- ───────── 試作のときの「誰でも呼べる」関数を止める ─────────

drop function if exists public.maaiq_add_codes(text[], text);
drop function if exists public.maaiq_list_codes();
drop function if exists public.maaiq_list_code_status();
drop function if exists public.maaiq_hr_issue_code(text, text);

-- ───────── 呼び出せる人を決める ─────────
-- Supabase では関数は最初「誰でも呼べる」ので、いったん全部止めてから必要な分だけ許可する

revoke execute on function public.maaiq_my_role()                                   from public, anon, authenticated;
revoke execute on function public.maaiq_my_company()                                from public, anon, authenticated;
revoke execute on function public.maaiq_new_code()                                  from public, anon, authenticated;
revoke execute on function public.maaiq_client_key()                                from public, anon, authenticated;
revoke execute on function public.maaiq_is_locked(text)                             from public, anon, authenticated;
revoke execute on function public.maaiq_record_miss(text)                           from public, anon, authenticated;
revoke execute on function public.maaiq_issue_for_company(uuid, integer)            from public, anon, authenticated;
revoke execute on function public.maaiq_assert_admin()                              from public, anon, authenticated;
revoke execute on function public.maaiq_check_code(text)                            from public, anon, authenticated;
revoke execute on function public.maaiq_redeem_code(text, text, text, text)         from public, anon, authenticated;
revoke execute on function public.maaiq_whoami()                                    from public, anon, authenticated;
revoke execute on function public.maaiq_hr_issue_codes(integer)                     from public, anon, authenticated;
revoke execute on function public.maaiq_hr_list_codes()                             from public, anon, authenticated;
revoke execute on function public.maaiq_admin_list_companies()                      from public, anon, authenticated;
revoke execute on function public.maaiq_admin_save_company(uuid, text, integer)     from public, anon, authenticated;
revoke execute on function public.maaiq_admin_set_hr(text, uuid)                    from public, anon, authenticated;
revoke execute on function public.maaiq_admin_remove_hr(text)                       from public, anon, authenticated;
revoke execute on function public.maaiq_admin_list_hr()                             from public, anon, authenticated;
revoke execute on function public.maaiq_admin_issue_codes(uuid, integer)            from public, anon, authenticated;
revoke execute on function public.maaiq_admin_list_codes()                          from public, anon, authenticated;

-- 利用者（ログインなし）
grant execute on function public.maaiq_check_code(text)                    to anon, authenticated;
grant execute on function public.maaiq_redeem_code(text, text, text, text) to anon, authenticated;
-- ログインした人（中で「人事か・運営か」を確かめる）
grant execute on function public.maaiq_whoami()                                to authenticated;
grant execute on function public.maaiq_hr_issue_codes(integer)                 to authenticated;
grant execute on function public.maaiq_hr_list_codes()                         to authenticated;
grant execute on function public.maaiq_admin_list_companies()                  to authenticated;
grant execute on function public.maaiq_admin_save_company(uuid, text, integer) to authenticated;
grant execute on function public.maaiq_admin_set_hr(text, uuid)                to authenticated;
grant execute on function public.maaiq_admin_remove_hr(text)                   to authenticated;
grant execute on function public.maaiq_admin_list_hr()                         to authenticated;
grant execute on function public.maaiq_admin_issue_codes(uuid, integer)        to authenticated;
grant execute on function public.maaiq_admin_list_codes()                      to authenticated;

-- ───────── 最初の運営アカウント（1回だけ・別に実行） ─────────
-- 1. Supabase ダッシュボード → Authentication → Users →「Add user」で運営のメールアドレスとパスワードを登録
-- 2. 下の行の先頭の「-- 」を消し、メールアドレスを書き換えて、その行だけを選んで Run
-- insert into public.maaiq_staff (user_id, role) select id, 'admin' from auth.users where email = 'ここに運営のメールアドレス' on conflict (user_id) do update set role = 'admin', company_id = null;
