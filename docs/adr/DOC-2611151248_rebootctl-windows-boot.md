# ADR: Windows の勝手な再起動からの復帰の入口 `rebootctl`

## ステータス

決定（2026-11-15）。起動の方式は A（起動時タスク・S4U）に決まったが、**サインイン無しで WSL と Herdr と Claude が
動くことは未確認**（§6）。傘 `reboot-recovery` の計画書 DOC-2611151244 の孫1。

## 1. 背景（2026-11-15 の経過の要約）

- 早朝に Windows Update が累積更新のために2回続けて再起動した。更新の再起動のあと誰もサインインせず、
  WSL は人間がターミナルを開くまで約5時間半起動しなかった。その間、動いていた Claude の会話はすべて止まっていた
- Windows のアクティブ時間は 11〜5 時（最大幅いっぱいの18時間）で、5〜11 時は再起動してよい時間だった
- 調べた時点で、再起動止めのポリシー（`NoAutoRebootWithLoggedOnUsers`）は未適用だった
- 「ログオン時に起こす」仕掛けは、サインインが起きないと発火しないので今回のケースを救えない
- Herdr は再起動で会話を戻すが、会話は再開の指示が来るまで待つだけ（再開の判定と送信は孫2、管制は孫3）

## 2. 決めたこと

| 項目 | 決定 |
|---|---|
| 置き場所 | `bin/rebootctl`（bash）。`status` / `setup` / `boot` の3つ。新しいトップレベルのディレクトリは作らない |
| 管理者操作 | `setup` は管理者 PowerShell に貼るコマンドを**表示するだけ**。AI も `rebootctl` も `powershell.exe` 経由で書き込まない（テストで固定） |
| 読み取り | `status [--json]` が `powershell.exe` で読むだけ。読めないときも落ちず、`windows_readable: false` を返す |
| 起動の入口 | 方式 A: 起動時トリガーのタスク（`dotfiles-reboot-recovery`、S4U、パスワードを保存しない） |
| WSL の維持 | タスクは `rebootctl boot --hold` を呼ぶ。`boot` の後に `sleep infinity` で居座り、`wsl.exe` のプロセスを終わらせない |
| 冪等 | `boot` は `flock` で同時実行を避け、Herdr のサーバが動いていれば起動しない。`herdr-resume` が無ければ飛ばし、失敗しても止まらない |
| 記録 | `${XDG_STATE_HOME:-~/.local/state}/reboot-recovery/boot.log`（`sessions/` と `last-recovery.json` は孫2） |

## 3. 再起動止めの設定: 効くもの・効かないもの

出典は Microsoft Learn「Manage device restarts after updates」（`learn.microsoft.com/windows/deployment/update/waas-restart`、
2025-09 更新版）。

| 設定 | Windows 11 で | 備考 |
|---|---|---|
| `AUOptions=4` + `NoAutoRebootWithLoggedOnUsers=1`（`HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU`） | 文書は適用可能と読めるが、保証は弱い | 「ログオン中は再起動しない」。`AUOptions=4` が前提。ログオンしているユーザーが居ない（今朝のケース）と再起動される。同じ文書が「CSP が作られなかった」「期待どおりに動かない」「更新の再起動が永久に来なくなりうる」と注意しており、ユーザーが予約した再起動はこの設定を上書きする。**最初の防壁として入れるが、これだけに頼らない** |
| アクティブ時間（`SetActiveHours` / `ActiveHoursStart` / `ActiveHoursEnd`） | 効く | 最大幅は18時間（開始時刻から数える）なので、6時間の穴が必ず残る。上のポリシーとの併用は「再起動の方針は1つの道だけ選ぶ」「競合すると期待どおりにならない」とされるため、`setup` には入れない |
| `AlwaysAutoRebootAtScheduledTime` 系・再起動の期限・再起動の通知系 | 効かない | 文書が「レガシー、Windows 11 には適用されない」と明記 |

