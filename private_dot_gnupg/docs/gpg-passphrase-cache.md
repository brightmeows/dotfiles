# GPG passphrase 的 GNOME Keyring 外置缓存

2026-12-30 排查结论：Omarchy 本机 `git commit` 签名不弹密码，不是密钥没有 passphrase，而是 `pinentry-gnome3` 把口令存进 GNOME Keyring（libsecret 外置缓存）并在每次请求时自动取回；`gpg-agent.conf` 的 24 小时内存缓存只是第二层。Windows 工作机没有这层，仍每天首次签名弹一次（见 [docs/windows/工作机gpg-卸载scoop-gpg改用git自带.md](../../docs/windows/工作机gpg-卸载scoop-gpg改用git自带.md)）。

## 判定链

- 私钥有非空 passphrase：`~/.gnupg/private-keys-v1.d/*.key` 为 `(protected-private-key ... (protected openpgp-s2k3-ocb-aes ...))` 加密形式；无口令密钥存为 `(private-key ...)` 明文结构。
- GNOME Keyring 持久条目（创建于 2026-08-29 23:56:13，密钥文件创建于 23:14:40，晚约 42 分钟）：
  - label：`GnuPG: n/249601F17D4BCBBD119373A040667562250662FC`
  - attributes：`xdg:schema=org.gnupg.Passphrase`、`keygrip=n/249601F17D4BCBBD119373A040667562250662FC`、`stored-by=GnuPG Pinentry`
  - 存储：`~/.local/share/keyrings/Default_keyring.keyring`（文件 600，目录 700）
- 机制链：
  1. `/usr/bin/pinentry` 是 pinentry 包的包装脚本；Hyprland（`XDG_CURRENT_DESKTOP=Hyprland`）下按 `gnome3 → gtk → qt → curses → tty` 顺序选择可用后端，实际命中 `pinentry-gnome3`。
  2. `pinentry-gnome3` 内置 libsecret 外置口令缓存（二进制含 `allow-external-password-cache`、`PASSWORD_FROM_CACHE`、`secret_password_store_sync`）。
  3. `gpg-agent` 默认允许外置缓存：`gpgconf --list-options gpg-agent` 的 `no-allow-external-cache` 为 0；首次输入后由 pinentry 存入 Secret Service。
  4. 之后每次请求口令，即使 gpg-agent 内存缓存未命中，也会落到 pinentry-gnome3 自动 lookup 返回，不弹窗。
  5. 登录 PAM（`/etc/pam.d/omarchy-login`）挂 `pam_gnome_keyring`，随登录解锁 Keyring；重启/登出后同样自动取回。
- 结果：首次输入后实际永久免输（只要 Keyring 能解锁）。`gpg-connect-agent 'keyinfo --list'` 的 `cached=1` 只证明内存缓存命中，不能反推密钥无口令。

## 安全边界

- 离线：私钥与 Keyring 文件均加密，权限 600/700；拿到磁盘还需登录凭据或口令。
- 会话内：登录即自动解锁 Keyring，任何同用户进程都可经 Secret Service 查询 `org.gnupg.Passphrase` 取回口令，或让 gpg-agent 静默签名。GPG passphrase 不再是独立于登录密码的第二道门，安全性大致等同浏览器保存的密码。
- 现状为便利优先的取舍，不改配置即可保持。若要恢复每次弹窗：`private_dot_gnupg/gpg-agent.conf` 加 `no-allow-external-cache`，删掉 Keyring 里 `GnuPG: n/<keygrip>` 条目，必要时缩短 TTL；删前确认记得原口令。

## 验证

只查条目元数据，不打印 secret 值：

```bash
python3 - <<'PY'
import gi
gi.require_version("Secret", "1")
from gi.repository import Secret

svc = Secret.Service.get_sync(Secret.ServiceFlags.LOAD_COLLECTIONS, None)
for c in svc.get_collections():
    for item in c.get_items():
        if item.get_schema_name() == "org.gnupg.Passphrase":
            print(item.get_label(), item.get_attributes(), item.get_created())
PY
```

隔离验证自动取密（临时 `GNUPGHOME`，不碰主 agent 的内存缓存）：

```bash
T=$(mktemp -d); chmod 700 "$T"
cp -a ~/.gnupg/private-keys-v1.d ~/.gnupg/pubring.kbx ~/.gnupg/trustdb.gpg "$T"/
printf 'test\n' | timeout 15 env GNUPGHOME="$T" gpg \
  --pinentry-mode default --local-user F8FC85A85ACE4EA1 --detach-sign -o "$T/sig"
echo exit=$?  # 0 即无人工输入完成签名
env GNUPGHOME="$T" gpgconf --kill gpg-agent; rm -rf "$T"
```

机制侧核对：

```bash
gpgconf --list-options gpg-agent | grep -E 'no-allow-external-cache|ttl'
strings /usr/bin/pinentry-gnome3 | grep -E 'allow-external-password-cache|PASSWORD_FROM_CACHE'
```

## 关联

- `private_dot_gnupg/gpg-agent.conf`：agent 内存 TTL 24 小时；未设 `no-allow-external-cache`，外置缓存放行。
- `dot_config/lazygit/config.yml`：`git.overrideGpg: true` 的依据正是“不会弹口令”；注释已按本记录校正。
- `/usr/bin/pinentry`、`pinentry-gnome3`、`/etc/pam.d/omarchy-login` 由系统/Omarchy 提供，不归本仓库管理。
