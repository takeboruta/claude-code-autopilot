---
name: autopilot-review
description: autopilot の自動化ジョブが溜めた提案（inbox）やレポート（report）を確認し、承認したものだけを適用するときに使用。「autopilot の提案みて」「たまってる提案を処理」「自動化の通知が来た」「利用レポート見せて」「提案を適用」等で起動。autopilot（ジョブ作成側）の対になる適用役。キーワード: autopilot, 提案, inbox, レポート, 承認, 適用, 未処理, 通知
---

# autopilot-review（提案・レポートの確認と適用）

autopilot ジョブが `~/.claude/autopilot/<job>/` に溜めた内容を人間に代わって整理し、**承認されたものだけ**を適用する。detector は読み取り専用なので、状態を変える操作はすべてここを通す。

## 手順

### 1. 未処理の洗い出し

```bash
for d in ~/.claude/autopilot/*/; do
  n=$(basename "$d")
  [ -f "$d/inbox.md" ] && echo "[proposal] $n : $(grep -c '^### ' "$d/inbox.md" 2>/dev/null)件の未処理ブロック"
  [ -f "$d/report.md" ] && echo "[report]   $n : $(head -2 "$d/report.md" | tail -1)"
done
```

### 2. report モード（読むだけ）

`report.md` をそのまま提示する。適用は不要。利用分析レポートなどが該当。必要なら要点を数行で要約して渡す。

### 3. proposal モード（承認して適用）

`inbox.md` の各ブロックを1件ずつ提示し、ユーザーの承認を得てから適用する。

- 適用アクションはジョブの性質による（例: issue のアサイン → `gh issue edit`）。ジョブのフォルダ名・detector から文脈を読み、該当する既存スキルがあればそれに委ねる。
- **承認前に書き込み系コマンドを実行しない。**
- 適用したブロックは inbox.md から削除するか、`## 処理済み` 見出しへ移動して二重適用を防ぐ。

### 4. 後始末

- 全ブロック処理後、`inbox.md` を空にする（またはアーカイブへ退避）。
- 誤検知だった提案は理由を1行添えて破棄し、必要なら detector の条件を絞る提案をする。

## 原則

- 適用は必ず1件ずつ確認。まとめて一括適用しない（ユーザーが「全部OK」と言った場合を除く）。
- detector 側（`autopilot` スキル）は副作用ゼロ、適用側（本スキル）が唯一の書き込み経路、という分離を崩さない。