文書が推す置き換えは、コンプライアンス期限（deadline）＋事前の自動再起動の抑止だが、これは管理されたデバイス向けの
Update ポリシー CSP であり、この PR の範囲では扱わない。二段構えとして、それでも再起動したときは起動の入口（§4）と
`herdr-resume`（孫2）が受ける。

## 4. 起動の方式の比較と選択

| 方式 | 内容 | 判断 |
|---|---|---|
| **A. 起動時のタスク** | 「ログオンしているかどうかにかかわらず実行」を S4U で登録する（管理者操作。パスワード保存なし） | **選択。** 人間が選んだ。秘密をマシンの外へも、マシンの中へも置かない。S4U ではネットワーク資格情報が使えないため、Claude の認証や Remote Control が動くかは実験で確かめる |
| B. ログオン時のタスク + 更新後の自動サインイン（ARSO） | 管理者無しで登録できうる | 今朝は自動サインインが起きなかった。ARSO は BitLocker 等の条件に左右されるとされ、更新の再起動で確実に効く保証が無い |
| C. 自動ログオン + ログオン時のタスク | 確実に近い | パスワードがマシンに保存され、物理的に触れる人がサインインできる |

人間の選択: A（起動時タスク）。A が実験で動かなければ B、次に C を再検討する。

## 5. WSL を落とさない

タスクが起こした WSL は、`wsl.exe` のプロセスが終わるとアイドル停止で落ちうる（未確認）。確実に防ぐため、
タスクの `wsl.exe` に `rebootctl boot --hold` を渡し、`boot` 完了後に `sleep infinity` で居座る。タスクの実行時間の上限は無し
（`ExecutionTimeLimit` = 0）。

## 6. 確かめた範囲と未確認の範囲

確かめた（このマシンの WSL から）:

- `rebootctl status` / `status --json` が Windows の値（ポリシー・アクティブ時間・最終起動時刻・タスクの有無）を読む
- `rebootctl boot` が Herdr 稼働中のマシンで何も壊さず終わる（Herdr のサーバは二重に起動しない。スタブで固定）
- `setup` が `powershell.exe` を呼ばない（スタブで固定）

**未確認（実験が要る。人間が叩く。動いている会話が全部止まるので時刻は人間が決める）:**

1. サインイン無しの S4U のセッションで WSL が起動し、`rebootctl boot` が走り、Herdr のサーバと Claude が普通に動くか
   （認証・ネットワーク・Remote Control）
2. 起こした WSL が少なくとも10分は落ちないか
3. `herdr server` をヘッドレスで起動する呼び方（`herdr server` を引数なしで常駐させる）が実機で期待どおりか。
   このマシンでは Herdr が稼働中のためサーバの起動経路は叩いていない
4. 本物の再起動（傘の最終 PR の後の通しの試験）

実験の手順は `bin/README.md` §3.7 に書いた。結果は人間が PR または計画書の進行記録に残す。

## 7. 2026-11-21 の再起動で分かったこと: S4U の WSL から Windows 経由の NAS が使えない（傘 `reboot-network-creds`）

> **§8 で取り下げた。** 案 1（WSL の cifs を `wslpath -w` のパスで Windows のプログラムへ渡す）は、9P を経由するため
> NAS への転送が大きく遅くなり、採らないことにした。NAS への経路は「Windows から UNC で直接」に戻し、
> 起動時に `net use` を張る（§8）。以下は当時の判断の記録として残す。

### 経過（要約）

2026-11-21 の再起動で、起動時タスク（§4 の方式 A）が WSL を起こした。その WSL の fstab の drvfs による NAS のマウントは失敗し、
以後この WSL の中からは、Windows を経由した NAS のアクセスが全部失敗した（drvfs のマウント、WSL から呼んだ `cmd.exe`
〔「A specified logon session does not exist」〕と `powershell.exe`〔`Test-Path` が False〕、別リポの学習ツールが WSL から
Windows の `ruby.exe` 経由で呼ぶ登録ツール）。同じとき、人間がサインインしたエクスプローラーからは NAS に入れ、NAS の
445 番ポートには届いた。

