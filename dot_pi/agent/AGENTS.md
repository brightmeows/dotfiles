---
description: Pi agent 配置目录的维护约定
tags: [pi, mcp, settings]
---

# Pi agent 配置（面向代理）

本目录管理 Pi 的配置源：`settings.meow.json`（合并部署）、`mcp.json`（Pi 内建 MCP server 清单）、`models.json` 与 `models-dev.json`（模型配置，随仓库提交）。
部署与合并机制见仓库根 [AGENTS.md](../../AGENTS.md) 的“自动同步机制”；Pi 扩展代码已迁至独立仓库 [pi-meow-extensions](https://github.com/brightmeows/pi-meow-extensions)，其维护约定见该仓 AGENTS.md。根文件的通用约定（chezmoi 默认源目录、提交规范、中文引号）此处不重复。

## 模型配置

`models.json`（Pi 原生自定义模型）与 `models-dev.json`（models-dev 扩展编辑配置）是手编文件：

- 直接编辑本目录两份 JSON，手改后 `chezmoi apply` 部署到 `~/.pi/agent`。
- `models.json` 解析时支持 `//` 行注释与尾逗号（不支持 `/* */`）；`models-dev.json` 严格 JSON，schema 见 [pi-meow-extensions 的 models-dev README](https://github.com/brightmeows/pi-meow-extensions/tree/main/packages/models-dev)。
- models.dev 的目录数据由扩展在运行时获取（24 小时缓存），不落仓库。
- 原 TOML 单一源生成流水线已于 2026-11-08 退役（6 行 TOML 养 436 行生成器，收益比不成立），恢复方法与退役记录见 [docs/model-config-pipeline.md](docs/model-config-pipeline.md)。

## 其它文件

| 文件 | 用途 | 格式 / 解析 | 维护方式 |
|---|---|---|---|
| `settings.meow.json` | Pi 设置源 | 严格 JSON；合并脚本用 `jq`，注释与尾逗号都会解析失败 | 手改后 `chezmoi apply`，合并脚本写入 `~/.pi/agent/settings.json` |
| `mcp.json` | Pi 内建 MCP server 清单 | 严格 JSON | 手改后 apply；字段与旧适配器字段的对照见下方注记 |
| `models.json`、`models-dev.json` | 模型配置 | `models.json` 解析时支持 `//` 行注释与尾逗号（不支持 `/* */`）；`models-dev.json` 严格 JSON | 手改后 `chezmoi apply`；解析差异见上文 |
| `themes/` | Pi 主题 JSON，部署到 `~/.pi/agent/themes/`（Pi 用户主题目录，自动加载、热重载） | JSON；字段受 Pi 主题 schema 校验 | 字段以 Pi 主题 schema 为准（`colors` 拒绝未知角色，多余字段启动时报 Theme conflicts）；新文件用 Pi 自带校验器验证：`validateThemeJson`（`/usr/lib/node_modules/pi/packages/coding-agent/dist/modes/interactive/theme/theme-schema.js`） |

> Pi 已回归内建 MCP，`pi-mcp-adapter` 与 `mcp-adapter.json` 已移除。现配置源为 `mcp.json`，字段即内建格式：
> stdio 用 `command`/`args`/`env`/`cwd`，HTTP 用 `url`/`headers`，另有 `enabled: false`、`exposure`、`timeout`、`description`。
> `exposure` 默认 `codemode`，可写 `deferred`/`direct`/`hidden`。
> 旧适配器字段对照：`directTools: false` 对应 `exposure: "codemode"`；
> `auth: "bearer"` + `bearerTokenEnv` 对应 `headers.Authorization: "Bearer ${VAR}"`；
> `disabled: true` 对应 `enabled: false`；`lifecycle` 无对应，内建对启用 server 后台连接并保持到会话结束。
> 服务器增删优先用 `pi mcp add/remove`（写同一文件），手改文件后 `/reload` 生效。
> `settings.json` 的 `extensions` 不应再出现 `-builtin:mcp`（适配器安装时写入的禁用项），内建 MCP 默认加载。

## web-search.json（已迁出本目录）

pi-web-access 的搜索路由（`searchRouting` 顺序回退链）源文件现为 [`dot_pi/web-search.json`](../web-search.json)，部署到 `~/.pi/web-search.json`；手改后 apply。

**迁出原因**：pi-web-access 的配置路径解析 `getWebSearchConfigDir()`（`~/.pi/agent/npm/node_modules/pi-web-access/dist/index.js`）按序分支：
`PI_CODING_AGENT_DIR` → `XDG_CONFIG_HOME` 已设时查 `$XDG_CONFIG_HOME/pi/` 再查 `~/.pi/` → 未设时查 `~/.pi/agent/` 再查 `~/.pi/`。
`~/.pi/web-search.json` 是唯一两个分支都检查的位置：本机 GUI 会话 `XDG_CONFIG_HOME` 已设（TTY/SSH 登录未设），
文件放 `~/.pi/agent/` 时 GUI 上下文会解析到不存在的 `~/.config/pi/`，路由从未生效；
放 `~/.pi/` 则同机 GUI 与 TTY、非 XDG 平台（Windows Git Bash）全部命中。该函数每进程首查一次即缓存，改文件后需重启 pi。

**维护要点**：

- curator UI 运行时回写的 `provider` 字段会被下次 apply 覆盖（顶层 `provider` 存在时会顶掉 `searchRouting`，如需临时换源记得回来删）；回写落在解析出的同一文件，不会产生副本。
- API key 不入仓库，凭据来源的规矩与 zai 的例外见 [`dot_pi/web-search.md`](../web-search.md) 的“配置机制”。
- `ssrf.allowRanges`（当前值 `["198.18.0.0/16"]`）：mihomo TUN fake-ip 把域名解析成
  198.18.x.x 假地址，pi-web-access 的 SSRF 防护会把它误判为内网地址拦截（报
  `Blocked internal address for <域名>`），故加白名单放行。范围依据：上游 README 要求写“覆盖代理
  fake-ip 池的最窄范围”，本仓库各机 `fake-ip-range` 同源未显式配置、即默认 `198.18.0.1/16`，
  改 `fake-ip-range` 或再撞同一报错时按此复核。安防含义：放行后域名级 SSRF 防护失效
  （提示注入可借 pi 诱导抓取内网服务），残余防护仅剩 URL 字面内网 IP 与 fake-ip-filter 域名
  （`*.lan`/`*.local` 解析真实内网 IP 仍拦）。
- `fetchRouting.allowRemoteHostedProviders`（当前 `true`）：放行 hosted 抓取兜底，首位是 keyless 的 Jina Reader，
  接住直取 403 反爬与 JS 渲染页。默认 `false` 的理由是隐私：hosted 服务自任 fetch，目标 URL 与重定向链离开本机，绕过本地 SSRF 门。
  2026-12 会话审计：直取 `fetch_content` 成功率 78.5%（59/275 失败，403 与 JS 渲染占可救部分大半），业界同机实测 hosted reader
  打开率约 95%。
- `fetchRouting.providers`（当前 `http`、`jina`、`tinyfish`、`querit`、`exa`、`deepseek`）：整份抓取顺序，写了就替换默认链，
  增删源时整串重写。免 key 与免费的在前，按页计费的 `exa`、`deepseek` 垫后；本机没有 key 的源自动跳过。
- `fetchContent.curl`：模板只在 linux 分支注入，直取层走 Chrome TLS 指纹。`command not found` 属不可恢复错误，命令名失效时整个远程
  fetch 连 hosted 兜底都不跑。`curl_chrome146` 是本机（Arch，extra/curl-impersonate 包）的 wrapper 名，升级 Arch 包后核对 wrapper
  是否仍在（`pacman -Ql curl-impersonate | grep bin/curl_chrome`）。Windows 不启用：2026-12-17 在工作机出口经扩展实测，Chrome 指纹
  没有让会话史里 403 过的站点变得可读，x.com 只拿到 200 的 JS 壳，v2ex 被 Cloudflare 下挑战页，扩展自带的 Node 路径结果相同。
- 若 `~/.config/pi/web-search.json` 被人为创建，会优先于 `~/.pi/web-search.json` 被读到（XDG 分支先查它），排查路由失效时先看这里。

## 踩坑点：enabledModels 不是可用性过滤

`~/.pi/agent/settings.json` 的 `enabledModels`（Pi 运行时管理，不入 `settings.meow.json`）配置的是会话模型范围（Ctrl+P 循环与 `/scoped-models`）。不在其中的模型照常注册，可用 `/model` 与 `--model` 选用（`pi --list-models` 也照常列出）。新增模型后若循环里没有，先看这里，别怀疑模型源。
