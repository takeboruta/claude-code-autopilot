#!/bin/bash
# autopilot engine: launchd から10分ごとに呼ばれる単一ランナー。
# ~/.claude/autopilot/<job>/ を全走査し、各 job.conf の GATE に従って
# detector.sh（読み取り専用）を実行し、出力を report.md / inbox.md に書いて macOS 通知する。
#
# 設計の要:
#  - launchd は本スクリプト1本だけ。新しい自動化はジョブフォルダを1つ置くだけで増える。
#  - 毎tickで .last-tick（エンジン死活）と各ジョブの .state/last-checked を刻む → 監視になる。
#  - detector は状態を変更しない。適用は autopilot-review（人手承認）を通す。
set -uo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:${HOME}/.local/bin"

AP_DIR="${AUTOPILOT_HOME:-${HOME}/.claude/autopilot}"
[ -d "$AP_DIR" ] || exit 0

date -u +%Y-%m-%dT%H:%M:%SZ > "${AP_DIR}/.last-tick"   # エンジン死活ハートビート

H=$(date +%H); DOW=$(date +%u); TODAY=$(date +%Y%m%d); WEEK=$(date +%GW%V)
H=$((10#$H))   # ゼロ埋め時刻を10進として扱う（08/09 が8進エラーにならないように）

run_job() {
  local dir="$1"; local name; name=$(basename "$dir")
  local conf="${dir}/job.conf"
  [ -f "$conf" ] || return 0

  # 既定値（job.conf で上書き）
  local ENABLED=1 MODE=report GATE=weekly GATE_DOW=1 GATE_HOUR=8 \
        GATE_START=9 GATE_END=19 DETECTOR=detector.sh NOTIFY_TITLE="$name"
  # shellcheck disable=SC1090
  source "$conf"
  [ "$ENABLED" = "1" ] || return 0

  local state="${dir}/.state"; mkdir -p "$state"
  date -u +%Y-%m-%dT%H:%M:%SZ > "${state}/last-checked"

  # --- GATE: このtickで走らせるか ---
  local marker=""
  case "$GATE" in
    workhours)
      [ "$DOW" -le 5 ] || return 0
      { [ "$H" -ge "$GATE_START" ] && [ "$H" -lt "$GATE_END" ]; } || return 0
      ;;
    daily)
      [ "$H" -ge "$GATE_HOUR" ] || return 0
      marker="${state}/fired-${TODAY}"; [ -f "$marker" ] && return 0
      ;;
    weekly)
      [ "$DOW" -eq "$GATE_DOW" ] || return 0
      [ "$H" -ge "$GATE_HOUR" ] || return 0
      marker="${state}/fired-${WEEK}"; [ -f "$marker" ] && return 0
      ;;
    *) return 0 ;;
  esac

  # --- DETECT（読み取り専用）---
  local out rc trimmed
  out=$(cd "$dir" && bash "$DETECTOR" 2>>"${state}/detector.err"); rc=$?
  trimmed=$(printf '%s' "$out" | tr -d '[:space:]')
  # 失敗・空・NO_PROPOSAL は「今回は報告なし」。marker を立てず次の適格tickで再試行。
  if [ $rc -ne 0 ] || [ -z "$trimmed" ] || [ "$trimmed" = "NO_PROPOSAL" ]; then
    return 0
  fi

  # --- 内容重複の抑止（proposal モード）---
  local sig; sig=$(printf '%s' "$out" | shasum | awk '{print $1}')
  if [ "$MODE" = proposal ] && [ -f "${state}/last-sig" ] && \
     [ "$sig" = "$(cat "${state}/last-sig")" ]; then
    return 0
  fi
  printf '%s' "$sig" > "${state}/last-sig"

  # --- 書き出し ---
  local target
  if [ "$MODE" = report ]; then
    target="${dir}/report.md"
    { echo "# ${NOTIFY_TITLE}"; echo "_$(date '+%Y-%m-%d %H:%M')_"; echo; echo "$out"; } > "$target"
  else
    target="${dir}/inbox.md"
    { echo; echo "---"; echo "### $(date '+%Y-%m-%d %H:%M')"; echo; echo "$out"; } >> "$target"
  fi

  [ -n "$marker" ] && touch "$marker"
  date -u +%Y-%m-%dT%H:%M:%SZ > "${state}/last-fired"
  osascript -e "display notification \"${target/#$HOME/~}\" with title \"${NOTIFY_TITLE}\" sound name \"Ping\"" 2>/dev/null || true
}

for dir in "$AP_DIR"/*/; do
  [ -d "$dir" ] || continue
  run_job "$dir" || true
done
