#!/bin/bash
# claude-usage-report detector: Claude Code のスキル利用ログを週次で分析し、洞察つきレポートを emit する。
# 読み取り専用。bash で生集計 → claude -p で洞察化（トークン節約のため前処理を bash 側に寄せる）。
#
# 前提: PreToolUse(Skill) フックで ~/.claude/skill-usage.jsonl にスキル呼出を追記していること（README 参照）。
# 環境変数:
#   CLAUDE_SKILLS_DIR … 配置済みスキルのディレクトリ（既定: ~/.claude/skills）。アーカイブ候補の判定に使う。
set -uo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:${HOME}/.local/bin"

SKILL_LOG="${HOME}/.claude/skill-usage.jsonl"
HIST_LOG="${HOME}/.claude/history.jsonl"
SKILLS_DIR="${CLAUDE_SKILLS_DIR:-${HOME}/.claude/skills}"
[ -f "$SKILL_LOG" ] || { echo NO_PROPOSAL; exit 0; }

CUT7=$(date -u -v-7d +%Y-%m-%dT%H:%M:%SZ)
CUT30=$(date -u -v-30d +%Y-%m-%dT%H:%M:%SZ)
CUT7MS=$(( ($(date +%s) - 7*86400) * 1000 ))

S7=$(jq -r --arg c "$CUT7"  'select(.ts>=$c)|.skill' "$SKILL_LOG" 2>/dev/null | sort | uniq -c | sort -rn | head -25)
S30=$(jq -r --arg c "$CUT30" 'select(.ts>=$c)|.skill' "$SKILL_LOG" 2>/dev/null | sort | uniq -c | sort -rn | head -30)
PLUG7=$(jq -r --arg c "$CUT7" 'select(.ts>=$c)|.skill|select(contains(":"))' "$SKILL_LOG" 2>/dev/null | cut -d: -f1 | sort | uniq -c | sort -rn)
TOTAL7=$(jq -r --arg c "$CUT7" 'select(.ts>=$c)|.skill' "$SKILL_LOG" 2>/dev/null | wc -l | tr -d ' ')
TOTAL_PREV=$(jq -r --arg a "$CUT30" --arg b "$CUT7" 'select(.ts>=$a and .ts<$b)|.skill' "$SKILL_LOG" 2>/dev/null | wc -l | tr -d ' ')

PROMPTS7=""
if [ -f "$HIST_LOG" ]; then
  PROMPTS7=$(jq -r --argjson c "$CUT7MS" 'select(.timestamp>=$c)|.project' "$HIST_LOG" 2>/dev/null | sort | uniq -c | sort -rn | head -15)
fi

# パスの配置経過日数（macOS: 誕生時刻→なければmtime）。symlink自体を見る（follow しない）。
age_days() {
  local p="$1" bt now
  bt=$(stat -f %B "$p" 2>/dev/null); [ -z "$bt" ] && bt=$(stat -f %m "$p" 2>/dev/null)
  [ -z "$bt" ] && { echo 9999; return; }
  now=$(date +%s); echo $(( (now - bt) / 86400 ))
}

# 直近7日で未呼出の配置済みスキルを、配置経過日数で2分（30日未満は新規=経過観察）。
LIVE_SKILLS=$(ls "$SKILLS_DIR" 2>/dev/null | grep -v -e '\.DS_Store' || true)
USED7=$(jq -r --arg c "$CUT7" 'select(.ts>=$c)|.skill' "$SKILL_LOG" 2>/dev/null | sort -u)
UNUSED_AGED=""; UNUSED_NEW=""
if [ -n "$LIVE_SKILLS" ]; then
  while IFS= read -r sk; do
    [ -z "$sk" ] && continue
    a=$(age_days "${SKILLS_DIR}/${sk}")
    if [ "$a" -lt 30 ]; then
      UNUSED_NEW+="- ${sk}（配置${a}日）"$'\n'
    else
      UNUSED_AGED+="- ${sk}（配置${a}日・未使用）"$'\n'
    fi
  done < <(comm -23 <(printf '%s\n' "$LIVE_SKILLS" | sort) <(printf '%s\n' "$USED7" | sort) 2>/dev/null)
