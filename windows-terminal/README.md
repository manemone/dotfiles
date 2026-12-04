# windows-terminal

Windows Terminal の見た目（フォント・配色・透明度）を、WSL2 の中からそろえる。

## 配るもの

| ファイル | 内容 |
|---|---|
| `profile-defaults.json` | `profiles.defaults` に書き込むキー（配色 Dracula、フォント UDEV Gothic 35NFLG 11pt、透明度 80、アクリル） |
| `dracula.json` | 配色の定義。[dracula/windows-terminal](https://github.com/dracula/windows-terminal) の写し（MIT、`dracula.LICENSE`） |
| （ダウンロード） | [UDEV Gothic](https://github.com/yuru7/udev-gothic) v2.2.0 の `UDEVGothic35NFLG` 4書体（SIL OFL 1.1） |

## 使い方

Windows Terminal を一度起動してから（`settings.json` は初回起動で作られる）、WSL で実行する。

```sh
./deploy-all.sh --dry-run --only windows-terminal   # 何が変わるかの確認
./deploy-all.sh --only windows-terminal
```

`jq` `curl` `unzip` が必要。フォントが反映されないときは Windows Terminal を開き直す。

## deploy がすること

1. フォントが無ければ、GitHub のリリースから取得して SHA-256 を照合し、
   `%LOCALAPPDATA%\Microsoft\Windows\Fonts` へ置いて `HKCU` に登録する（管理者権限は不要）。
   同じ名前のファイルがあれば上書きしない。
2. `settings.json` の `profiles.defaults` の上記キーと、`schemes` の `Dracula` を書き込む。
   プロファイル一覧やキー割り当てなど、他の設定は変えない。対象は Microsoft Store 版・
   Preview 版・非パッケージ版のうち、`settings.json` があるものすべて。
3. 内容が変わるときだけ、直前の `settings.json` を同じフォルダの `settings.json.backup`
   （2回目以降は日時付き）へ複製する。`--no-backup` で省略できる。

## 注意

- **個別のプロファイルの指定が `profiles.defaults` より優先される。** そのプロファイルでは
  見た目がそろわないので、deploy が名前とキーを警告で出す。そろえたいときは、Windows
  Terminal の設定画面でそのプロファイルの指定を「既定値に戻す」。
- 上記のキーを手で変えても、次の deploy で配布する値に戻る。値を変えるときは
  このディレクトリの JSON を編集する。
- `settings.json` にコメントがあると `jq` が読めないため、変更せずにエラーで終了する。
- WSL 以外では何もしない。`HOME` を差し替えた実行（サンドボックス）でも何もしない。

## 元に戻す

`uninstall.sh` と `--rollback` は Windows 側を変えない。戻すときは、バックアップを
`settings.json` へ上書きする。フォントは Windows の「設定 > 個人用設定 > フォント」から削除する。

## 環境変数

`DOTFILES_WT_LOCALAPPDATA`: Windows の `%LOCALAPPDATA%` に当たるディレクトリを
WSL のパスで指定する。指定すると WSL の判定と `cmd.exe` での問い合わせを行わない
（テストと、Windows との相互運用が使えない環境向け）。
