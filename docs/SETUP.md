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
   5. Project Settings → API の「anon public」キーをコピーし、`index.html` の
      `const SUPABASE_ANON_KEY = 'YOUR_SUPABASE_ANON_KEY';` の部分に貼り付ける
      （anon キーは公開して良いキーです。`service_role` キーは絶対に貼らないでください）
4. **Q&A の中身を自社用に書き換える**
   初期の Q&A はサンプルです。人事管理ページで、自社の規程・問い合わせ先に合わせて編集してください。
5. **ギフトの写真・選択肢を整える（MAAIQ 運営）**
   ページ下の「MAAIQ運営」を開き、ギフトごとに写真・説明・リンク・動画と、6つの選択肢を編集して「変更を保存する」。
   - Supabase 未設定：そのブラウザに保存されます（再読み込みしても消えません。ほかの人には見えません）
   - Supabase 設定済み：写真は Supabase Storage、内容はデータベースに保存され、全員に同じ内容が表示されます

## 注意（本番運用の前に）
- いまはログイン機能がないため、ページを開ける人なら誰でも Q&A を編集できます。
  社外に公開する前に、Supabase Auth でログインを入れ、編集を人事だけに絞る必要があります。
- 相談窓口の電話番号は厚生労働省「まもろうよ こころ」
  （https://www.mhlw.go.jp/mamorouyokokoro/soudan/tel/index.html）で 2026 年 12 月に確認したものです。
