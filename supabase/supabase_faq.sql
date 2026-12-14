-- MAAIQ よくある質問（Q&A）用テーブル
-- Supabase の SQL Editor に貼り付けて「Run」を押してください（1回だけ）。

create table if not exists public.maaiq_faqs (
  id          text primary key,
  category    text not null,
  question    text not null,
  answer      text not null,
  keywords    text not null default '',
  sort_order  integer not null default 0,
  created_at  timestamptz not null default now()
);

-- 人事の問い合わせ先などの設定
create table if not exists public.maaiq_settings (
  key    text primary key,
  value  text not null
);

-- 行レベルセキュリティ
-- 注意：ポータルにまだログイン機能がないため、下のポリシーは試作用です。
-- 「anon キーを持つ人なら誰でも Q&A を編集できる」状態なので、本番運用前に
-- Supabase Auth でログインを入れ、編集（insert/update/delete）は人事だけに絞ってください。
alter table public.maaiq_faqs     enable row level security;
alter table public.maaiq_settings enable row level security;

create policy "prototype read faqs"       on public.maaiq_faqs     for select using (true);
create policy "prototype insert faqs"     on public.maaiq_faqs     for insert with check (true);
create policy "prototype update faqs"     on public.maaiq_faqs     for update using (true);
create policy "prototype delete faqs"     on public.maaiq_faqs     for delete using (true);
create policy "prototype read settings"   on public.maaiq_settings for select using (true);
create policy "prototype write settings"  on public.maaiq_settings for insert with check (true);
create policy "prototype update settings" on public.maaiq_settings for update using (true);
