# claude-code-autopilot

[Claude Code](https://claude.com/claude-code) 用の軽量な自動化ジョブ基盤（macOS / launchd）。
プロンプトを打たなくても定期実行される「**検知 → 提案 / レポート → 通知 → 人が承認して適用**」型の自動化を、**ジョブフォルダを1つ置くだけ**で量産できます。

同梱の実例 `claude-usage-report` は、自分の Claude Code スキルの使われ方を**毎週自動で分析**し、死んでいるスキル・使っていないプラグイン・まだスキル化していない繰り返し作業を洗い出します。

## 特徴

- **launchd は1本だけ**。10分ごとに走る単一エンジンが全ジョブを走査。新しい自動化に plist 増設・再起動は不要。
- **detector は読み取り専用**。状態を変える適用は人手承認（`autopilot-review` スキル）を必ず通す。暴走しない。
- **死活監視が組み込み**。毎tickでハートビートを刻むので、自動化がサイレントに止まっても気づける。
- **ローカル完結**。分析は `claude -p` でローカルのログに対して走り、外部送信しない。

## 仕組み

1ジョブ = 1フォルダ:

```
~/.claude/autopilot/<job名>/
  job.conf      # 実行間隔・稼働ゲート・mode・通知タイトル（KEY=value）
  detector.sh   # 読み取り専用。報告あればMarkdownをstdoutにemit / なければ NO_PROPOSAL
  report.md     # mode=report のとき（毎回上書き）
  inbox.md      # mode=proposal のとき（追記。承認して適用）
  .state/       # 死活・重複抑止マーカー
```

エンジン（`autopilot-tick.sh`）が10分ごとに各ジョブの `job.conf` を読み、GATE 条件に合えば `detector.sh` を実行します。出力があれば report/inbox に書き、macOS 通知を出します。

| GATE | 挙動 |
|---|---|
| `workhours` | 平日の指定時間帯、10分ごと |
| `daily` | 毎日 指定時刻以降に1回 |
| `weekly` | 毎週 指定曜日・時刻以降に1回 |

| MODE | 挙動 |
|---|---|
| `report` | `report.md` を毎回上書き（読むだけ。例: 週次レポート） |
| `proposal` | `inbox.md` に追記。内容が前回と同じなら通知しない。承認して適用 |

## 必要環境

- macOS（launchd / osascript を使用）
- bash, [jq](https://jqlang.github.io/jq/), Claude Code CLI（`claude`）
- `claude-usage-report` を使う場合は下記のスキル利用ログフック

## インストール

```bash
git clone https://github.com/takeboruta/claude-code-autopilot.git
cd claude-code-autopilot
./install.sh
```

`install.sh` は次を行います（冪等）:

- エンジンとテンプレートを `~/.claude/autopilot-engine/` に配置
- ジョブ置き場 `~/.claude/autopilot/` を作成し、同梱例 `claude-usage-report` を配置
- スキル `autopilot` / `autopilot-review` を `~/.claude/skills/` に配置
- launchd ジョブ `com.autopilot`（10分間隔）を登録・起動

## 使い方

### 新しい自動化ジョブを追加する

```bash
~/.claude/autopilot-engine/bin/new-job.sh my-check proposal
```

生成された `~/.claude/autopilot/my-check/detector.sh` に**読み取り専用**の検知ロジックを書き、`job.conf` の GATE を調整します。例:

```bash
# detector.sh（proposal 例）
N=$(gh issue list --repo owner/repo --state open --no-assignee --json number | jq length)
[ "$N" -eq 0 ] && { echo NO_PROPOSAL; exit 0; }
echo "未割り当てIssueが ${N} 件あります。"
```

Claude Code 上では `autopilot` スキルが作成を、`autopilot-review` スキルが溜まった提案の承認適用を案内します（「autopilot でジョブ追加」「たまってる提案みて」で起動）。

### 運用

```bash
ls ~/.claude/autopilot/                                   # ジョブ一覧
bash ~/.claude/autopilot/<name>/detector.sh               # detector を即時実行（GATE無視）
launchctl kickstart -k gui/$(id -u)/com.autopilot         # 強制tick
# 一時停止は job.conf の ENABLED=0 / 停止は launchctl bootout gui/$(id -u)/com.autopilot
```

## 同梱の実例: claude-usage-report

自分の Claude Code スキルの使われ方を週次で分析するレポートジョブ（`report` / 毎週月曜8時）。bash で生集計し、`claude -p` に渡して洞察化します。出力例の見出し:

- 使用トレンド（前週比）
- **アーカイブ候補** — 配置30日超かつ未使用のスキル（配置30日未満は「経過観察」に分け、新規追加を誤って候補にしない）
- **プラグイン/MCP実測** — 有効化したのに呼ばれていないプラグイン（導入30日未満は除外）
- **まだスキル化されていないトイル候補** — プロンプト数が多いのに専用スキルがない領域

### 前提: スキル利用ログフック

`claude-usage-report` は `~/.claude/skill-usage.jsonl` にスキル呼出が記録されている前提です。`~/.claude/settings.json` に次の `PreToolUse` フックを追加してください（スキル呼出のたびに1行追記されます。ログはローカルのみ）:

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Skill",
        "hooks": [
          {
            "type": "command",
            "command": "jq -c '{ts: now | todate, skill: .tool_input.skill, args: .tool_input.args, cwd: .cwd, session: .session_id}' >> ~/.claude/skill-usage.jsonl"
          }
        ]
      }
    ]
  }
}
```

配置済みスキルのディレクトリが既定（`~/.claude/skills`）と異なる場合は、環境変数 `CLAUDE_SKILLS_DIR` で指定できます。

## ライセンス

MIT
