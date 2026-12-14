 #!/bin/bash
set -euo pipefail

# ============================================================
# daily-blog.sh
#
# OpenClaw Scheduler から毎朝実行される Blog 自動生成 Script
# Claude Code CLI を直接起動し、Prompt を渡して実行する
# ============================================================

# === 設定 ===
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"
LOG_DIR="${PROJECT_DIR}/logs"
DATE=$(date +%Y-%m-%d)
LOG_FILE="${LOG_DIR}/daily-blog-${DATE}.log"
LOCK_FILE="${LOG_DIR}/.daily-blog.lock"
BRANCH_NAME="blog/daily-${DATE}"
MAX_TURNS=80         # 9 ファイル生成 + git/PR まで完了するには 30 では不足 (生成だけで使い切る)
TIMEOUT_SECONDS=1800  # 30 分
LOG_RETENTION_DAYS=30

# === PATH 設定 (claude/gh/gtimeout コマンドが見つからない場合に備える) ===
# launchd/cron は PATH を最小限 (/usr/bin:/bin) で起動するため、
# claude (~/.local/bin), gh・gtimeout (/opt/homebrew/bin) を明示的に追加する
export PATH="$HOME/.claude/bin:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"

# === Log Directory 作成 ===
mkdir -p "${LOG_DIR}"

# === Log Rotation (古い Log を削除) ===
find "${LOG_DIR}" -name "daily-blog-*.log" -mtime +${LOG_RETENTION_DAYS} -delete 2>/dev/null || true

# === Lock File による排他制御 ===
if [ -f "${LOCK_FILE}" ]; then
  LOCK_PID=$(cat "${LOCK_FILE}" 2>/dev/null || echo "")
  if [ -n "${LOCK_PID}" ] && kill -0 "${LOCK_PID}" 2>/dev/null; then
    echo "ERROR: Another instance is already running (PID: ${LOCK_PID})" | tee -a "${LOG_FILE}"
    exit 1
  else
    echo "WARNING: Stale lock file found (PID: ${LOCK_PID}), removing..." | tee -a "${LOG_FILE}"
    rm -f "${LOCK_FILE}"
  fi
fi
echo $$ > "${LOCK_FILE}"

# === Slack 通知 (失敗時) ===
# Webhook URL は repo に含めず、env か ~/.config/webhani/daily-blog.env (SLACK_WEBHOOK_URL=...) から読む
SLACK_ENV_FILE="${HOME}/.config/webhani/daily-blog.env"
if [ -z "${SLACK_WEBHOOK_URL:-}" ] && [ -f "${SLACK_ENV_FILE}" ]; then
  # shellcheck disable=SC1090
  . "${SLACK_ENV_FILE}"
fi

notify_slack() {
  local message="$1"
  if [ -z "${SLACK_WEBHOOK_URL:-}" ]; then
    echo "WARNING: SLACK_WEBHOOK_URL not set. Skipping Slack notification." >> "${LOG_FILE}"
    return 0
  fi
  # JSON 文字列を python3 で安全にエスケープ。通知失敗で本処理の exit code を変えない
  local payload
  payload=$(python3 -c 'import json,sys; print(json.dumps({"text": sys.argv[1]}))' "${message}") || return 0
  curl -sS -m 15 -X POST -H 'Content-type: application/json' --data "${payload}" \
    "${SLACK_WEBHOOK_URL}" >> "${LOG_FILE}" 2>&1 || echo "WARNING: Slack notification failed." >> "${LOG_FILE}"
  echo "" >> "${LOG_FILE}"
}

# === Cleanup Trap ===
ORIGINAL_BRANCH=""
cleanup() {
  local exit_code=$?
  rm -f "${LOCK_FILE}"

  if [ ${exit_code} -ne 0 ]; then
    local reason
    reason=$(grep -E "Failed to authenticate|ERROR:" "${LOG_FILE}" 2>/dev/null | tail -1 || true)
    notify_slack ":rotating_light: daily-blog failed (${DATE}, exit ${exit_code})
${reason:-see log}
Log: ${LOG_FILE}"
  fi

  # 失敗時に master に戻す
  if [ ${exit_code} -ne 0 ] && [ -n "${ORIGINAL_BRANCH}" ]; then
    echo "Restoring branch: ${ORIGINAL_BRANCH}" >> "${LOG_FILE}" 2>&1
    git checkout "${ORIGINAL_BRANCH}" >> "${LOG_FILE}" 2>&1 || true
  fi

  exit ${exit_code}
}
trap cleanup EXIT INT TERM

