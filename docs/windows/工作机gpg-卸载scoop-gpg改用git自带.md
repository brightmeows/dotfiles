# 卸载 scoop 版 gpg，改用 git 自带 gpg

2026-12-06 完成。Windows 工作机此前同时存在 scoop 全局 gpg 包（2.5.24）与 git 自带 gpg（2.4.9），两套 keyring 互不可见，git 签名靠显式配置绕行，裸调 gpg 行为分裂。现已卸载 scoop 包，收敛为 git 自带单一 gpg。

## 当前布局

- 系统唯一 gpg：git 自带的 `usr\bin\gpg.exe`（2.4.9，MSYS 构建），随 git 升级，无独立维护点。
- keyring：`~/.gnupg`（MSYS gpg 默认位置），ed25519 主钥加 cv25519 子钥（5ECF5B1594BDDA4C，2027-05-30 到期）。
- git 签名：`~/.gitconfig` 的 `gpg.program` 显式指向 `D:\ScoopGlobal\apps\git\current\usr\bin\gpg.exe`（current junction，git 升级自动跟随），`commit.gpgsign` 为 true。
- passphrase 缓存：`~/.gnupg/gpg-agent.conf` 设 `default-cache-ttl 86400` 与 `max-cache-ttl 86400`，每天首次签名输一次，24 小时内免输。
- `GNUPGHOME` 环境变量已撤销，默认值即正确。
- 验证：`gpg --list-secret-keys` 可见密钥；commit 后 `git log --show-signature` 出 Good signature。

## 冲突根因（卸载依据）

三个坑叠加，只修其中任何一个都留尾巴：

1. scoop gpg 包以 gpgconf.ctl 便携模式运行：bin 下的空 `gpgconf.ctl` 把 homedir 钉死在包内 `apps\gpg\<版本>\home`，`GNUPGHOME` 环境变量对它无效，且 scoop 升级重跑 post_install 时该文件会复活。
2. git 自带 gpg 是 MSYS 构建，纯 POSIX 路径语义：`GNUPGHOME` 设 Windows 风格（`C:\...`）或正斜杠（`C:/...`）都会被当相对路径拼上当前目录直接报错，只认 POSIX 风格（`/c/...`）或不设走默认 `~/.gnupg`。因此它与原生构建的 gpg 无法共用同一个环境变量值。
3. Git Bash 启动时把自家 `usr\bin` 顶到 PATH 最前，bash 裸跑 `gpg` 命中 2.4.9；原生 Windows 环境裸跑命中 scoop 2.5.24。git 本体靠 `gpg.program` 绕开，其余裸调用看到空 keyring。另有升级残留的双 gpg-agent 进程（current junction 与旧版本路径各一）。

卸载决策的支撑事实：scoop 内无其他包声明依赖 gpg；gpg 的 ssh 转发从未启用（`sshcontrol` 为空模板，`SSH_AUTH_SOCK` 未设，`ssh -T git@github.com` 用 `~/.ssh/id_ed25519` 直连成功）；git 自带 `pinentry-w32.exe` 可供弹窗输密。

## 遗留清理

卸载当时被运行中的 gpg-agent 挡下，apps 目录、系统 PATH、shims 下的 `gpg*.exe` 与 `.shim`、`scoop list` 记录曾一并残留，同日已全部清理完毕，当前无遗留。

## 升级核对点

- git 升级后：gpg-agent 从版本化路径（`apps\git\<版本>\usr\bin`）常驻，Windows 不删除运行中进程的 exe，可能钉住旧版本目录导致 scoop 清理失败。升级后跑一次 `gpgconf --kill all`。
- 将来若安装独立 GnuPG（如需要 Kleopatra）：原生 gpg 默认 home 在 `%APPDATA%\gnupg`，与 MSYS gpg 的 `~/.gnupg` 不一致，且两者对 `GNUPGHOME` 的路径风格要求相反。届时重新规划：迁移 keyring 统一到一处，或用 junction 让两个路径指向同一目录。
- passphrase 缓存策略在 `~/.gnupg/gpg-agent.conf`，调整 TTL 改那里。

## 回滚与备份

`scoop install gpg` 可随时装回，但装回后 keyring 回到其便携 home，需按上文冲突根因重新决策布局，不要直接沿用。私钥全量备份在 `~/gpg-backup-20261206/`：armor 导出的 `secret-keys-backup.asc`、`ownertrust.txt`、卸载前 home 目录整拷 `home-copy/`。