§4 は「S4U ではネットワーク資格情報が使えないため、動くかは実験で確かめる」と書いたが、**確かめる対象に NAS（WSL から
Windows 経由で使う処理）が入っていなかった**。§6 の実験項目も同じ。

### 確かめた原因（2026-11-23、読み取りだけ）

- 起動時タスクは LogonType S4U。タスクの `wsl.exe`（セッション 0）が 2026-11-21 23:08:40 に WSL を起こした。
  このとき作られたログオンセッションの種類は 4（バッチ）
- いまの WSL から `powershell.exe` で `klist` を叩くと、現在のログオン ID は、そのタスクのログオンと同じものだった。
  人間がその後サインインして（セッション 1 の `wsl.exe` が複数ある）も、**WSL から呼ぶ Windows のプログラムのログオンは
  S4U のまま変わらない**。起こした WSL が生きている間は、後からサインインしても切り替わらない
- そのログオンには Kerberos のチケットが無く（`klist` が 0 件）、`net use` の接続も無い。資格情報マネージャー
  （`cmdkey /list`）には NAS の資格情報があるが、S4U のログオンはそれを使えない。NAS の共有フォルダの UNC への
  `Test-Path` は False、445 番ポートへは届く
- 結論: S4U にはネットワーク資格情報が無い、という §4 の想定どおりで、WSL から呼ぶ Windows のプログラムも同じログオンで動くため、
  UNC・drvfs 経由の NAS は届かない

確かめていない: S4U 以外のログオンの種類で WSL を起こした場合の比較（このマシンでは再起動を伴うため）。S4U のログオンで
起きた WSL でも、LogonType Interactive の一時タスクを登録して走らせ、その中で Windows の `ruby.exe` から登録ツールを動かすと
NAS の保存先に届いて登録が通った（計画書 DOC-2611230305 の実測。人間がサインインしている間）。

### 影響を受ける処理の洗い出し（このマシンの `$HOME` 配下を読み取りだけで探した）

WSL から Windows のプログラム（`*.exe`）を呼び、NAS を UNC で使う処理:

- 別リポの学習ツールの NAS 転送（`robocopy.exe` で送り、`powershell.exe` で読み戻す）
- 同じ学習ツールが、モデルを公開する手順で Windows の `ruby.exe` 経由で呼ぶ登録ツール（保存先は NAS 上のフォルダ）
- 画像生成ツールの Windows 版 CLI を WSL から呼ぶ経路（NAS を使う設定のとき）

ほかの `*.exe` 呼び出し（`taskkill.exe`・`cmd.exe /c start`・GPU アプリの起動）は NAS を使わないので影響しない。
このリポの `bin/`・`shared/`・`skills/` には、NAS を Windows 経由で使う処理は無い。

### 直し方の案と人間の選択

| 案 | 内容 | 判断 |
|---|---|---|
| **1. WSL の cifs 経由のパスで渡す** | S4U のまま。WSL の中の cifs マウントを、Windows のプログラムに `wslpath -w` のパス（`\\wsl.localhost\<ディストロ>\...`）で渡す | **人間が選択。** NAS の資格情報は `/etc/nas-credentials`（WSL の中、root 600）だけに置かれ、S4U を選んだ理由（秘密をマシンの外にも中にも新しく置かない）と衝突しない。人間の作業が要らない |
| 2. Interactive の一時タスク経由 | NAS を使う Windows 側の処理だけ、Interactive の一時タスクで走らせる | 登録が通った実測はあるが、サインインが無いときに動かない見込み・出力と終了コードの受け渡し・登録に管理者が要るかが未確認で、ラッパーの追加も要る |
| 3. タスクの方式を変える | §4 の B・C、またはパスワード保存の通常ログオン | NAS の資格情報は使えるが、パスワードがマシンに残り、S4U を選んだ理由と衝突する |
| 4. サインイン後に WSL を起こし直す | `wsl --shutdown` して Interactive のログオンで起こし直す | 動いている会話と学習のキューが全部止まる。最終手段 |

