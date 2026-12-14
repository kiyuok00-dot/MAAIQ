#!/usr/bin/env bash
# PR の変更が「見た目だけ（低リスク）」か「人の確認が必要（高リスク）」かを判定する。
# 使い方: classify-risk.sh <base_sha> <head_sha>
# 出力:   GITHUB_OUTPUT に risk=low|high と reason=... を書く
set -euo pipefail

BASE="$1"
HEAD="$2"
OUT="${GITHUB_OUTPUT:-/dev/stdout}"

risk=low
reasons=()

mapfile -t files < <(git diff --name-only "$BASE" "$HEAD")

if [ "${#files[@]}" -eq 0 ]; then
  risk=high; reasons+=("変更ファイルがありません")
fi

for f in "${files[@]}"; do
  case "$f" in
    index.html|*.css|*.png|*.jpg|*.jpeg|*.gif|*.webp|*.svg|*.ico|docs/*.md|README.md)
      ;;
    *)
      risk=high; reasons+=("見た目以外のファイルを変更: $f")
      ;;
  esac
done

# index.html の中でも、データ・通信・ログイン・スクリプトに関わる行の変更は人が確認する
if printf '%s\n' "${files[@]}" | grep -qx 'index.html'; then
  changed_lines=$(git diff -U0 "$BASE" "$HEAD" -- index.html | grep -E '^[+-]' | grep -vE '^(\+\+\+|---)' || true)
  sensitive='supabase|SUPABASE|fetch\(|apikey|api_key|Authorization|Bearer|emp_id|activeEmpId|localStorage|sessionStorage|document\.cookie|<script|</script|https?://|eval\(|new Function|innerHTML|\.rpc\(|\.from\(|\.insert\(|\.update\(|\.delete\(|password|token|secret|balance_pt|points|\bon[a-z]+=|javascript:|<iframe|<form|<input'
  if printf '%s\n' "$changed_lines" | grep -qE "$sensitive"; then
    risk=high; reasons+=("index.html でデータ・通信・スクリプトに関わる行を変更")
  fi
  # <script> ブロック内の変更は、内容に関わらず人の確認に回す
  script_start=$(git show "$HEAD:index.html" | grep -n '<script>' | tail -1 | cut -d: -f1 || true)
  if [ -n "$script_start" ]; then
    if git diff -U0 "$BASE" "$HEAD" -- index.html | grep -E '^@@' | sed -E 's/^@@ -[0-9,]+ \+([0-9]+).*/\1/' | awk -v s="$script_start" '$1 >= s {found=1} END {exit !found}'; then
      risk=high; reasons+=("index.html の JavaScript 部分を変更")
    fi
  fi
fi

if [ "${#reasons[@]}" -eq 0 ]; then
  reason="見た目（HTML/CSS/画像/文書）のみの変更"
else
  reason=$(printf '%s / ' "${reasons[@]}")
  reason="${reason% / }"
fi

echo "risk=$risk" >> "$OUT"
echo "reason=$reason" >> "$OUT"
echo "判定: $risk（$reason）"
