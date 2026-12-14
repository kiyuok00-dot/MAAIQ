-- MAAIQ 人事による1名分のコード発行と、運営用スプレッドシートへの記録
-- Supabase の SQL Editor に貼り付けて「Run」を押してください（1回だけ）。
-- 先に supabase_exchange_codes.sql を実行しておいてください。

-- コードに「会社名」と「照合番号」を持たせる
alter table public.maaiq_codes add column if not exists company text not null default '';
alter table public.maaiq_codes add column if not exists ref_no text unique;

-- 発行記録（スプレッドシートに送るのはこの表の内容だけ）
-- 使えるコード本体・従業員の情報は入れない。
create table if not exists public.maaiq_issue_log (
  id         bigint generated always as identity primary key,
  issued_at  timestamptz not null default now(),
  company    text not null,
  count      integer not null default 1,
  ref_no     text not null unique
);
alter table public.maaiq_issue_log enable row level security; -- ポリシーなし＝画面から直接は読めない

-- 人事用：コードを1名分登録し、照合番号（R-日付-通し番号）を返す
create or replace function public.maaiq_hr_issue_code(p_code text, p_company text)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_company text := left(btrim(coalesce(p_company, '')), 100);
  v_day     text := to_char(now() at time zone 'Asia/Tokyo', 'YYYYMMDD');
  v_n       integer;
  v_ref     text;
begin
  if p_code !~ '^MAAIQ-[A-HJKMNP-Z2-9]{4}-[A-HJKMNP-Z2-9]{4}$' then
    raise exception 'invalid code format';
  end if;
  if v_company = '' then
    raise exception 'company is required';
  end if;

  -- 同じ日の通し番号が重ならないよう、日付ごとに順番待ちにする
  perform pg_advisory_xact_lock(hashtext('maaiq_ref_' || v_day));
  select count(*) + 1 into v_n from maaiq_issue_log where ref_no like 'R-' || v_day || '-%';
  v_ref := 'R-' || v_day || '-' || lpad(v_n::text, 4, '0');

  insert into maaiq_codes (code, memo, company, ref_no) values (p_code, v_company, v_company, v_ref);
  insert into maaiq_issue_log (company, count, ref_no) values (v_company, 1, v_ref);
  return v_ref;
end;
$$;

-- 一覧に照合番号・会社名を含める（戻り値が変わるため作り直す）
drop function if exists public.maaiq_list_codes();
create function public.maaiq_list_codes()
returns setof public.maaiq_codes language sql security definer set search_path = public as $$
  select * from maaiq_codes order by created_at desc, code;
$$;

drop function if exists public.maaiq_list_code_status();
create function public.maaiq_list_code_status()
returns table (code text, ref_no text, company text, memo text, created_at timestamptz, used_at timestamptz)
language sql security definer set search_path = public as $$
  select code, ref_no, company, memo, created_at, used_at from maaiq_codes order by created_at desc, code;
$$;

-- 注意：ログイン機能がまだないため、試作の間は誰でも呼び出せます。
-- 本番運用の前に Supabase Auth でログインを入れ、人事だけが使えるように絞ってください。
grant execute on function public.maaiq_hr_issue_code(text, text) to anon, authenticated;
grant execute on function public.maaiq_list_codes() to anon, authenticated;
grant execute on function public.maaiq_list_code_status() to anon, authenticated;

-- スプレッドシートへの自動記録は、Supabase ダッシュボードの Database Webhooks で
-- maaiq_issue_log の INSERT を Google Apps Script に送る設定をします（docs/SHEET.md 参照）。
