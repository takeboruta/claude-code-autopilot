---
name: autopilot
description: 定期的に自動実行される「検知→提案/レポート→通知→承認して適用」型の自動化ジョブを新規作成・管理するときに使用。プロンプトなしで勝手に動く仕組み（launchd cron ベース）を量産するためのスキャフォールド。「自動で◯◯を検知して通知したい」「定期的に△△をチェックして提案させたい」「週次で□□のレポートを出したい」「autopilot ジョブを追加/一覧/無効化」等で起動。キーワード: 自動化, cron, launchd, 定期実行, 検知, 提案, レポート, 通知, ウォッチドッグ, autopilot
---

# autopilot（自動化ジョブ基盤）

プロンプトを打たなくても定期実行される自動化を、**ジョブフォルダを1つ置くだけ**で増やせる仕組み。「読み取り専用で検知 → 提案/レポートを出す → 通知 → 人が承認して適用」というパターンを、副作用ゼロの detector と人手承認の適用に分離して実現する。

## 構造（1ジョブ = 1フォルダ）

```
~/.claude/autopilot/<job名>/
  job.conf      # 実行間隔・稼働ゲート・mode・NOTIFY_TITLE（bash が source する KEY=value）
  detector.sh   # 読み取り専用。報告あればMarkdownをstdoutにemit / なければ空 or NO_PROPOSAL
  report.md     # mode=report のとき（毎回上書き）
  inbox.md      # mode=proposal のとき（追記。autopilot-review で承認適用）
  .state/       # last-checked / last-fired / fired-<slot> / last-sig（重複抑止）
```

エンジンは `~/.claude/autopilot-engine/bin/autopilot-tick.sh` の**1本だけ**。launchd（`com.autopilot`, 10分間隔）が全ジョブを走査し、各 job.conf の GATE に従って detector を実行する。**新しい自動化に plist 増設・再起動は不要**。

## 新しいジョブを作る

1. 雛形を生成:
   ```bash
   ~/.claude/autopilot-engine/bin/new-job.sh <job名> [report|proposal]
   ```
2. `~/.claude/autopilot/<job名>/detector.sh` に検知ロジックを書く。
   - **必ず読み取り専用**（gh は list/view のみ、書き込み系は禁止）。状態変更は autopilot-review 経由の人手承認で行う。
   - 報告することがあれば Markdown を stdout に出す。なければ `echo NO_PROPOSAL` して静かに終わる。
   - launchd の PATH は最小なので、detector 内で使うコマンドは絶対パス or `export PATH` で補う。
3. `job.conf` の GATE を調整（下表）。
4. 動作確認: `bash ~/.claude/autopilot/<job名>/detector.sh`（GATE を無視して detector 単体を実行できる）。

## GATE の種類（job.conf）

| GATE | 挙動 | 使う設定 |
|---|---|---|
| `workhours` | 平日の指定時間帯、10分ごと毎tick | `GATE_START` / `GATE_END`（時, 24h） |
| `daily` | 毎日 `GATE_HOUR` 時以降の最初のtickで1回 | `GATE_HOUR` |
| `weekly` | 毎週 `GATE_DOW`（1=月）の `GATE_HOUR` 時以降で1回 | `GATE_DOW` / `GATE_HOUR` |

`MODE=report` は report.md を毎回上書き。`MODE=proposal` は inbox.md に追記し、内容が前回と同一なら通知しない（`last-sig`）。

## 管理

- 一覧: `ls ~/.claude/autopilot/`
- 一時停止: 対象の job.conf で `ENABLED=0`
- 完全削除: フォルダごと削除
- 健全性: `.last-tick`（エンジン死活）が10分以上更新されなければエンジン停止。各ジョブの `last-checked` は更新されるのに `last-fired` が cadence を大きく超えて古い → detector が常に NO_PROPOSAL か異常（`.state/detector.err` を見る）。

## 同梱の実例

- `claude-usage-report`（report/weekly）— Claude Code の利用ログを週次分析。detector が bash 集計 → `claude -p` で洞察化。
- 提案適用は関連スキル `autopilot-review` を使う。

## 原則

- detector は**副作用ゼロ**。適用は必ず人手承認を挟む。
- 無音を避ける: detector が失敗しても report モードは生集計をフォールバック出力する。
