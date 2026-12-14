-- MAAIQ 運営がキーを止める（まちがって送ったとき・なくしたとき用）
-- Supabase の SQL Editor に貼り付けて「Run」を押してください（1回だけ。何度実行しても壊れません）。
-- 先に supabase_accounts_codes.sql を実行しておいてください。

alter table public.maaiq_codes add column if not exists revoked_at timestamptz;

-- 運営用：未使用のキーを止める（使用済みのキーは止めない）。止めたら true
create or replace function public.maaiq_admin_revoke_code(p_code text)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  perform maaiq_assert_admin();
  update maaiq_codes set revoked_at = now()
   where code = upper(btrim(coalesce(p_code, ''))) and used_at is null and revoked_at is null;
  return found;
end;
$$;

-- 利用者用：止めたキーは 'revoked' を返す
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
  if v_row.revoked_at is not null then
    return 'revoked';
  end if;
  if v_row.expires_at is not null and v_row.expires_at < now() then
    return 'expired';
  end if;
  return 'unused';
end;
$$;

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
     and revoked_at is null
     and (expires_at is null or expires_at >= now());
  if not found then
    perform maaiq_record_miss(v_key);
    return null;
  end if;
  return v_order;
end;
$$;

-- 人事用：状態に「revoked（停止）」を加える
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
                when c.revoked_at is not null then 'revoked'
                when c.expires_at is not null and c.expires_at < now() then 'expired'
                else 'unused' end
      from maaiq_codes c
     where c.company_id = v_company
     order by c.created_at desc, c.ref_no;
end;
$$;

-- 運営用：申込一覧に「状態」を加える（戻り値が変わるため作り直す）
drop function if exists public.maaiq_admin_list_codes();
create function public.maaiq_admin_list_codes()
returns table (code text, ref_no text, company_name text, created_at timestamptz, expires_at timestamptz,
               used_at timestamptz, status text, gift_id text, option_id text, choice_title text, order_no text)
language plpgsql stable security definer set search_path = public as $$
begin
  perform maaiq_assert_admin();
  return query
    select k.code, k.ref_no, coalesce(c.name, k.company), k.created_at, k.expires_at, k.used_at,
           case when k.used_at is not null then 'used'
                when k.revoked_at is not null then 'revoked'
                when k.expires_at is not null and k.expires_at < now() then 'expired'
                else 'unused' end,
           k.gift_id, k.option_id, k.choice_title, k.order_no
      from maaiq_codes k left join maaiq_companies c on c.id = k.company_id
     order by k.created_at desc, k.code;
end;
$$;

-- 会社一覧の「未使用」に止めたキーを数えない
create or replace function public.maaiq_admin_list_companies()
returns table (id uuid, name text, valid_days integer, created_at timestamptz, unused_count bigint, used_count bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  perform maaiq_assert_admin();
  return query
    select c.id, c.name, c.valid_days, c.created_at,
           count(k.code) filter (where k.used_at is null and k.revoked_at is null and (k.expires_at is null or k.expires_at >= now())),
           count(k.code) filter (where k.used_at is not null)
      from maaiq_companies c left join maaiq_codes k on k.company_id = c.id
     group by c.id
     order by c.created_at;
end;
$$;

revoke execute on function public.maaiq_admin_revoke_code(text) from public, anon, authenticated;
revoke execute on function public.maaiq_admin_list_codes()      from public, anon, authenticated;
grant  execute on function public.maaiq_admin_revoke_code(text) to authenticated;
grant  execute on function public.maaiq_admin_list_codes()      to authenticated;
