# MAAIQ セットアップ手順（無料で始める構成）

## 全体像

```
従業員の画面（index.html）
  └ よくある質問ページ … 人事が登録した Q&A をキーワードで検索して表示
                          （AI・有料サービスは使いません）
人事の画面（人事管理ページ）
  └ Q&A の追加・編集・削除、人事の問い合わせ先の設定
データの保存先
  ├ Supabase の anon キー未設定 … ブラウザ内に保存（試し用。その端末だけで見えます）
  └ Supabase の anon キー設定済み … Supabase のデータベースに保存（全員に同じ内容が見えます）
```

使うサービスはすべて無料枠です。
- GitHub（公開リポジトリなら Actions の自動チェックも無料）
- Supabase Free プラン（Q&A 程度のデータ量なら十分）

---

## 手順

1. **PR をマージする**
   GitHub の PR 画面で「Files changed」を確認し、問題なければ「Merge pull request」→「Confirm merge」。
2. **まずは試す（設定なしで動きます）**
   `index.html` をブラウザで開き、「人事管理」ページで Q&A を追加 →「よくある質問」ページで検索できることを確認。
   この状態では、データはそのブラウザの中だけに保存されます。
3. **全員で同じ Q&A を見られるようにする（Supabase）**
   1. Supabase ダッシュボード → SQL Editor を開く
   2. まだなら、社員・ギフト用のテーブル（Claude のプロジェクトファイル `maaiq-portal/supabase_schema.sql`）を貼り付けて Run
   3. `supabase/supabase_faq.sql`（Q&A 用）を貼り付けて Run
   4. `supabase/supabase_gift_options.sql`（ギフトの6つの選択肢・リンク・動画・写真の保存場所）を貼り付けて Run
   5. `supabase/supabase_exchange_codes.sql`（引き換えコード）を貼り付けて Run
   6. `supabase/supabase_hr_issue.sql`（人事の1名分発行・照合番号・発行記録）を貼り付けて Run
   7. `supabase/supabase_accounts_codes.sql`（人事・運営のログインと、キーをサーバー側で発行するしくみ）を貼り付けて Run
   8. `supabase/supabase_admin_revoke.sql`（運営がキーを止めるしくみ）を貼り付けて Run
   9. `supabase/supabase_lockdown.sql`（ギフト・よくある質問の編集を運営だけにする）を貼り付けて Run
   10. `supabase/supabase_shipping.sql`（お届け先の入力と、運営への申込のお知らせ）を貼り付けて Run
      → 続けて下の「ログインの準備」を行ってください
   11. Project Settings → API の「anon public」キー（または publishable キー）をコピーし、`config.js` の
      `SUPABASE_ANON_KEY: 'YOUR_SUPABASE_ANON_KEY'` の部分に貼り付ける（利用者・人事・運営の3つのサイトで共通）
      （anon キーは公開して良いキーです。`service_role` キーは絶対に貼らないでください）
4. **Q&A の中身を自社用に書き換える**
   初期の Q&A はサンプルです。人事管理ページで、自社の規程・問い合わせ先に合わせて編集してください。
5. **ギフト交換キーを発行して届ける（人事サイト `/hr/`）**
   人事の方が人事サイトにログインし、人数を入れて「発行する」→ キーごとの「メールを作成」で、いつものメールソフトが文面入りで開きます。宛先を入れて送ってください。
   - 従業員は利用者サイトの「ギフト交換」ページでキーを入力し、ギフトを1つ選んで申し込みます（1つのキーで1回だけ・有効期限あり）。
   - 人事サイトでは、キーが「未使用・使用済み・期限切れ・停止」のどれかだけが見えます（何を選んだかは見えません）。
   - 申し込むときに、従業員がお届け先（お名前・郵便番号・住所・電話番号）を入力します。お届け先は運営サイトでだけ見られ、人事には見えません。
   - 運営のスプレッドシートに「日時・会社名・人数・照合番号」を自動で残す設定は [SHEET.md](SHEET.md) を見てください。
   - Supabase を設定する前は、利用者サイトでお試し用のキー `MAAIQ-TEST-2345` を入れると、申し込みまでの流れを確認できます（保存はされません）。
