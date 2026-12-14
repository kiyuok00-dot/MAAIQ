-- MAAIQ 引き換えコード（1つのコードでギフトを1つだけ選べる）
-- Supabase の SQL Editor に貼り付けて「Run」を押してください（1回だけ）。
-- 先に supabase_gift_options.sql を実行しておいてください。

-- ギフトのポイントは使わなくなったため、0 でも登録できるようにする
alter table public.maaiq_gifts drop constraint if exists maaiq_gifts_points_check;
alter table public.maaiq_gifts alter column points set default 0;
drop policy if exists "prototype insert gifts" on public.maaiq_gifts;

create table if not exists public.maaiq_codes (
  code          text primary key,
  memo          text not null default '',
  created_at    timestamptz not null default now(),
  used_at       timestamptz,
  gift_id       text,
  option_id     text,
  choice_title  text,
  order_no      text
);

-- コード表は画面から直接読み書きできないようにする（ポリシーを作らない）。
-- 下の関数からだけ操作できる。
alter table public.maaiq_codes enable row level security;

-- 従業員用：コードの状態を確認（unused / used / not_found のどれかだけを返す）
create or replace function public.maaiq_check_code(p_code text)
returns text language sql security definer set search_path = public as $$
  select coalesce(
    (select case when used_at is null then 'unused' else 'used' end from maaiq_codes where code = p_code),
    'not_found');
$$;

-- 従業員用：ギフトを1つ選んで申し込む。未使用のコードだけを使用済みにし、申込番号を返す
create or replace function public.maaiq_redeem_code(p_code text, p_gift_id text, p_option_id text, p_choice_title text)
returns text language plpgsql security definer set search_path = public as $$
declare v_order text;
begin
  v_order := 'M' || to_char(now() at time zone 'Asia/Tokyo', 'YYYYMMDD') || '-' || lpad(floor(random() * 10000)::int::text, 4, '0');
  update maaiq_codes
     set used_at = now(), gift_id = p_gift_id, option_id = p_option_id,
         choice_title = left(p_choice_title, 200), order_no = v_order
   where code = p_code and used_at is null;
  if not found then
    return null;
  end if;
  return v_order;
end;
$$;

-- 以下は運営・人事用。
-- 注意：ログイン機能がまだないため、試作の間は誰でも呼び出せます。
-- 本番運用の前に Supabase Auth でログインを入れ、運営・人事だけが使えるように絞ってください。

-- 運営用：コードをまとめて登録
create or replace function public.maaiq_add_codes(p_codes text[], p_memo text)
returns void language sql security definer set search_path = public as $$
  insert into maaiq_codes (code, memo) select unnest(p_codes), left(coalesce(p_memo, ''), 200)
  on conflict (code) do nothing;
$$;

-- 運営用：申込一覧（選ばれたギフトを含む）
create or replace function public.maaiq_list_codes()
returns setof public.maaiq_codes language sql security definer set search_path = public as $$
  select * from maaiq_codes order by created_at desc, code;
$$;

-- 人事用：利用状況（どのギフトを選んだかは返さない）
create or replace function public.maaiq_list_code_status()
returns table (code text, memo text, created_at timestamptz, used_at timestamptz)
language sql security definer set search_path = public as $$
  select code, memo, created_at, used_at from maaiq_codes order by created_at desc, code;
$$;

grant execute on function public.maaiq_check_code(text) to anon, authenticated;
grant execute on function public.maaiq_redeem_code(text, text, text, text) to anon, authenticated;
grant execute on function public.maaiq_add_codes(text[], text) to anon, authenticated;
grant execute on function public.maaiq_list_codes() to anon, authenticated;
grant execute on function public.maaiq_list_code_status() to anon, authenticated;
