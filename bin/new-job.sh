#!/bin/bash
# autopilot ジョブの雛形を ~/.claude/autopilot/<name>/ に生成する。
# 使い方: new-job.sh <name> [report|proposal]
# 生成後、detector.sh に検知ロジックを書き、job.conf の GATE を調整する。
set -euo pipefail

NAME="${1:?ジョブ名を指定してください}"
MODE="${2:-report}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AP_DIR="${AUTOPILOT_HOME:-${HOME}/.claude/autopilot}"
DEST="${AP_DIR}/${NAME}"

if [ -e "$DEST" ]; then
  echo "既に存在します: $DEST" >&2; exit 1
fi
mkdir -p "$DEST"
sed "s/__NAME__/${NAME}/g; s/__MODE__/${MODE}/g" \
  "${ROOT}/templates/job.conf.tmpl" > "${DEST}/job.conf"
cp "${ROOT}/templates/detector.sh.tmpl" "${DEST}/detector.sh"
chmod +x "${DEST}/detector.sh"

echo "作成: ${DEST}"
echo "  1) ${DEST}/detector.sh に検知ロジックを書く（読み取り専用・報告あればMarkdownをemit）"
echo "  2) ${DEST}/job.conf の GATE / NOTIFY_TITLE を調整する"
echo "  3) 動作確認: bash ${DEST}/detector.sh"