echo "=== daily-blog: ${DATE} ===" | tee "${LOG_FILE}"
echo "Start: $(date)" | tee -a "${LOG_FILE}"
echo "Project: ${PROJECT_DIR}" | tee -a "${LOG_FILE}"

# === Project Directory に移動 ===
cd "${PROJECT_DIR}"

# === 現在の Branch を記録 ===
ORIGINAL_BRANCH=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "master")

# === 重複実行チェック (同日 Branch が既に存在するか) ===
if git rev-parse --verify "origin/${BRANCH_NAME}" >/dev/null 2>&1; then
  echo "Branch '${BRANCH_NAME}' already exists on remote. Skipping." | tee -a "${LOG_FILE}"
  exit 0
fi

# === master を最新に更新 ===
echo "Updating master branch..." | tee -a "${LOG_FILE}"
git fetch origin 2>&1 | tee -a "${LOG_FILE}"
git checkout master 2>&1 | tee -a "${LOG_FILE}"
git pull origin master 2>&1 | tee -a "${LOG_FILE}"

# === Claude Code CLI を非 Interactive モードで実行 (Timeout 付き) ===
echo "Starting Claude Code (max-turns: ${MAX_TURNS}, timeout: ${TIMEOUT_SECONDS}s)..." | tee -a "${LOG_FILE}"

gtimeout "${TIMEOUT_SECONDS}" \
claude -p "$(cat <<'PROMPT'
以下の作業を自動で実行してください。ユーザー確認は不要です。すべて自動で判断して進めてください。

## 作業内容

1. Web検索で今日の最新テック ニュースを取得してください。対象分野:
   - Web開発 (React, Next.js, TypeScript, Vercel, python, ruby, go, rust 等)
   - Cloud Infrastructure (AWS, Docker, Kubernetes 等)
   - AI/LLM (Claude, GPT, AI Coding Assistant 等)
   - DevOps / Developer Tooling
   - design pattern (SOLID, DRY, KISS, YAGNI 等)
   - architecture pattern (MVC, MVP, MVVM, DDD 等)
   - testing (unit test, integration test, e2e test 等)
   - CI/CD (GitHub Actions, CircleCI 等)
   - monitoring (Prometheus, Grafana 等)
   - security (OAuth, JWT 等)
   - database (MySQL, PostgreSQL 等)
   - caching (Redis, Memcached 等)
   - queuing (RabbitMQ, Kafka 等)

2. 取得したニュースから Top 3 の Topic を選定してください。
   - 最低1件は LLM/AI 関連の Topic を含めること
   - 選定基準: 実用性、webhani の事業との関連性、トレンド性、新鮮さ

3. 選定した 3 Topic について、Blog 記事を生成してください。
   - `.claude/commands/daily-blog.md` の指示に従うこと
   - 各 Topic につき ja/en/ko の 3 Locale で生成 (計9ファイル)
   - 保存先: `content/blog/{locale}/{slug}.mdx`
   - status は "published" で保存

4. 生成完了後、以下の git 操作を実行してください:
   - `master` Branch から新しい Branch を作成: `blog/daily-{YYYY-MM-DD}` (今日の日付を使用)
   - 生成された MDX ファイルをすべて `git add`
   - Commit メッセージ: "add daily blog posts: {YYYY-MM-DD}"
   - 作成した Branch に push
   - PR は作成しないこと (Script 側で作成する)

## 重要なルール

- Topic 選定でユーザー確認を求めないこと。自動で最適な 3 件を選んで進めること。
- Copyright & Originality のガイドラインを厳守すること（`.claude/commands/daily-blog.md` 参照）
- Tone & Persona のガイドラインを厳守すること（同上）
- 各 Locale の記事は直訳ではなく、自然な書き直しにすること
PROMPT
)" --max-turns "${MAX_TURNS}" \
  --allowedTools "Edit,Write,WebSearch,Bash(git*),Bash(gh*),Glob,Grep,Read,Agent" \
  2>&1 | tee -a "${LOG_FILE}"

EXIT_CODE=${PIPESTATUS[0]}

echo "" | tee -a "${LOG_FILE}"
echo "Claude Code finished: $(date)" | tee -a "${LOG_FILE}"
echo "Exit code: ${EXIT_CODE}" | tee -a "${LOG_FILE}"

if [ ${EXIT_CODE} -ne 0 ]; then
  if [ ${EXIT_CODE} -eq 124 ]; then
    echo "ERROR: Claude Code timed out after ${TIMEOUT_SECONDS}s." | tee -a "${LOG_FILE}"
  else
    echo "ERROR: Claude Code failed with exit code ${EXIT_CODE}." | tee -a "${LOG_FILE}"
  fi
  exit ${EXIT_CODE}
