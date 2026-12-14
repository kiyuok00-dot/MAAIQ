// index.html の基本チェック（追加のライブラリ不要）
//   1. 必須の画面・要素が消えていないか
//   2. <script> の中の JavaScript に文法エラーがないか
//   3. 秘密情報（APIキー等）が書き込まれていないか
import { readFileSync } from "node:fs";
import vm from "node:vm";

const file = process.argv[2] ?? "index.html";
const html = readFileSync(file, "utf8");
const errors = [];

if (!/^\s*<!DOCTYPE html>/i.test(html)) errors.push("<!DOCTYPE html> がありません");
if (!/<html[^>]*lang="ja"/.test(html)) errors.push('<html lang="ja"> がありません');

// ファイルごとの「消えてはいけない要素」
const REQUIRED = {
  "index.html": ["page-top", "page-gift", "page-chat", "page-hr", "faqSearchInput", "faqResults", "faqCrisisBox", "faqAdminPanel", "page-admin", "giftEditorPanel", "giftModal", "codeEntryPanel", "codeAdminPanel", "hrCodeTableBody"],
  "hr/index.html": ["authView", "appView", "hrIssuePanel", "issueBtn", "hrCodeTableBody", "logoutBtn"],
  "admin/index.html": ["authView", "appView", "companyPanel", "hrAccountPanel", "adminIssuePanel", "adminCodeTableBody", "logoutBtn"],
};
const key = file.replace(/\\/g, "/").replace(/^\.\//, "");
const requiredIds = REQUIRED[key] ?? REQUIRED["index.html"];
for (const id of requiredIds) {
  if (!html.includes(`id="${id}"`)) errors.push(`必須要素 id="${id}" が見つかりません`);
}

const scriptRe = /<script(?![^>]*\bsrc=)[^>]*>([\s\S]*?)<\/script>/gi;
let m;
let n = 0;
while ((m = scriptRe.exec(html))) {
  n++;
  try {
    new vm.Script(m[1], { filename: `${file}#script${n}` });
  } catch (e) {
    errors.push(`script #${n} に文法エラー: ${e.message}`);
  }
}

const secretPatterns = [
  [/sk-ant-[A-Za-z0-9_-]{10,}/, "Anthropic APIキー"],
  [/sk-[A-Za-z0-9]{20,}/, "APIキーらしき文字列"],
  [/service_role/i, "Supabase service_role キー"],
  [/ghp_[A-Za-z0-9]{20,}/, "GitHubトークン"],
];
for (const [re, label] of secretPatterns) {
  if (re.test(html)) errors.push(`${label} がHTMLに含まれています。秘密情報はサーバー側に置いてください`);
}

// Supabase の anon キー（公開して良いキー）以外の JWT は秘密情報として扱う
for (const jwt of html.match(/eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/g) ?? []) {
  let role = "";
  try {
    role = JSON.parse(Buffer.from(jwt.split(".")[1], "base64url").toString("utf8")).role ?? "";
  } catch { /* 解読できない JWT も秘密情報扱い */ }
  if (role !== "anon") errors.push(`anon 以外の JWT（role=${role || "不明"}）がHTMLに含まれています`);
}

if (errors.length) {
  console.error(`✗ ${file} のチェックに失敗しました:`);
  for (const e of errors) console.error("  - " + e);
  process.exit(1);
}
console.log(`✓ ${file} OK（script ${n} 個の文法チェック済み）`);