案 1 の確かめた範囲: S4U のログオンの WSL から、`/mnt/nas`（cifs）を Windows 側のパス（`\\wsl.localhost\<ディストロ>\mnt\nas`）で
`Test-Path` と一覧取得ができた（資格情報なしで通る）。**確かめていない範囲:** その経路での `robocopy.exe` /
`ruby.exe` の書き込み・大容量の転送の速度、サインインしない本物の再起動後の確認。別リポの側は UNC 前提のコードを持つので、
そちらを案 1 に合わせる直しは別の作業（この傘では行わず、傘の司令官が人間に相談する）。

### `rebootctl` に入れたもの

`rebootctl status [--json]` に、NAS の確認を足した。確認先は環境ごとに違うので設定から読み、既定値を持たない
（`REBOOTCTL_NAS_MOUNT`: WSL の中のマウント先、`REBOOTCTL_NAS_UNC`: Windows から見た共有フォルダ）。未設定の確認は
飛ばし（`skipped`）、確認する道具が使えないときは「届かない」でなく「確認できなかった」（JSON は null）と出す。
次の3つを別々に出す: (1) WSL の中のマウントが生きているか、(2) Windows のプログラムから UNC に届くか、
(3) Windows のプログラムから WSL のマウント経由のパスに届くか。サインインしない再起動のあとは、(2) が届かず (3) が届くのが
想定どおりの形になる。

### 未確認（人間が叩く）

§6 の実験に加えて: サインインしないまま再起動し、起きた WSL で `rebootctl status` の NAS の3つが
（マウントが生きている・UNC は届かない・WSL 経由は届く）になること、案 1 に合わせた別リポの処理が通ること。

## 8. 起動時の net use で NAS に UNC で直接届かせる（§7 の案 1 の取り下げ。傘 `reboot-nas-netuse`）

### 取り下げた理由

§7 の案 1 は、案の比較表に「S4U のログオンの中で資格情報を付けて `net use` する」案を入れず、案 1 の性能（9P 経由の
転送速度）を「確かめていない範囲」に置いたまま選んでいた。入れてみると、`\\wsl.localhost\...` 経由の NAS の読み書きは
大きく遅く、人間の作業をかえって妨げた。性能を落とさないことは必須条件であり、経路は再起動対策より前と同じ
「Windows から UNC で直接」に戻す。

### 採った案

S4U の起動時タスクのまま、**タスクの操作を1つの `wsl.exe -u root` にし、その中で root が `/etc/nas-credentials`（既存、root 600）の
資格情報で `net use \\<ホスト>\<共有>` を張り、同じ起動の中でユーザーに切り替えて今までの `boot --hold --once-per-boot` を走らせる。**
`net use` の接続はログオンセッションごとなので、同じ起動の中で呼ぶ Windows のプログラム（`robocopy.exe` `ruby.exe`
`powershell.exe`）にも効く。S4U を選んだ理由（秘密をマシンの外にも中にも新しく置かない）と衝突しない: 新しく保存する秘密は無い。

- 入口は `rebootctl netuse-boot //<ホスト>/<共有> <ユーザー名> [boot の引数...]`（root で呼ぶ）。`rebootctl setup` が
  `REBOOTCTL_NAS_UNC` を読み、登録コマンドへ埋め込む（タスクは静的で、起動時に環境変数は読めない）。未設定なら今までの形
  （`net use` なし）を表示し、その旨を出す。UNC は `wsl.exe` の引数でバックスラッシュが壊れないよう `/` 区切りで渡し、
  `netuse` が `\\` に戻す。`net use` だけを呼ぶ `rebootctl netuse <UNC>` もある（`netuse-boot` が中で呼ぶ）
