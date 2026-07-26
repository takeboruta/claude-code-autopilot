#!/bin/bash
# claude-code-autopilot インストーラ（macOS）。
#  - エンジンとテンプレートを ~/.claude/autopilot-engine/ に配置
#  - ジョブ置き場 ~/.claude/autopilot/ を作成
#  - スキル2本を ~/.claude/skills/ に配置
#  - launchd ジョブ com.autopilot を生成・起動（10分間隔）
# 冪等。再実行で上書き更新する。
set -euo pipefail
SRC="$(cd "$(dirname "$0")" && pwd)"
ENGINE="${HOME}/.claude/autopilot-engine"
JOBS="${HOME}/.claude/autopilot"
SKILLS="${HOME}/.claude/skills"
PLIST="${HOME}/Library/LaunchAgents/com.autopilot.plist"

echo "==> エンジン配置: ${ENGINE}"
mkdir -p "${ENGINE}/bin" "${ENGINE}/templates" "${JOBS}" "${SKILLS}"
cp "${SRC}/bin/"*.sh "${ENGINE}/bin/"; chmod +x "${ENGINE}/bin/"*.sh
cp "${SRC}/templates/"* "${ENGINE}/templates/"

echo "==> スキル配置: ${SKILLS}/autopilot , autopilot-review"
cp -R "${SRC}/skills/autopilot" "${SKILLS}/"
cp -R "${SRC}/skills/autopilot-review" "${SKILLS}/"

echo "==> 同梱例 claude-usage-report を配置（未配置のときのみ）"
if [ ! -d "${JOBS}/claude-usage-report" ]; then
  cp -R "${SRC}/examples/claude-usage-report" "${JOBS}/"
  chmod +x "${JOBS}/claude-usage-report/detector.sh"
fi

echo "==> launchd 登録: com.autopilot（10分間隔）"
sed "s|__HOME__|${HOME}|g" "${SRC}/launchd/com.autopilot.plist.tmpl" > "${PLIST}"
launchctl bootout "gui/$(id -u)/com.autopilot" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "${PLIST}"

echo
echo "完了。エンジンは10分ごとに ${JOBS}/*/ を走査します。"
echo "  一覧      : ls ${JOBS}"
echo "  ジョブ追加: ${ENGINE}/bin/new-job.sh <name> [report|proposal]"
echo "  即時実行  : bash ${JOBS}/<name>/detector.sh"
echo "  強制tick  : launchctl kickstart -k gui/\$(id -u)/com.autopilot"
echo
echo "※ claude-usage-report を使うには、スキル呼出を ~/.claude/skill-usage.jsonl に"
echo "  記録する PreToolUse(Skill) フックが必要です（README 参照）。"
