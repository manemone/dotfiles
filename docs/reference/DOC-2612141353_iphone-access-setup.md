# iPhone からの操作の導入と停止

Herdr で動くエージェントの会話を、iPhone の Heeler から見て承認するための手順。前提は Windows の WSL2（`networkingMode=mirrored`、
systemd 有効）と、ターミナル版の Herdr。経路の理由とリスクは ADR DOC-2612141353-a を参照。

**機器名・tailnet 名・IP アドレス・ペアリングのコード・鍵は、リポジトリやスクリーンショットに載せない。**

## 導入

1. **WSL: `sshd` をループバックだけで入れる。** 設定を先に置く（置かずに入れると 22番で起動しようとして失敗する）

   ```sh
   sudo mkdir -p /etc/ssh/sshd_config.d &&
   printf 'Port 2222\nListenAddress 127.0.0.1\nPasswordAuthentication no\nKbdInteractiveAuthentication no\nPermitRootLogin no\n' | sudo tee /etc/ssh/sshd_config.d/10-heeler.conf &&
   sudo apt update && sudo apt install openssh-server
   ```

   `ss -tln | grep 2222` で、待ち受けが `127.0.0.1:2222` だけなことを確かめる。

2. **Windows: Tailscale を入れてログインする。** ログインに使うアカウントは2段階認証を有効にする。WSL には入れない
   Tailscale は Windows に全ポートの受信許可の規則を足すので、tailnet の機器からは 2222番以外にも届く。
   絞る場合は、管理画面の Access controls で、既定の「全部許可」の規則を外し、iPhone からこのマシンへは `tcp:2222` だけを
   許可する（ほかの機器どうしの通信で要るものは、別の規則として残す。この絞り込みは試していない）
3. **PowerShell: 2222番を転送する。** 入れる前から開いていた窓では、フルパスで打つ

   ```powershell
   & "C:\Program Files\Tailscale\tailscale.exe" serve --bg --tcp=2222 tcp://127.0.0.1:2222
   ```

4. **Heeler のプラグインを入れる。** コミットを指定し、`--yes` は付けない。新しいコミットにするときは、先に差分を読む

   ```sh
   herdr plugin install ZingerLittleBee/Heeler --ref 6fe837bd9c2fdc470bc35c1339f960df050e575c
   ```

5. **ペアリングで使うポートとアドレスを指定する。** `herdr plugin config-dir heeler` のディレクトリに `pair.json` を置く

   ```json
   {"ssh_port": 2222, "addresses": ["<このマシンの Tailscale の IPv4>"]}
   ```

6. **iPhone:** 「Tailscale」（公式）と「Heeler: Agent Console」を入れ、Tailscale に同じアカウントでログインしてオンにする。
   QR のペアリングはアプリに内蔵の Tailscale を通らないので、公式アプリが要る
7. **ペアリング:** `herdr plugin action invoke heeler.pair` を打ち、Tailscale のアドレスだけにチェックを入れて Enter、
   QR を Heeler で読む。コードは120秒で切れる。**通知はオンにしない**

## 使い方

- 「エージェント」タブで会話を開き、右上の吹き出し（Show Chat）で Chat 表示にすると、承認をボタンで返せる会話がある
- ボタンが出ないときは、端末の表示でキー操作する

## 止める

経路だけを止めるなら 1、全部止めるなら 1〜3。

1. PowerShell: `& "C:\Program Files\Tailscale\tailscale.exe" serve reset`（`serve` の設定が全部消える）
2. WSL: `sudo systemctl disable --now ssh.socket ssh.service`
3. WSL: `herdr plugin disable heeler`

**2 を行っても、すでに張られている SSH 接続は残る**（Ubuntu の `ssh.service` は `KillMode=process`）。2 の後に
`sudo ss -tnp state established '( sport = :2222 )'` で残った接続を確かめ、表示された `sshd` の PID を `sudo kill <PID>` で
終了する。もう一度打って、何も出ないことを確かめる。接続の中から切り離して起動したプロセスは、これでは止まらない。

## 取り外す

1. 上の「止める」を行う
2. `herdr plugin uninstall heeler` のあと、`~/.config/herdr/plugins/config/heeler` と `~/.local/state/herdr/plugins/heeler` を消す
3. `~/.ssh/authorized_keys` から、コメントが `heeler` の行と `herdr-pairing:` を含む行を手で消す
4. `sudo apt purge openssh-server` と `sudo rm /etc/ssh/sshd_config.d/10-heeler.conf`
5. Windows の Tailscale と、iPhone の2つのアプリを消す。Tailscale の管理画面で端末を削除する

## iPhone を失くしたとき

1. **Tailscale の管理画面（別の端末のブラウザ）で、iPhone の端末を削除する。** Heeler に内蔵の Tailscale で登録した端末が
   あれば、それも削除する。これで新しい接続は届かなくなる
2. このマシンで、上の「止める」の 1 と 2 を行い、残った接続も切る
3. `~/.ssh/authorized_keys` から、コメントが `heeler` の行を消す
4. 失くしてから止めるまでのログインを `journalctl -u ssh.service` で確かめる。身に覚えのないログインがあれば、
   `authorized_keys` は `heeler` の行だけでなく全部の行を見直し、見覚えのないプロセスも確かめる
5. iPhone の「探す」で紛失モードにし、Tailscale のログインに使うアカウントのパスワードと2段階認証を確認する