- ホスト名は資格情報マネージャーと同じ短い名前（`.local` 無し）を使う。名前が違うと資格情報が当たらない（実測）
- **パスワードの渡し方:** `net.exe use <UNC> * /user:<名前>` の標準入力へ渡す方法は、このマシンの S4U のタスクでは通らなかったので、
  実測の方法（引数に載せる）に決めた。実行のたびに両方を試す形にはしない（標準入力と関係ない失敗でも引数で渡し直し、
  得るものが無いまま引数に載せるため）。引数に載るのは `net.exe` が動いているあいだ（上限30秒）だけで、同じログオンの
  プロセス一覧から見えうる。ログ・`boot.log`・コマンドの出力・タスクの登録内容には出さない
- ログ（`boot.log`）には終了コードと、パスワードを伏せた `net.exe` の出力だけを書く。失敗しても、既に張ってあっても、
  `netuse` は 0 で終わり、続けて `boot` を呼ぶ（Herdr の復帰を止めない。冪等）。タスクの実行ごとに（繰り返しのトリガーでも）張り直す
- **操作を1つにした理由（実測）:** 当初は `net use` と `boot` を、タスクに並べた2つの操作（`wsl.exe -u root ...` →
  `wsl.exe -- bash -lc ...`）にしたが、2つ目からは UNC に届かなかった（`Test-Path` が False）。操作ごとに `wsl.exe` の起動が
  別で、接続が共有されなかったとみられる（原因そのものは切り分けていない）。`net use` を Windows のプログラムを呼ぶのと
  同じ `wsl.exe` の起動の中で張る必要がある。トリガー・IgnoreNew・`--once-per-boot` は #247 の形のまま変えない
- ユーザーへの切り替えは `runuser -u <ユーザー> -- env HOME=... USER=... LOGNAME=... SHELL=<ユーザーのログインシェル> bash -lc '...boot...'`。`su -` / `runuser -l` は
  環境を捨てるので使わない（`WSL_INTEROP` が落ちて、`.exe` の呼び出しが別の口へ行く）。`runuser -u` は環境を引き継ぐ
  ただし引き継ぐ環境のうち、root のログオンの `XDG_RUNTIME_DIR` / `DBUS_SESSION_BUS_ADDRESS`（`/run/user/0`）はユーザーに使えず、
  Herdr 配下のペインが root のセッションバスを指したままになる。そのため `env` で、ユーザーの `/run/user/<uid>` が書き込めるときは
  そこへ置き換え（バスのソケットがあるときだけ `DBUS_SESSION_BUS_ADDRESS` も置き換え）、無いときは2つとも外す。
  確かめた範囲: 自動テストで、`runuser` をスタブにし `/run/user` の場所を `REBOOTCTL_RUN_USER_DIR` で差し替えて、3つの分岐（無い→両方外す／ソケット無し→`XDG_RUNTIME_DIR` だけ置き換え／ソケット有り→両方置き換え）で `boot` まで届き、root の値が残らないこと。`env` の `-u` は代入より前に並べる（後ろに置くと `-u` がコマンド名と読まれて 127 になる）。S4U で root だけが起きたときに `/run/user/<uid>` が作られているかは未確認で、
  マージ後の本番の登録のあとに `boot.log` と Herdr 配下のペインの `XDG_RUNTIME_DIR` で見る
- `SHELL` も `runuser -u` は直さず、root の `/bin/bash` が `herdr server` に渡って、その配下のペインがすべて bash で開いていた
  （`.zshrc` が読まれない）。そのため `env` で、切り替え先ユーザーの passwd の7列目（ログインシェル）を `SHELL` として渡す。
  7列目が空なら passwd(5) の扱いに合わせて `/bin/sh`。切り替え方式（`su -` / `runuser -l` を使わないこと）は変えない。
  `netuse-boot` を経由しない操作（`wsl.exe -- bash -lc ...`）は wsl.exe がユーザーのログインシェルを `SHELL` に入れるので
  直す必要は無い（実測: `wsl.exe -d <distro> -- printenv SHELL` はユーザーのログインシェル、`-u root` を付けると `/bin/bash`）。
  確かめた範囲: 自動テストで、root 側の `SHELL` を別の値にしても `boot` にはユーザーのログインシェルが届くこと。
  再起動後の Herdr のペインが zsh で開くかは実機で見る
