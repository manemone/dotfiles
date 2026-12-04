# ADR: Windows Terminal の見た目は settings.json へのマージで配る

## ステータス

確定（2026-12-05）

## 1. 背景

別の Windows マシンでも、Windows Terminal のフォント・配色・透明度を手軽にそろえたい。
`settings.json` は Windows 側にあり、Windows Terminal 自身が書き換え、マシン固有の
プロファイルと GUID を含む。

## 2. 決定

配り方・配色（Dracula）・フォントを dotfiles で入れることは、持ち主が選んだ。

### 2.1 `settings.json` の必要なキーだけをマージする

`windows-terminal/deploy.sh` は `jq` で `profiles.defaults` の見た目のキーと `schemes` の
`Dracula` だけを書き込み、内容が変わるときはバックアップを残す。個別のプロファイルの指定は
利用者の選択なので消さず、警告にとどめる。

却下した案:

- **`settings.json` への symlink**: マシン固有のプロファイルをリポジトリに持つことになり、
  Windows Terminal の書き換えが配布実体へ入る
- **JSON フラグメント**: 公式ドキュメント
  （<https://learn.microsoft.com/en-us/windows/terminal/json-fragment-extensions>）にあるのは
  配色の追加と GUID を指定したプロファイルの追加・更新で、`profiles.defaults` を変えられる
  との記述が無い。WSL のプロファイルの GUID はディストリビューション名で変わる
- **手順の文書化だけ**: マシンごとの手作業が残る

### 2.2 フォントはユーザー単位でインストールする

版と SHA-256 を固定して GitHub のリリースから取得し、`%LOCALAPPDATA%` 配下に置いて
`HKCU` に登録する。管理者権限が要らない。フォントはリポジトリに入れない（zip が約 60MB）。

### 2.3 `HOME` を差し替えた実行ではスキップする

このツールは `$HOME` の外（Windows 側のファイルとレジストリ）を変えるので、`HOME` の
差し替えではサンドボックスにならない。`AVAILABLE_TOOLS` に入るため、`--only` を付けない
サンドボックス実行からも呼ばれる。そこで `HOME` がパスワードデータベース上のホームと
違うときは何もしない。テストは `DOTFILES_WT_LOCALAPPDATA` で Windows 側を差し替える。

## 3. 影響

- Windows 側には symlink も世代も使わないため、`--rollback` と `uninstall.sh` では戻らない
- 非対応: macOS / 純 Linux、Windows 上で直接 dotfiles を動かすこと
