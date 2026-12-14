# 発行記録をGoogleスプレッドシートに自動で残す設定

人事・運営がキーを発行するたびに、運営のスプレッドシートへ次の1行が追加されます（まとめて発行したときは1行で、照合番号は最初の1件の番号です）。

| 発行日時 | 会社名 | 人数 | 照合番号 |
|---|---|---|---|
| 2026/12/14 10:05 | 〇〇株式会社 | 1 | R-20261214-0001 |

使えるコード本体・従業員の氏名・メールアドレスは載りません。問い合わせのときは照合番号で、運営ページの申込一覧と突き合わせます。

費用はかかりません（Supabase 無料枠の Database Webhooks と、Google Apps Script を使います）。

## 1. スプレッドシートとスクリプトを用意する（運営のGoogleアカウント）

1. Google スプレッドシートを新しく作る（名前の例：「MAAIQ 発行記録」）
2. メニューの「拡張機能 → Apps Script」を開く
3. 最初に入っている文字をすべて消し、`docs/google-apps-script/issue-log.gs` の中身を貼り付けて保存
4. 左の歯車「プロジェクトの設定」→ 一番下の「スクリプト プロパティ」→「スクリプト プロパティを追加」
   - プロパティ：`MAAIQ_TOKEN`
   - 値：推測されにくい長い文字列（パスワード管理ソフトで30文字以上を作るのがおすすめ）
   - この値はリポジトリやチャットに貼らないでください
5. 右上「デプロイ → 新しいデプロイ」→ 種類「ウェブアプリ」
   - 次のユーザーとして実行：自分
   - アクセスできるユーザー：全員
   - 「デプロイ」を押し、表示された「ウェブアプリのURL」（`https://script.google.com/macros/s/…/exec`）をコピー
   - 初回は Google の権限確認が出るので、自分のアカウントで許可します

「全員」にしても、合言葉（MAAIQ_TOKEN）が合わない送信は記録されません。

## 2. Supabase から送る設定

1. SQL Editor で `supabase/supabase_hr_issue.sql` を貼り付けて Run（まだなら）
2. Supabase ダッシュボード → Database → Webhooks →「Create a new hook」
   - Name：`maaiq_issue_to_sheet`
   - Table：`maaiq_issue_log`
   - Events：`Insert` だけにチェック
   - Type：HTTP Request／Method：POST
   - URL：手順1-5でコピーしたウェブアプリのURL
   - HTTP Parameters に `token` = 手順1-4で決めた値 を追加
3. 「Create webhook」を押す

## 3. 確かめる

人事管理ページで会社名を入れて「1名分発行」を押し、数秒後にスプレッドシートの「発行記録」シートに1行増えていれば完了です。

増えないとき：
- Supabase の Database → Webhooks で、送信結果（ステータス）を確認
- Apps Script の「実行数」でエラーが出ていないか確認
- token の値がスクリプト プロパティと完全に同じか確認

## 4. 新しい申込を運営のメールで受け取る

従業員がギフトを申し込むと、運営のメールに「新しいギフトの申込があります」と届き、同じスプレッドシートの「申込のお知らせ」シートに1行増えます。
メールに入るのは **申込日時・会社名・申込番号だけ** です。選ばれたギフトとお届け先（氏名・住所・電話番号）は、運営サイトの「申込・キー一覧」でだけ見られます。

1. Apps Script の中身を、最新の `docs/google-apps-script/issue-log.gs` に貼り替えて保存
2. 「プロジェクトの設定 → スクリプト プロパティ」に追加
   - プロパティ：`MAAIQ_NOTIFY_EMAIL`
   - 値：お知らせを受け取る運営のメールアドレス
3. 右上「デプロイ → デプロイを管理」→ 鉛筆マーク → バージョン「新バージョン」→「デプロイ」（URL は変わりません）
   - 初回はメール送信の許可を求められるので、自分のアカウントで許可します
4. Supabase の Database → Webhooks →「Create a new hook」
   - Name：`maaiq_order_to_sheet`
   - Table：`maaiq_order_log`
   - Events：`Insert` だけ
   - Type：HTTP Request／Method：POST
   - URL：発行記録と同じウェブアプリの URL
   - HTTP Parameters に `token` = 発行記録と同じ値
5. 試しにキーを1つ使って申し込み、メールが届けば完了です
