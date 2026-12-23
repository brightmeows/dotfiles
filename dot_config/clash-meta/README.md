# clash-meta（mihomo）配置

本目录管理 [mihomo](https://github.com/MetaCubeX/mihomo)（即 clash-meta）的 tun 全局透明代理配置，采用“配置归仓库、服务归系统”的分层设计。

## 文件清单

| 文件 | 归属 | 职责 |
|---|---|---|
| `config.yaml.tmpl` | chezmoi 模板 | 渲染为 `~/.config/clash-meta/config.yaml`，含订阅注入逻辑 |
| `.fragments/` | 共享片段（不部署） | 规则主体（rule-providers / 静态规则行）与公共 DNS 上游 |
| `party-override.yaml.tmpl` | 壳模板（不部署） | Clash Party / Verge Rev 覆写壳，组结构与主配置一致，共享规则片段与公共 DNS 上游 |
| `party-override.yaml` | 生成物（进仓库，不部署） | 壳生成产物，GitHub raw URL 供其他设备导入 |
| `gen-party-override.sh` | 仓库内脚本（不部署） | 渲染壳模板 → 生成物；`--check` 供 pre-commit 校验 |
| `deploy.sh` | 手动 sudo 脚本 | 把渲染产物搬运到 `/etc/clash-meta/` 并重载服务 |
| `README.md` | 文档 | 本文件 |

模板源文件不含订阅明文，可安全进 git；渲染产物含明文订阅 URL，仅落在 `$HOME`，不进 git。覆写壳的机制与导入方法见 [docs/party-override.md](docs/party-override.md)。

## 订阅管理

订阅来自 `~/.env_self` 中以 `_SUBSCRIPTION` 结尾的环境变量。模板渲染时筛选**变量名以 `_SUBSCRIPTION` 结尾、值非空、且为合法 `http://` 或 `https://` URL** 的条目，为每个生成一个 `proxy-providers` 条目。

约定示例：

```bash
# ~/.env_self
AKKCLOUD_SUBSCRIPTION=https://example.com/link/xxx?sub=3
AKKCLOUD_VLESS_SUBSCRIPTION=https://example.com/link/xxx?sub=5
PEIQIANJICHANG_SUBSCRIPTION=   # 空值会被自动跳过
```

- provider 名 = 变量名去掉 `_SUBSCRIPTION` 后缀（如 `AKKCLOUD`、`AKKCLOUD_VLESS`）
- 节点缓存路径 = `./proxy_provider/<name 小写>.yaml`（相对 mihomo 工作目录 `/var/lib/clash-meta`）
- 信息类假节点（“剩余流量：xxx”“套餐到期：xxx”等）由 provider 层 `exclude-filter` 统一剔除，不出现在任何策略组
- `proxy-groups` 无需手动改：各组的节点池用 `include-all: true` 自动汇入全部 provider 节点

## 策略组与节点选择

策略组只按目标域名划分，节点池平铺，不设订阅级或地区分组，共 8 个组：

| 组 | 类型 | 说明 |
|---|---|---|
| `🚀 节点选择` | select | 全部规则的默认出口：`⚡ 自动选择`、DIRECT，加 `include-all` 平铺的全部节点 |
| `⚡ 自动选择` | url-test | 唯一的自动组，全部节点里延迟最低者（tolerance 100ms 抑制切换抖动）；与 provider 健康检查共用 gstatic 测试 URL，不产生额外探测流量 |
| `🤖 AI`、`✈️ Telegram`、`🎬 流媒体与下载` | select | 域名分流组，默认跟随 `🚀 节点选择`，可直接指定具体节点 |
| `🎮 Steam 下载` | select | 首项 DIRECT 作默认出口，承接 Steam 内容下载、国内 CDN 与连接调度，直连不耗机场流量 |
| `🎮 Steam` | select | 默认跟随 `🚀 节点选择`，承接 Steam 商店、社区与静态资源 |
| `🎵 BOF` | select | 首项 DIRECT 作默认出口，承接 BOF 会场与 manbow 谱面站 |

没有历史选择时 `🚀 节点选择` 默认落 `⚡ 自动选择`，手动选过节点后选择随 `profile.store-selected` 持久化。节点列表按订阅分段、段内保持订阅顺序，同一地区可能分散在多段，按地区找节点用面板的搜索或排序。

**固定优先节点（fixed）**：在面板（metacubexd）对 `⚡ 自动选择` 点选某个节点即固定，固定节点存活期间一直使用，故障自动回退延迟择优，恢复后自动切回；再点一次或对组执行测速可解除。fixed 是组级共享状态，会影响所有选中 `⚡ 自动选择` 的组。对应规则集见 `.fragments/rules.part.yaml`。

## 部署步骤

```bash
# 1. 仓库内改配置 / 改订阅后，渲染到 ~/.config/clash-meta/
chezmoi apply

# 2. （可选）本地非 root 预检配置语法
mihomo -t -d /tmp -f ~/.config/clash-meta/config.yaml

# 3. 系统侧部署（写 /etc、enable 服务、配 firewalld）
sudo bash ~/.config/clash-meta/deploy.sh
```

`deploy.sh` 内部流程：root 检查 → `mihomo -t` 语法校验 → `install -m644` 到 `/etc/clash-meta/config.yaml` → `systemctl enable --now clash-meta` → firewalld 放行 `mihomo` 接口（best-effort）。

## 日常维护

改配置或增删订阅后的标准流程：

```bash
chezmoi diff        # 预览差异
chezmoi apply       # 渲染
sudo bash ~/.config/clash-meta/deploy.sh   # 部署 + 重载
```

改规则主体（`.fragments/` 片段）或任一模板的策略组后，需重新生成覆写壳并提交：

```bash
bash dot_config/clash-meta/gen-party-override.sh   # 重新生成 party-override.yaml
git add -A && git commit   # 忘跑生成时 pre-commit 的 --check 会拦下
```

## 管理面板

metacubexd 由 mihomo `external-ui` 本地托管（首次启动自动从 GitHub 下载到 `/var/lib/clash-meta/ui`）。
`external-controller` 监听 9090（与 metacubexd 默认后端一致，免手动填），浏览器按 RFC 6761 将 `clash.localhost` 自动解析为 127.0.0.1，无需 `hosts` / `/etc/hosts`：

- 面板：`http://clash.localhost:9090/ui/metacubexd/`（`external-ui-name` 决定子路径）
- 直连：`http://127.0.0.1:9090/ui/metacubexd/`

手动更新面板：`curl -X POST http://127.0.0.1:9090/upgrade/ui`

> `external-controller` 端口与 `external-ui` serve 在 mihomo **启动时**绑定，payload 热加载不触发；改这两项后需 `deploy.sh` 重启生效。

## 已知约束

本配置针对 Fedora Kinoite（原子化系统）调校，部署时需注意以下几点。

### TUN 生效验证

部署后确认 tun 真正接管流量（deploy.sh 末尾已自动验证，以下供人工复查；曾因 auto-redirect 冲突导致 tun 静默失败，mihomo 进程仍 active 极具迷惑性）：

```bash
ip -br link | grep mihomo                      # 应出现 mihomo 接口
ip route show table 2022 | head -3             # 应有 0.0.0.0/1、128.0.0.0/1
curl -s https://www.cloudflare.com/cdn-cgi/trace | grep ^ip=  # 节点 IP（非本地运营商）
journalctl -u clash-meta -n 30 | grep "Tun adapter listening"  # 应有该日志
```

任一项缺失即 tun 未生效，查 `journalctl -u clash-meta | grep -i error`。

### 本地网络直连

`tun.route-exclude-address` 已排除全部本地网段，确保局域网通信、设备发现、组播**不走代理**：

- 私有段：`10.0.0.0/8`、`172.16.0.0/12`、`192.168.0.0/16`
- loopback：`127.0.0.0/8`
- link-local（mDNS/SSDP/zeroconf）：`169.254.0.0/16`
- 组播（mDNS/SSDP/IGMP）：`224.0.0.0/4`
- IPv6 对应段：`fc00::/7`、`fe80::/10`、`ff00::/8`

验证：`ip route get 169.254.1.1` 应走物理网卡（如 `wlp1s0`）而非 `mihomo`。

### IPv6

顶层 `ipv6` 开启，只放行 mihomo 自身的 IPv6：连节点与直连目标在 IPv4 不通时回退 IPv6，`default-nameserver` 带 IPv6 引导地址。对应用仍不下发 AAAA（`dns.ipv6` 为 false），走的是和纯 IPv4 相同的 fake-ip 路径。

家里 IPv4 偶尔拿不到地址而 IPv6 正常时：IPv6 双栈节点可连，url-test 自动跳过连不上的纯 IPv4 节点；国内双栈站点可直连，纯 IPv4 的国内站点不通，应急可临时切 `mode: global` 让它们也走节点，IPv4 恢复后切回。各开关的分工见 `AGENTS.md`。

### allow-lan

`allow-lan: false`（关闭局域网入站）。桌面单机 TUN 透明代理无需给其它设备当代理网关，关闭可减少攻击面。若后期需为局域网其他设备提供代理服务，改回 `true` 并确认 `external-controller` 监听地址绑定正确。

### SSH 直连

所有 22 端口流量走 DIRECT 直连，不走代理节点。

**原因**：机场节点普遍在服务器端封锁出站 22 端口（`iptables ... --dport 22 -j DROP`），防止用户通过 SSH 动态转发（`ssh -D`）把节点变成免费 SOCKS 代理跳板。SSH 走代理必然超时，表现为 `git push` / `git pull`（SSH 方式）、`ssh` 远程登录卡住无响应。

**规则设计**：用一条 `DST-PORT,22,DIRECT` 覆盖所有 SSH 目标（GitHub、Codeberg、自建仓库等），无需逐域名添加规则。

**fake-ip-filter 配合**：常用 Git 托管域名（`+.github.com`、`+.githubusercontent.com`、
`+.codeberg.org`、`+.gitlab.com`）已加入 `dns.fake-ip-filter`（blacklist 模式），
这些域名直接返回真实 IP 而非 fake-ip。作用是 fake-ip 模式下 DST-PORT,22,DIRECT
时无需反查 fake-ip→域名，消除 SSH 首连抖动。

**影响范围**：

| 连接方式 | 端口 | 走向 | 是否受机场封 22 影响 |
|---------|------|------|-------------------|
| SSH（`git@github.com:...`、`ssh user@host`） | 22 | DIRECT 直连 | 否（绕过代理） |
| HTTPS（`https://github.com/...`） | 443 | 代理节点 | 否（443 不封） |

### DNS 与 systemd-resolved

参考配置原带的 `dns.listen: 0.0.0.0:53` 会与系统默认运行的 `systemd-resolved`（占用 `127.0.0.53/54:53`）冲突。本模板已**注释掉 `dns.listen`**，改由 `tun.dns-hijack: any:53` 在 tun 层接管 DNS 解析，二者各司其职，无需关闭 resolved。

### firewalld

系统默认启用 firewalld（nftables backend）。**实测 `auto-redirect: true` 会与之冲突**：
auto-redirect 用 nftables 在 output 链重定向流量，创建规则时 netlink 返回 EEXIST（`file exists`），
导致 TUN listening 失败、tun 接口从未创建。
本配置已关闭 `auto-redirect`，仅靠 `auto-route`（路由表 2022 + ip rule），
纯路由表方式不碰 nftables，与 firewalld 真正独立共存。

`deploy.sh` 会把 `mihomo` tun 接口置入 `trusted` zone 放行流量（best-effort）。

### 防火墙（Arch/Omarchy：ufw）

本机（Omarchy/Arch）防火墙是 ufw（iptables-nft 后端），INPUT 默认拒绝。sing-tun `system`/`mixed`
栈的 TCP 走 NAT 回注（改写后经 INPUT 交内核 TCP 栈完成握手），必须放行 tun 接口入站，否则全部 TCP
静默超时（含境内直连）、`/connections` 无连接、无日志。放行由 `deploy.sh` 自动完成：ufw 分支
`allow in on mihomo`（幂等，持久化于 `/etc/ufw/user.rules`），部署末尾并自动 curl 验证数据路径。
Fedora firewalld 机器走 trusted zone 分支，行为对称。**绕过 deploy.sh 裸改防火墙规则是踩坑高发区**：
ufw 重装/规则重置后必须重跑 deploy.sh。

### 开机竞态（Arch：mihomo.service drop-in）

mihomo 早于 NetworkManager DHCP 约 3s 启动，TUN monitor 报 `default interface lost`，随后自愈。
Omarchy mask 了 wait-online，unit 的 `After=network-online.target` 形同虚设。本机已加
`/etc/systemd/system/mihomo.service.d/override.conf`（机器本地配置，不入仓库，换机需重建）：

```ini
[Service]
ExecStart=
ExecStart=/usr/bin/sh -c 'i=0; while [ -z "$(ip route show default; ip -6 route show default)" ] && [ $i -lt 60 ]; do sleep 0.5; i=$((i+1)); done; exec /usr/bin/mihomo -d /etc/mihomo'
```

等待不能放在 `ExecStartPre`：`mihomo.service` 被 `multi-user.target` Wants，target 会隐式等它启动完成，
最长 30s 的等待会阻塞 `multi-user.target`，连带推迟 `After=multi-user.target` 的 `power-profiles-daemon.service`；
`omarchy-shell` 的 battery 服务初始化 PowerProfiles 时等 D-Bus 激活，卡满 25s 默认超时，表现为开机后二三十秒卡住。
放进 `ExecStart` 包装后，`Type=simple` 在包装进程启动时即把服务标记为 active，`multi-user.target` 不再被阻塞；
包装内 IPv4 或 IPv6 任一默认路由就绪即启动 mihomo，最长等 30s，超时照常启动并靠 mihomo 自身 monitor 兜底。

### SELinux

mihomo 二进制为 `bin_t`、无专属 SELinux 策略，运行于 `unconfined_service_t`（放行域），正常情况下不会被拦截。若启动后功能异常，先查 AVC：

```bash
sudo ausearch -m AVC -ts recent | grep -i clash
```

若有 denial，可用 `audit2allow` 生成补丁策略或临时 `sudo setenforce 0` 排查（排查后务必 `setenforce 1` 恢复）。

### 不可变系统路径

- `/etc/clash-meta/`：可写（rpm-ostree 三路合并），用户新建文件升级时保留
- `/var/lib/clash-meta/`：可写，mihomo 工作目录
- `/usr/lib/systemd/system/`：只读，unit 定制走 `/etc/systemd/system/clash-meta.service.d/*.conf` drop-in

## 参考

- 配置主体搬运自 [MiyakoMeow/nixos-config](https://github.com/MiyakoMeow/nixos-config/blob/main/modules-physical/proxy-mihomo/mihomo.yaml)，针对 Kinoite + 环境变量订阅做了适配
- 规则集来自 [Sukka/Surge](https://ruleset.skk.moe/)
- mihomo 官方文档：<https://wiki.metacubex.one/>
