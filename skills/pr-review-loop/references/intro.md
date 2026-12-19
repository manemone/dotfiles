# 前置き（AI 不問・工程計測・隣のスキルの案内）

SKILL.md の冒頭にあった前置きの元の文。

**AI 不問。** 司令官（このスキルを読んでいる側）もレビュワーも、特定の AI コーディング
エージェントを前提としない。Herdr が対応するエージェント（`herdr integration status` で
一覧できる。Claude Code / Codex / OpenCode など）であれば、`agent_status` による状態
取得と `umbrella-orchestrator` §5 の送信手順（`herdr agent prompt` を含む）による依頼送信という本スキルの2つの接点はどれも同じように使える。
司令官とレビュワーが別のエージェントであってもよい。

本スキルには工程計測用の `ocw-meter` 呼び出しが含まれる。すべて fail-open であり、
`ocw-meter` が存在しない環境でも本スキルは完全に動作する。
計測はレビュー判定に一切影響しない。

Figma の変更の PR は、リポの差分に変更が出ない。差分でなく記録（前後の数・絵）で見る。見方は
`figma-design-workflow` の `references/record.md`。

相手が他人の PR をレビュワーとしてレビューするなら `pr-group-review`、自分の PR 群の
レビューを他人に頼む準備は `pr-group-request` を使う（本スキルは他人から返ってきた指摘への対応に使う）。
