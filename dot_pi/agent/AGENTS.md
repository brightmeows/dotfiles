---
description: Pi agent 配置目录的维护约定
tags: [pi, mcp, settings]
---

# Pi agent 配置（面向代理）

本目录管理 Pi 的配置源：`settings.meow.json`（合并部署）、`mcp.json`（Pi 内建 MCP server 清单）、`secret-safe.json`（`pi-secret-safe` 扩展配置）、`models.json` 与 `models-dev.json`（模型配置，随仓库提交）。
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
| `secret-safe.json` | `pi-secret-safe` 扩展配置：`mode`（`redact`/`strict`/`off`）、`scanEnv`、`exportToShell`、`minValueLength`、`dotenvFiles`（含 `.dev.vars`） | 严格 JSON；扩展用 `JSON.parse`，不支持 JSONC/TOML | 手改后 `chezmoi apply` 部署到 `~/.pi/agent/secret-safe.json`；改键值或轮换密钥后 `/secret-safe rescan` |
| `themes/` | Pi 主题 JSON，部署到 `~/.pi/agent/themes/`（Pi 用户主题目录，自动加载、热重载） | JSON；字段受 Pi 主题 schema 校验 | 字段以 Pi 主题 schema 为准（`colors` 拒绝未知角色，多余字段启动时报 Theme conflicts）；新文件用 Pi 自带校验器验证：`validateThemeJson`（`/usr/lib/node_modules/pi/packages/coding-agent/dist/modes/interactive/theme/theme-schema.js`） |

> Pi 已回归内建 MCP，`pi-mcp-adapter` 与 `mcp-adapter.json` 已移除。现配置源为 `mcp.json`，字段即内建格式：
> stdio 用 `command`/`args`/`env`/`cwd`，HTTP 用 `url`/`headers`，另有 `enabled: false`、`exposure`、`timeout`、`description`。
> `exposure` 默认 `codemode`，可写 `deferred`/`direct`/`hidden`。
> 旧适配器字段对照：`directTools: false` 对应 `exposure: "codemode"`；
> `auth: "bearer"` + `bearerTokenEnv` 对应 `headers.Authorization: "Bearer ${VAR}"`；
> `disabled: true` 对应 `enabled: false`；`lifecycle` 无对应，内建对启用 server 后台连接并保持到会话结束。
> 服务器增删优先用 `pi mcp add/remove`（写同一文件），手改文件后 `/reload` 生效。
> `settings.json` 的 `extensions` 不应再出现 `-builtin:mcp`（适配器安装时写入的禁用项），内建 MCP 默认加载。

## 踩坑点：enabledModels 不是可用性过滤

`~/.pi/agent/settings.json` 的 `enabledModels`（Pi 运行时管理，不入 `settings.meow.json`）配置的是会话模型范围（Ctrl+P 循环与 `/scoped-models`）。不在其中的模型照常注册，可用 `/model` 与 `--model` 选用（`pi --list-models` 也照常列出）。新增模型后若循环里没有，先看这里，别怀疑模型源。
