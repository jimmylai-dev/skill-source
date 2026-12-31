#!/usr/bin/env bash
# 把 <資料夾>/in.txt 同時交給 Codex 和 Gemini（agy）審稿。
# 變數後面接全形字時一定要寫成 ${VAR}，Mac 內建的 bash 3.2 會把全形字讀進變數名稱。
# 輸出：codex.md、gemini.md，以及各自的 .log。兩邊都成功才回傳 0。
set -uo pipefail

dir=$(cd "${1:?用法：review.sh <放 in.txt 的資料夾>}" && pwd) || exit 2
[ -s "$dir/in.txt" ] || { echo "找不到 $dir/in.txt，或檔案是空的" >&2; exit 2; }

GEMINI_MODEL=${GEMINI_MODEL:-gemini-4-carbon-medium}
CODEX_EFFORT=${CODEX_EFFORT:-medium}
CODEX_MODEL=${CODEX_MODEL:-}   # 空的就用 Codex 自己的預設
LIMIT=${REVIEW_TIMEOUT:-900}   # 秒

cd "$dir" || exit 2
rm -f codex.md codex.log gemini.md gemini.json gemini.log

run_codex() {
  local start=$SECONDS rc model tokens
  local args=(exec --skip-git-repo-check --ephemeral -s read-only -C "$dir" -c "model_reasoning_effort=\"$CODEX_EFFORT\"" -o codex.md)
  [ -n "$CODEX_MODEL" ] && args+=(-m "$CODEX_MODEL")
  perl -e 'alarm shift; exec @ARGV or exit 127' "$LIMIT" codex "${args[@]}" - < in.txt > codex.log 2>&1
  rc=$?
  model=$(sed -n 's/^model: *//p' codex.log | head -1)
  tokens=$(grep -A1 -i '^tokens used' codex.log | tail -1 | tr -cd '0-9')
  if [ $rc -eq 0 ] && [ -s codex.md ]; then
    echo "Codex：完成｜${model:-模型不明}（${CODEX_EFFORT}）｜${tokens:-沒有} tokens｜$((SECONDS - start)) 秒"
  else
    echo "Codex：失敗（代碼 ${rc}），看 codex.log"; return 1
  fi
}

run_gemini() {
  local start=$SECONDS rc
  perl -e 'alarm shift; exec @ARGV or exit 127' "$((LIMIT + 30))" \
    agy --model "$GEMINI_MODEL" --mode plan --sandbox \
    --print-timeout "${LIMIT}s" --output-format json -p "$(cat in.txt)" < /dev/null > gemini.json 2> gemini.log
  rc=$?
  if [ $rc -eq 0 ] && jq -e '.status == "SUCCESS" and (.response | length > 0)' gemini.json > /dev/null 2>&1; then
    jq -r '.response' gemini.json > gemini.md
    echo "Gemini：完成｜${GEMINI_MODEL}｜$(jq -r '.usage.total_tokens // "沒有"' gemini.json) tokens｜$((SECONDS - start)) 秒"
  else
    echo "Gemini：失敗（代碼 ${rc}），看 gemini.log 和 gemini.json"; return 1
  fi
}

run_codex & codex_pid=$!
run_gemini & gemini_pid=$!
status=0
wait "$codex_pid" || status=1
wait "$gemini_pid" || status=1
exit $status
