-- MAAIQ ギフトのお届け先と、運営への「新しい申込」お知らせ
-- Supabase の SQL Editor に貼り付けて「Run」を押してください（何度実行しても壊れません）。
-- 先に supabase_admin_revoke.sql を実行しておいてください。
--
-- お届け先（氏名・住所・電話番号）は、運営だけが運営サイトで見られます。人事には見えません。
-- 運営へのお知らせ（maaiq_order_log）には、申込番号・会社名・日時だけを入れ、氏名や住所は入れません。

create table if not exists public.maaiq_shipping (
  code        text primary key references public.maaiq_codes(code) on delete cascade,
  order_no    text not null,
  name        text not null check (char_length(name) between 1 and 50),
  postal_code text not null check (postal_code ~ '^[0-9]{3}-[0-9]{4}$'),
  address     text not null check (char_length(address) between 1 and 200),
  phone       text not null check (phone ~ '^[0-9]{10,11}$'),
  created_at  timestamptz not null default now()
);
alter table public.maaiq_shipping enable row level security; -- ポリシーなし＝画面から直接は読めない

-- 運営へのお知らせ用（スプレッドシート・メールに送るのはこの表の内容だけ）
create table if not exists public.maaiq_order_log (
  id         bigint generated always as identity primary key,
  ordered_at timestamptz not null default now(),
  company    text not null default '',
  order_no   text not null
);
alter table public.maaiq_order_log enable row level security;

-- 利用者用：ギフトとお届け先を受け取って申し込む。申込番号を返す（だめなら null）
create or replace function public.maaiq_redeem_code(
  p_code text, p_gift_id text, p_option_id text, p_choice_title text,
  p_ship_name text, p_ship_postal text, p_ship_address text, p_ship_phone text)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_key     text := maaiq_client_key();
  v_order   text;
  v_code    text := upper(btrim(coalesce(p_code, '')));
  v_name    text := left(btrim(coalesce(p_ship_name, '')), 50);
  v_postal  text := regexp_replace(translate(coalesce(p_ship_postal, ''), '０１２３４５６７８９', '0123456789'), '[^0-9]', '', 'g');
  v_address text := left(btrim(coalesce(p_ship_address, '')), 200);
  v_phone   text := regexp_replace(translate(coalesce(p_ship_phone, ''), '０１２３４５６７８９', '0123456789'), '[^0-9]', '', 'g');
  v_company text;
begin
  if v_name = '' or v_address = '' or v_postal !~ '^[0-9]{7}$' or v_phone !~ '^[0-9]{10,11}$' then
    raise exception 'お届け先の入力を確認してください';
  end if;
  if maaiq_is_locked(v_key) then
    return null;
  end if;
  v_order := 'M' || to_char(now() at time zone 'Asia/Tokyo', 'YYYYMMDD') || '-' || lpad(floor(random() * 10000)::int::text, 4, '0');
  update maaiq_codes
     set used_at = now(), gift_id = left(p_gift_id, 100), option_id = left(p_option_id, 100),
         choice_title = left(p_choice_title, 200), order_no = v_order
   where code = v_code
     and used_at is null
     and revoked_at is null
     and (expires_at is null or expires_at >= now())
  returning company into v_company;
  if not found then
    perform maaiq_record_miss(v_key);
    return null;
  end if;
  insert into maaiq_shipping (code, order_no, name, postal_code, address, phone)
  values (v_code, v_order, v_name, substr(v_postal, 1, 3) || '-' || substr(v_postal, 4, 4), v_address, v_phone);
  insert into maaiq_order_log (company, order_no) values (coalesce(v_company, ''), v_order);
  return v_order;
end;
$$;

-- 運営用：申込一覧にお届け先を加える（戻り値が変わるため作り直す）
drop function if exists public.maaiq_admin_list_codes();
create function public.maaiq_admin_list_codes()
returns table (code text, ref_no text, company_name text, created_at timestamptz, expires_at timestamptz,
               used_at timestamptz, status text, gift_id text, option_id text, choice_title text, order_no text,
               ship_name text, ship_postal text, ship_address text, ship_phone text)
language plpgsql stable security definer set search_path = public as $$
begin
  perform maaiq_assert_admin();
  return query
    select k.code, k.ref_no, coalesce(c.name, k.company), k.created_at, k.expires_at, k.used_at,
           case when k.used_at is not null then 'used'
                when k.revoked_at is not null then 'revoked'
                when k.expires_at is not null and k.expires_at < now() then 'expired'
                else 'unused' end,
           k.gift_id, k.option_id, k.choice_title, k.order_no,
           s.name, s.postal_code, s.address, s.phone
      from maaiq_codes k
      left join maaiq_companies c on c.id = k.company_id
      left join maaiq_shipping s on s.code = k.code
     order by k.created_at desc, k.code;
end;
$$;

revoke execute on function public.maaiq_redeem_code(text, text, text, text, text, text, text, text) from public, anon, authenticated;
grant  execute on function public.maaiq_redeem_code(text, text, text, text, text, text, text, text) to anon, authenticated;
revoke execute on function public.maaiq_admin_list_codes() from public, anon, authenticated;
grant  execute on function public.maaiq_admin_list_codes() to authenticated;

-- お届け先なしで申し込める古い関数は使わない（新しい利用者サイトを公開したあとに消す）
drop function if exists public.maaiq_redeem_code(text, text, text, text);

-- 運営へのお知らせは、Supabase ダッシュボードの Database Webhooks で
-- maaiq_order_log の INSERT を Google Apps Script に送る設定をします（docs/SHEET.md 参照）。
