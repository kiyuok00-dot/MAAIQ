-- MAAIQ ギフトの選択肢（6つ）・リンク・動画・写真保存用
-- Supabase の SQL Editor に貼り付けて「Run」を押してください（1回だけ）。
-- 先に社員・ギフト用のテーブル（maaiq_gifts）を作成しておく必要があります。

alter table public.maaiq_gifts add column if not exists link_url  text  not null default '';
alter table public.maaiq_gifts add column if not exists video_url text  not null default '';
alter table public.maaiq_gifts add column if not exists options   jsonb not null default '[]'::jsonb;

-- 運営ページからギフトを編集・削除できるようにする（試作用：ログイン導入時に運営だけに絞ること）
drop policy if exists "prototype update gifts" on public.maaiq_gifts;
drop policy if exists "prototype delete gifts" on public.maaiq_gifts;
create policy "prototype update gifts" on public.maaiq_gifts for update using (true);
create policy "prototype delete gifts" on public.maaiq_gifts for delete using (true);

-- 写真の保存場所（Supabase Storage・無料枠 1GB）
insert into storage.buckets (id, name, public)
values ('gift-images', 'gift-images', true)
on conflict (id) do nothing;

drop policy if exists "prototype read gift images"   on storage.objects;
drop policy if exists "prototype upload gift images" on storage.objects;
create policy "prototype read gift images"   on storage.objects for select using (bucket_id = 'gift-images');
create policy "prototype upload gift images" on storage.objects for insert with check (bucket_id = 'gift-images');