fi

# 最近30日以内に導入したプラグイン（未使用警告から除外する材料）
RECENT_PLUGINS=""
for pdir in "${HOME}"/.claude/plugins/cache/*/*/; do
  [ -d "$pdir" ] || continue
  a=$(age_days "$pdir")
  [ "$a" -lt 30 ] && RECENT_PLUGINS+="- $(basename "$pdir")（導入${a}日）"$'\n'
done

STATS=$(cat <<EOF
== 期間 ==
今週=直近7日 / 集計基準時刻: $(date '+%Y-%m-%d %H:%M')
今週のスキル総呼出数: ${TOTAL7}（前週相当の1週間: ${TOTAL_PREV}）

== 今週のスキル呼出（回数 スキル名, 上位25）==
${S7}

== 直近30日のスキル呼出（上位30, トレンド判断用）==
${S30}

== 今週のプラグイン系スキル呼出（プラグイン名で集約）==
${PLUG7:-（なし）}

== 今週のプロンプト件数（プロジェクト別, history.jsonl）==
${PROMPTS7:-（history.jsonl なし）}

== 今週未使用スキル：アーカイブ候補（配置30日超・未使用）==
${UNUSED_AGED:-（なし）}
== 今週未使用だが配置30日未満（経過観察・アーカイブ提案しない）==
${UNUSED_NEW:-（なし）}
== 最近30日以内に導入したプラグイン（未使用警告の対象外）==
${RECENT_PLUGINS:-（なし）}
EOF
)

read -r -d '' PROMPT <<'EOP' || true
あなたはこのユーザーのClaude Code利用状況アナリストです。以下は今週のClaude Code利用ログの生集計です。
これを「週次利用ダイジェスト」の日本語Markdownにしてください。ツールは使わず、渡された集計だけから書くこと。
出力は結論ファースト・簡潔に。次の見出しで構成:

## 今週のサマリ
総呼出数と前週比、最も使ったスキル上位3つを1-2文で。

## 使用トレンド
30日と今週を比べ、伸びた/落ちたスキルや、明らかに定着/離脱したものを指摘（数字の羅列でなく解釈を）。

## アーカイブ候補
「アーカイブ候補（配置30日超・未使用）」に挙がったスキルだけを対象にする。30日でも低頻度なら候補として妥当。配置30日未満の未使用スキル（経過観察）はアーカイブ提案せず、末尾に「経過観察: ◯◯（配置N日）」と1行触れるにとどめる。断定しない。候補がなければ「特記なし」。

## プラグイン/MCP実測
プラグイン系スキルの呼出から、有効化しているのに使われていないものが疑われれば指摘。ただし「最近30日以内に導入したプラグイン」に載っているものは導入直後のため未使用警告の対象にしない。

## まだスキル化されていないトイル候補
プロジェクト別プロンプト件数が多いのにそこで使われる専用スキルが見当たらない領域があれば、繰り返し作業が眠っている可能性として1-3件挙げる。推測である旨を明記。

## 今週の一手
上のうち最も効果が高い実行可能アクションを1つだけ推奨。

集計に材料がない見出しは「特記なし」と一行で書き、無理に埋めない。
--- 集計ここから ---
EOP

CLAUDE_BIN="$(command -v claude || echo "${HOME}/.local/bin/claude")"
REPORT=""
if [ -x "$CLAUDE_BIN" ] || command -v claude >/dev/null 2>&1; then
  REPORT=$("$CLAUDE_BIN" -p "${PROMPT}
${STATS}" 2>/dev/null || true)
fi

if [ -z "$REPORT" ]; then
  # claude -p が使えない環境ではフォールバックで生集計をそのまま出す（無音にしない）
  echo "## 生集計（claude -p 未実行のフォールバック）"
  echo '```'
  echo "$STATS"
  echo '```'
else
  echo "$REPORT"
fi
