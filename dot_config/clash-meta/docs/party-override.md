# clash-meta 覆写壳拆分：Party / Verge 系客户端共用规则包

`config.yaml.tmpl` 原本是自包含全家桶（dns / tun / sniffer / providers / groups / rules 全在一处），本机之外的其他设备用 Clash Party、Clash Verge Rev 等客户端时，这套规则体系无法复用。
2026-10 拆分后，规则体系从单一模板变为“共享事实源 + 双消费点”结构，其他设备经 GitHub raw URL 导入覆写壳即可获得同一套分流。

## 事实源架构

| 事实源 | 内容 | 消费点 |
|---|---|---|
| `dot_config/clash-meta/.fragments/rule-providers.part.yaml` | RuleSet* 锚 + rule-providers（sukkaw ruleset） | 双模板 include |
| `dot_config/clash-meta/.fragments/rules.part.yaml` | 静态规则行（SSH/RustDesk/BOF 直连 + Steam 两组分流 + RULE-SET 分流 + MATCH） | 双模板 include（两空格缩进文本碎片，拼进 `rules:` 列表） |
| `dot_config/clash-meta/.fragments/dns-upstreams.part.yaml` | 公共 DNS 上游（`default-nameserver`、`nameserver`、`proxy-server-nameserver`） | 双模板 include（两空格缩进文本碎片，拼进 `dns:` 映射） |
| `dot_config/clash-meta/party-override.yaml.tmpl` | 覆写壳：顶层开关（`ipv6`、`tcp-concurrent`）、公共 DNS 上游、组结构（顶层 / 自动 / 分流 / Steam / BOF）加共享片段 include | `gen-party-override.sh` 渲染 |
| `dot_config/clash-meta/party-override.yaml` | 生成物，进仓库 | GitHub raw URL 分发 |

改动流向：改规则集或规则行只动对应片段；改组结构要同改两个模板；改完跑 `gen-party-override.sh` 重新生成壳。pre-commit 在相关文件被暂存时运行 `gen-party-override.sh --check`，忘跑生成会被拦下。

`.fragments/` 与 `party-override.yaml` 在 `.oxfmtrc.jsonc` 排除格式化：前者是缩进敏感的文本碎片（不是完整 yaml 文档，格式化会破坏 include 拼接），后者是生成物（格式化即与模板漂移）。模板与生成物同时在 `.chezmoiignore` 排除部署，因为两个源条目映射同一目标路径，chezmoi 会报 inconsistent state。

## 壳与主配置的边界

壳含顶层 `ipv6` 与 `tcp-concurrent`、`dns` 的三个公共上游键、`proxy-groups`、`rule-providers`、`rules` 与锚定义伪键。以下内容留在主配置、不进壳，各有明确理由：

| 不进壳的内容 | 理由 |
|---|---|
| dns 的解析策略键（fake-ip、fallback、respect-rules、nameserver-policy 等） | 本机强耦合（systemd-resolved 抢 53、respect-rules 双死锁），消费端由订阅或客户端提供 |
| tun / sniffer | 本机强耦合（firewalld/ufw 回注），由客户端接管 |
| 订阅域名直连规则与 `nameserver-policy` | 消费 `~/.env_self` 的模板动态内容，且属于主配置的订阅死锁防御 |
| proxy-providers / NodeParam | 订阅注入是主配置专属逻辑，客户端有自己的订阅管理 |

组结构段在两个模板里各写一份，`DomainGroupMembers` 锚、组名、组成员、规则行与主配置逐字段一致。改组时两边同改，验证方法是比较两边渲染产物的 `proxy-groups`。

## 分发与导入

raw 地址（生成物，随 main 分支更新）：

```text
https://raw.githubusercontent.com/brightmeows/dotfiles/main/dot_config/clash-meta/party-override.yaml
```

- **Clash Party**：在“覆写”页 URL 导入，挂到目标订阅（或开全局）。
- **Clash Verge Rev**：作为全局扩展配置导入。两家对列表字段（`rules`、`proxy-groups`）均为整体替换：Party 的深度合并文档明确数组默认替换；Verge Rev v1.7+ 扩展配置的合并规则明确“列表和普通值整体替换”，机场订阅自带的 rules 与 proxy-groups 被壳完整换掉，无残留。

