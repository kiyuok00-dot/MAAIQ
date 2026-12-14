# MAAIQ 開発ルール（AI・人間 共通）

MAAIQ（マアイク）は、産休・育休や病気・メンタル不調で休職している従業員を支える福利厚生ポータルです。
利用者の健康・休職に関わる機微な情報を扱うため、以下を必ず守ってください。

## 構成
- `index.html` … ポータル本体（HTML/CSS/JavaScript が 1 ファイル）
- `supabase/functions/bright-function/` … 相談チャットの AI（Supabase Edge Function, Deno/TypeScript）
- `.github/` … 自動化の設定（AI は変更禁止）
- `*.sql` … データベースの権限設定（AI は変更禁止）

## 絶対に守ること
- APIキー・トークン・パスワードを `index.html` やリポジトリに書かない。Supabase の anon キー以外の秘密はサーバー側のシークレットに置く。
- 相談内容・氏名・社員ID・病名を `console.log` やログに出さない。外部サービスに送らない。
- 相談チャット AI は医療的な診断・服薬の助言をしない。この方針を弱める変更はしない。
- 危機対応（「死にたい」等への相談窓口の案内）を削除・弱体化しない。
- 1 つの PR では 1 つの Issue だけを扱い、変更は小さく保つ。

## デザイン
- 既存の配色（CSS 変数 `--sky` など）とフォントを使う。
- 文言はやさしい日本語で、利用者を急かさない表現にする。

## 確認方法
- `node .github/scripts/check-html.mjs index.html` が成功すること。
- Edge Function を変えたら `deno check supabase/functions/bright-function/index.ts` が成功すること。

## PR
- 本文に「何を変えたか」「確認方法」「Closes #Issue番号」を日本語で書く。
- 見た目だけの変更（HTML の文言・CSS・画像）は自動マージされる。データ・通信・JavaScript・Edge Function の変更は持ち主の確認が必要。