fi

echo "SUCCESS: Daily blog generation completed." | tee -a "${LOG_FILE}"

# === Draft PR を作成 (Claude の非対話 Session では gh pr create が承認待ちで止まるため Script 側で実行) ===
if ! git rev-parse --verify "origin/${BRANCH_NAME}" >/dev/null 2>&1 && ! git fetch origin "${BRANCH_NAME}" >> "${LOG_FILE}" 2>&1; then
  echo "ERROR: Branch ${BRANCH_NAME} was not pushed to remote." | tee -a "${LOG_FILE}"
  exit 1
fi
if [ -z "$(gh pr list --head "${BRANCH_NAME}" --state open --json number --jq '.[0].number')" ]; then
  PR_BODY_FILE=$(mktemp)
  {
    echo "## Daily blog posts: ${DATE}"
    echo ""
    echo "### Files"
    echo ""
    git diff --name-only "origin/master...origin/${BRANCH_NAME}" | sed 's/^/- `/; s/$/`/'
  } > "${PR_BODY_FILE}"
  gh pr create --draft --base master --head "${BRANCH_NAME}" \
    --title "Daily blog posts: ${DATE}" --body-file "${PR_BODY_FILE}" 2>&1 | tee -a "${LOG_FILE}"
  rm -f "${PR_BODY_FILE}"
fi

# === PR 番号を取得 ===
echo "Fetching PR number for branch: ${BRANCH_NAME}..." | tee -a "${LOG_FILE}"
PR_NUMBER=$(gh pr list --head "${BRANCH_NAME}" --json number --jq '.[0].number' 2>&1)

if [ -z "${PR_NUMBER}" ] || [ "${PR_NUMBER}" = "null" ]; then
  echo "ERROR: No PR found for branch ${BRANCH_NAME}." | tee -a "${LOG_FILE}"
  exit 1
fi

echo "Found PR #${PR_NUMBER}" | tee -a "${LOG_FILE}"

# === CI が成功するまで待機 (最大 10 分) ===
echo "Waiting for CI to complete (max 10 minutes)..." | tee -a "${LOG_FILE}"
CI_TIMEOUT=600  # 10 分
CI_CHECK_INTERVAL=30  # 30 秒ごとにチェック
ELAPSED=0

while [ ${ELAPSED} -lt ${CI_TIMEOUT} ]; do
  CI_STATUS=$(gh pr checks "${PR_NUMBER}" --json state --jq '.[] | select(.name != "netlify/webhani/deploy-preview") | .state' 2>&1 | sort -u)
  
  # すべての Check が success か確認
  if echo "${CI_STATUS}" | grep -qv "SUCCESS"; then
    echo "CI still running... (${ELAPSED}s elapsed)" | tee -a "${LOG_FILE}"
    sleep ${CI_CHECK_INTERVAL}
    ELAPSED=$((ELAPSED + CI_CHECK_INTERVAL))
  else
    echo "All CI checks passed!" | tee -a "${LOG_FILE}"
    break
  fi
done

if [ ${ELAPSED} -ge ${CI_TIMEOUT} ]; then
  echo "WARNING: CI checks timed out after ${CI_TIMEOUT}s. Skipping merge." | tee -a "${LOG_FILE}"
  exit 0
fi

# === PR を Ready for Review に変更 ===
echo "Marking PR #${PR_NUMBER} as ready for review..." | tee -a "${LOG_FILE}"
gh pr ready "${PR_NUMBER}" 2>&1 | tee -a "${LOG_FILE}"

# === PR を master にマージ ===
echo "Merging PR #${PR_NUMBER} into master..." | tee -a "${LOG_FILE}"
gh pr merge "${PR_NUMBER}" --merge --delete-branch 2>&1 | tee -a "${LOG_FILE}"

# === Local の master を最新に更新 ===
echo "Updating local master branch..." | tee -a "${LOG_FILE}"
git checkout master 2>&1 | tee -a "${LOG_FILE}"
git pull origin master 2>&1 | tee -a "${LOG_FILE}"

# === Local Branch を削除 ===
echo "Deleting local branch: ${BRANCH_NAME}..." | tee -a "${LOG_FILE}"
git branch -D "${BRANCH_NAME}" 2>&1 | tee -a "${LOG_FILE}" || echo "Branch already deleted or does not exist" | tee -a "${LOG_FILE}"

echo "" | tee -a "${LOG_FILE}"
echo "End: $(date)" | tee -a "${LOG_FILE}"
echo "SUCCESS: Full workflow completed (blog generation + CI + merge + cleanup)." | tee -a "${LOG_FILE}"

exit 0
