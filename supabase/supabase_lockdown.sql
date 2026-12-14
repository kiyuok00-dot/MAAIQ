-- MAAIQ 試作用の「誰でも書き込める」設定を止めて、編集を運営だけにする
-- Supabase の SQL Editor に貼り付けて「Run」を押してください（何度実行しても壊れません）。
-- 先に supabase_faq.sql・supabase_gift_options.sql・supabase_accounts_codes.sql を実行しておいてください。
--
-- 読むのは誰でもできる（利用者サイトの表示に使うため）：ギフト・よくある質問・問い合わせ先・ギフトの写真
-- 書き込めるのは運営のアカウントでログインした人だけ：上のすべて
-- 使っていない試作の表（maaiq_employees・maaiq_transactions）は、画面からは読めないようにする

-- 運営としてログインしているか（ポリシーから使う）
create or replace function public.maaiq_is_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(maaiq_my_role() = 'admin', false);
$$;
revoke execute on function public.maaiq_is_admin() from public, anon;
grant  execute on function public.maaiq_is_admin() to authenticated;

-- 表を画面から使えるようにする（だれが書き込めるかは下のポリシーで決める）
grant select on public.maaiq_gifts, public.maaiq_faqs, public.maaiq_settings to anon, authenticated;
grant insert, update, delete on public.maaiq_gifts, public.maaiq_faqs to authenticated;
grant insert, update on public.maaiq_settings to authenticated;

-- ───── ギフト ─────
drop policy if exists "allow_all_gifts"          on public.maaiq_gifts;
drop policy if exists "prototype read gifts"     on public.maaiq_gifts;
drop policy if exists "prototype write gifts"    on public.maaiq_gifts;
drop policy if exists "prototype insert gifts"   on public.maaiq_gifts;
drop policy if exists "prototype update gifts"   on public.maaiq_gifts;
drop policy if exists "prototype delete gifts"   on public.maaiq_gifts;
drop policy if exists "read gifts"               on public.maaiq_gifts;
drop policy if exists "admin insert gifts"       on public.maaiq_gifts;
drop policy if exists "admin update gifts"       on public.maaiq_gifts;
drop policy if exists "admin delete gifts"       on public.maaiq_gifts;
create policy "read gifts"         on public.maaiq_gifts for select using (true);
create policy "admin insert gifts" on public.maaiq_gifts for insert to authenticated with check (public.maaiq_is_admin());
create policy "admin update gifts" on public.maaiq_gifts for update to authenticated using (public.maaiq_is_admin()) with check (public.maaiq_is_admin());
create policy "admin delete gifts" on public.maaiq_gifts for delete to authenticated using (public.maaiq_is_admin());

-- ───── よくある質問 ─────
drop policy if exists "prototype read faqs"   on public.maaiq_faqs;
drop policy if exists "prototype insert faqs" on public.maaiq_faqs;
drop policy if exists "prototype update faqs" on public.maaiq_faqs;
drop policy if exists "prototype delete faqs" on public.maaiq_faqs;
drop policy if exists "read faqs"             on public.maaiq_faqs;
drop policy if exists "admin insert faqs"     on public.maaiq_faqs;
drop policy if exists "admin update faqs"     on public.maaiq_faqs;
drop policy if exists "admin delete faqs"     on public.maaiq_faqs;
create policy "read faqs"         on public.maaiq_faqs for select using (true);
create policy "admin insert faqs" on public.maaiq_faqs for insert to authenticated with check (public.maaiq_is_admin());
create policy "admin update faqs" on public.maaiq_faqs for update to authenticated using (public.maaiq_is_admin()) with check (public.maaiq_is_admin());
create policy "admin delete faqs" on public.maaiq_faqs for delete to authenticated using (public.maaiq_is_admin());

-- ───── 問い合わせ先・家事サービスなどの設定 ─────
drop policy if exists "prototype read settings"   on public.maaiq_settings;
drop policy if exists "prototype write settings"  on public.maaiq_settings;
drop policy if exists "prototype update settings" on public.maaiq_settings;
drop policy if exists "read settings"             on public.maaiq_settings;
drop policy if exists "admin insert settings"     on public.maaiq_settings;
drop policy if exists "admin update settings"     on public.maaiq_settings;
create policy "read settings"         on public.maaiq_settings for select using (true);
create policy "admin insert settings" on public.maaiq_settings for insert to authenticated with check (public.maaiq_is_admin());
create policy "admin update settings" on public.maaiq_settings for update to authenticated using (public.maaiq_is_admin()) with check (public.maaiq_is_admin());

-- ───── ギフトの写真（Storage） ─────
drop policy if exists "prototype read gift images"   on storage.objects;
drop policy if exists "prototype upload gift images" on storage.objects;
drop policy if exists "read gift images"             on storage.objects;
drop policy if exists "admin upload gift images"     on storage.objects;
drop policy if exists "admin update gift images"     on storage.objects;
drop policy if exists "admin delete gift images"     on storage.objects;
create policy "read gift images"         on storage.objects for select using (bucket_id = 'gift-images');
create policy "admin upload gift images" on storage.objects for insert to authenticated with check (bucket_id = 'gift-images' and public.maaiq_is_admin());
create policy "admin update gift images" on storage.objects for update to authenticated using (bucket_id = 'gift-images' and public.maaiq_is_admin()) with check (bucket_id = 'gift-images' and public.maaiq_is_admin());
create policy "admin delete gift images" on storage.objects for delete to authenticated using (bucket_id = 'gift-images' and public.maaiq_is_admin());

-- ───── 使っていない試作の表（社員名・ポイント） ─────
-- ポリシーを消すと、画面（anon キー）からは読み書きできなくなる。データは消さない。
drop policy if exists "allow_all_employees"        on public.maaiq_employees;
drop policy if exists "prototype read employees"   on public.maaiq_employees;
drop policy if exists "prototype write employees"  on public.maaiq_employees;
drop policy if exists "prototype update employees" on public.maaiq_employees;
drop policy if exists "allow_all_transactions"     on public.maaiq_transactions;
drop policy if exists "prototype read tx"          on public.maaiq_transactions;
drop policy if exists "prototype write tx"         on public.maaiq_transactions;