规则集下载（`rule-providers` 的 `proxy: 🚀 节点选择`）在壳侧同样成立：该组随壳定义，机场节点就位后规则集经代理拉取。

**导入前提**：Clash Party 保持关闭“接管 DNS”。

- Party 的合并顺序是订阅、覆写、应用受控配置，受控配置最后压上去。接管关闭时它不带 `dns`，壳里的三个上游键才会原样生效；接管打开后会被它的 DNS 面板盖掉。依据是 Party 配置工厂源码 `core/factory.ts` 与 `config/controledMihomo.ts`。
- 导入后在运行配置里核对：`ipv6` 与 `tcp-concurrent` 为 true，`dns.default-nameserver` 含 IPv6 条目。
- Verge Rev 对嵌套对象是否递归合并没有实测，换用它导入前先核对 `dns` 段没有被整段替换。

## 验证方法

```bash
# 1. 主配置回归：渲染 + 语义对比 + 语法校验
chezmoi execute-template < dot_config/clash-meta/config.yaml.tmpl > /tmp/after.yaml
python3 -c 'import yaml; assert yaml.safe_load(open("/tmp/after.yaml")) == yaml.safe_load(open("/tmp/before.yaml"))'
mihomo -t -d /tmp -f /tmp/after.yaml

# 2. 壳合法性：拼 dummy 节点基底后过 mihomo -t（壳是半份配置，不能单独 -t）
cat > /tmp/dummy.yaml << 'EOF'
mixed-port: 7890
mode: rule
proxies:
  - { name: dummy1, type: socks5, server: 127.0.0.1, port: 1080 }
EOF
cat /tmp/dummy.yaml dot_config/clash-meta/party-override.yaml > /tmp/combined.yaml
mihomo -t -d /tmp -f /tmp/combined.yaml

# 3. 生成物一致性（hook 同款命令）
bash dot_config/clash-meta/gen-party-override.sh --check
```

## 决策记录

- **标准键写法，不用 Party 特有的 `!` / `+` 修饰符**：目标客户端是 Party + Verge 系多客户端，整体替换语义两家通用；追加语法本场景用不到。
- **chezmoidata + 双模板 + 生成脚本**：复用仓库 gen-models 的“单一源 + 生成物进仓库 + pre-commit --check”既有模式；漂移面压到组循环代码本身（数据与规则全部单源）。
- **generate 物进仓库而非 chezmoi 渲染分发**：Party 从 GitHub raw 拉取，渲染产物落 `$HOME` 不进 git，无法满足分发；生成物路径与 tmpl 的渲染目标冲突时，以 ignore 排除部署解决。
- **BOF 组随壳分发**：规则行同源原则，组不进则 `bmsoffighters.net` 规则悬空；默认 DIRECT 对其他设备无害。
- **2026-12-22 移除地区数据与订阅级组，组结构两边对齐**：地区正则方案要同步维护数据文件与正则锚，已有地区漏收节点；订阅级组名依赖订阅，壳侧无法同构。节点池改为 `include-all` 平铺后两边组结构一致，`.chezmoidata/clash-meta.yaml` 与 `filters.part.yaml` 随之删除。
- **2026-12-23 IPv6 兜底收进事实源**：家里 IPv4 偶尔拿不到地址而 IPv6 正常，两台机器同一网络、同一根因，根因是引导 DNS 全是 IPv4 且 mihomo 关着 IPv6。
  顶层 `ipv6`、`tcp-concurrent` 与三个公共 DNS 上游两机共用，经壳分发；解析策略键与 tun、sniffer 仍各机自管。否决过的做法：
  - 在 Party 侧手工新建本地覆写：在事实源之外，会漂移、换机即丢。
  - 壳带整个 `dns` 段：`nameserver-policy` 依赖本机订阅域名。
  - 给应用开 IPv6 假地址：需 `dns.ipv6` 加 `fake-ip-range6`，`china_ip` 没有 IPv6 段，平时行为变化大而 IPv6-only 时增量有限。