- root の側が `boot.log` やその置き場を root の持ち物として作らないよう、無いときは `$HOME` の持ち主に合わせて作る
- #247 の「起動時の差し込み口」に乗せる案は、ユーザー権限で動き `/etc/nas-credentials`（root 600）を読めないので採らない。
  `sudoers` の変更で root の `netuse` をユーザーから呼べるようにする案も、人間がやるシステムの変更が要るので採らない
- root が、ユーザーが書ける `~/bin/rebootctl`（配布実体への symlink）を実行する。WSL ではユーザーは `wsl.exe -u root` で
  いつでも root になれるので、これは権限の昇格にならない

### 退けた案

- パスワードを保存するタスク（LogonType Password）・自動ログオン: 人間が退けた。サインインは Microsoft アカウントと見られ、
  保存したパスワードは管理者権限で平文に戻せる
- 資格情報マネージャーへの追加（`cmdkey /add`）: 新しく秘密を置くことに当たる

### 実測（2026-11-24、このマシンの WSL2。一時的な S4U のタスクで）

`net use` の前は UNC への `Test-Path` が False（再起動後と同じ症状）。`/etc/nas-credentials` の資格情報で張ると True になり、
256MB のファイルを `robocopy.exe` で NAS へ書いて 5.0 秒（1回）。基準（同じ 256MB を Interactive のログオンから同じ UNC へ）は
4.7 秒（2回とも）で、差は誤差の範囲。root として `/etc/nas-credentials` を読め、`net.exe` の相互運用も動いた。

### 管制の会話の起こし場所

管制の会話（`control-tower`）は `$HOME` で起こしていたが、Claude Code はホームディレクトリのフォルダの信頼を保存しないため、
起動のたびに信頼の確認で止まっていた。専用のフォルダ `${XDG_STATE_HOME:-~/.local/state}/reboot-recovery/control`
（`REBOOTCTL_CONTROL_DIR` で差し替え）で起こす。信頼は人間が最初に1回、そのフォルダで `claude` を開いて承認する
（`rebootctl` は Claude Code の設定ファイルを書き換えない）。Herdr が前の起動から復元した管制の会話が `$HOME` のままの場合は、
そのまま使う（`rebootctl` は作業フォルダを見ず、作り直さない）。信頼の確認で止まるなら、人間が一度そのワークスペースを
閉じる（次の `boot` が専用のフォルダで作り直す）。

### 未確認の範囲

- 2026-11-24 の実機確認（一時の S4U タスク、操作1つ: root で `netuse-boot` → ユーザーへ切り替え → 確認）: ユーザーに切り替えた側で、
  そのまま呼んだ場合も `setsid nohup` で切り離した子から呼んだ場合も、UNC への `Test-Path` が True。16MB を `robocopy.exe` で
  NAS へ書くのに 0.64〜0.74 秒（出力を抑えたので、コピー成否そのものはコードで見ていない）。`net use` は引数渡しで張れた。
  なお操作を2つに分けた形は届かなかった（上記）
- **Herdr のサーバが呼ぶ Windows のプログラムが同じ口を通るか**: 切り離した子（Herdr のサーバの系統の代わり）では通ったが、
  実際の Herdr のサーバからの呼び出しは確かめていない
- 256MB の転送時間は、実機の本番の形での測り直しをしていない（上の「実測」の値は別の一時タスクのもの）
- サインインしない本物の再起動での通し（傘の最終 PR の後に人間が確かめる）
