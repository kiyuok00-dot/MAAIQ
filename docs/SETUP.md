# AI 相談チャット ＆ AI 自動開発 セットアップ手順

## 全体像

```
【相談チャット】
利用者の画面 (index.html) → Supabase Edge Function (bright-function) → Claude API
                              ↑ APIキーはここだけに置く（画面には置かない）

【AI 自動開発（ソフトウェアファクトリー）】
Issue に「ai」ラベル / 「@claude」コメント
  → GitHub Actions で Claude がコードを書き、PR を作成
  → CI: HTML/JSチェック・型チェック・禁止ファイル確認・秘密情報スキャン
  → AI レビュー（PR にコメント）
  → 見た目だけの変更 → 自動承認・自動マージ
     それ以外        → 「needs-human-review」ラベル → 持ち主が確認してマージ
```

---

## 1. 相談チャット（Supabase）

1. Claude API キーを用意する（https://console.anthropic.com の API Keys）。
2. Supabase ダッシュボード → Edge Functions → Secrets に登録する。
   - `ANTHROPIC_API_KEY` = 上のキー
   - `ALLOWED_ORIGINS` = ポータルの URL（例: `https://kiyuok00-dot.github.io`）。複数はカンマ区切り。
3. 関数をデプロイする（Supabase CLI）。
   ```bash
   supabase login
   supabase functions deploy bright-function --project-ref uiqdqtawhwihbazzwqgx --no-verify-jwt
   ```
   ※ 既に同じ名前の関数がある場合は、このコードで置き換わります。
4. ポータルの「チャット相談」で話しかけて、AI が返事をすれば完了です。

### チャットの安全策
- AI は診断・服薬の助言をしません（システムプロンプトで固定）。
- 「死にたい」などの言葉が含まれると、AI の返事より先に相談窓口（よりそいホットライン等）を必ず表示します。
- 社員ID・氏名は AI に送りません。会話はサーバーに保存しません（ブラウザのタブを閉じると消えます）。
- 1 IP あたり 1 分 10 回までの回数制限があります。
- 窓口の電話番号は厚生労働省「まもろうよ こころ」の電話相談ページ（https://www.mhlw.go.jp/mamorouyokokoro/soudan/tel/index.html）で 2026 年 12 月に確認したものです。定期的に確認してください。

---

## 2. AI 自動開発（GitHub）

### 一度だけ行う設定
1. **Claude GitHub App をインストール**: https://github.com/apps/claude → このリポジトリを選択。
2. **シークレット登録**: リポジトリの Settings → Secrets and variables → Actions → New repository secret
   - `ANTHROPIC_API_KEY` = Claude API キー
3. **Actions の権限**: Settings → Actions → General
   - Workflow permissions: 「Read and write permissions」
   - 「Allow GitHub Actions to create and approve pull requests」にチェック（自動承認に必要）
4. **main ブランチの保護**: Settings → Branches → Add branch ruleset（対象: main）
   - Require a pull request before merging（Required approvals: 1）
   - Require status checks to pass → `checks` を必須にする
   - 持ち主は「Bypass list」に入れておくと、緊急時に直接マージできます
5. **ラベル作成**: Issues → Labels → `ai` を作成。

### 使い方
- Issue を作って `ai` ラベルを付ける → AI が作業して PR を出します。
- PR やIssue のコメントで `@claude ここも直して` と書くと追加で作業します。
- AI を動かせるのはリポジトリの持ち主だけです（他人の Issue・コメントでは動きません）。

### 自動マージされる範囲
| 変更内容 | 扱い |
|---|---|
| index.html の文言・HTML 構造・CSS、画像、docs/ の文書 | チェック通過で **自動マージ** |
| index.html の JavaScript、Supabase・通信・ポイント関連の行 | **人が確認** |
| Edge Function（supabase/functions/） | **人が確認** |
| `.github/`・`*.sql`・`CLAUDE.md` | **AI は変更禁止**（CI で失敗させる） |

判定ロジックは `.github/scripts/classify-risk.sh` です。

### 費用の目安
- AI が Issue を 1 件処理するたび、Claude API の利用料がかかります（変更の大きさ次第）。
- PR ごとに AI レビューも 1 回走ります。不要なら `.github/workflows/ci.yml` の `ai-review` ジョブを削除してください。
- Anthropic Console で月の利用上限（Spend limit）を設定しておくことをおすすめします。