6. **申込を確認してギフトを手配する（運営サイト `/admin/`）**
   運営サイトの「申込・キー一覧」で、会社・照合番号・選ばれたギフト・申込番号を確認します。まちがって送ったキーは「止める」で使えなくできます。
7. **ギフトの写真・選択肢を整える（MAAIQ 運営）**
   ページ下の「MAAIQ運営」を開き、ギフトごとに写真・説明・リンク・動画と、6つの選択肢を編集して「変更を保存する」。
   - Supabase 未設定：そのブラウザに保存されます（再読み込みしても消えません。ほかの人には見えません）
   - Supabase 設定済み：写真は Supabase Storage、内容はデータベースに保存され、全員に同じ内容が表示されます

## ログインの準備（人事サイト・運営サイト用）

サイトは3つに分かれます。

| サイト | 使う人 | ログイン | できること |
|---|---|---|---|
| 利用者サイト（今のURL） | 従業員 | なし | キーを入れてギフトを選ぶ・よくある質問 |
| 人事サイト（`/hr/`） | 各社の人事 | 会社ごと | 自社のキーの発行、未使用・使用済み・期限切れの確認（選んだギフトは見えません） |
| 運営サイト（`/admin/`） | MAAIQ 運営 | 運営だけ | 会社と人事アカウントの登録、全社のキーと申込の確認 |

キーはブラウザではなくデータベースの中で作ります。有効期限（会社ごとに日数を決める・初期値365日）があり、1回だけ使えます。
同じ場所から入力ミスが15分に10回続くと、15分間キーを受け付けません。

1. **知らない人が勝手にアカウントを作れないようにする**
   Supabase ダッシュボード → Authentication → Sign In / Providers →「Allow new users to sign up」をオフにして保存。
2. **招待メールのリンク先を人事サイトにする**
   Authentication → URL Configuration で
   - Site URL：`https://kiyuok00-dot.github.io/MAAIQ/hr/`
   - Redirect URLs に `https://kiyuok00-dot.github.io/MAAIQ/hr/` と `https://kiyuok00-dot.github.io/MAAIQ/admin/` を追加
3. **anon キーを `config.js` に貼る**
   Project Settings → API の「anon public」キーを、`config.js` の `YOUR_SUPABASE_ANON_KEY` の部分に貼り付けます（3つのサイトで共通）。
4. **運営のアカウントを作る（1回だけ）**
   Authentication → Users →「Add user」→「Create new user」で、運営のメールアドレスとパスワードを登録。
   続けて SQL Editor で `supabase_accounts_codes.sql` の一番下の `insert into public.maaiq_staff …` の行の先頭の `-- ` を消し、
   メールアドレスを書き換えて、その行だけを選んで Run。
5. **人事のアカウントを作る（会社ごと）**
   Authentication → Users →「Add user」→「Send invitation」で人事のメールアドレスに招待を送り、
   運営サイトで会社を登録して、そのメールアドレスを会社にひも付けます。
   パスワードはチャットや README に書かず、本人が招待メールから設定します（招待メールのリンクを開くと、人事サイトでパスワードを決める画面が出ます）。
   人事の方は `https://kiyuok00-dot.github.io/MAAIQ/hr/` からログインして、キーを発行します。

## ギフト・よくある質問の編集について
`supabase_lockdown.sql` を実行すると、ギフト・よくある質問・問い合わせ先の編集は、運営のアカウントでログインしている人だけができます。
運営サイト（`/admin/`）でログインしたあと、同じブラウザで利用者サイトの「MAAIQ運営」「人事管理」ページを開いて編集してください。

## 注意（本番運用の前に）
- Supabase につながっている間は、Q&A・ギフトの編集は運営のログインが必要です（`supabase_lockdown.sql`）。
  Supabase 未設定のお試し中は、ブラウザの中だけに保存されます。
- 人事の方が Q&A を編集できるようにする（会社ごとの Q&A）のは、これからの作業です。
- 相談窓口の電話番号は厚生労働省「まもろうよ こころ」
  （https://www.mhlw.go.jp/mamorouyokokoro/soudan/tel/index.html）で 2026 年 12 月に確認したものです。
