# Omarchy agents 面板新增 Command Code 用量记录

## 背景

omarchy.agents 面板内置 22 个 collector，没有 Command Code（`api.commandcode.ai`）。
面板本身是文件驱动的：只要 `~/.local/state/omarchy/agents/usage/` 里出现一条 JSON 记录，
`Main.qml` 就会按 `id` 渲染一行，未知 provider 的图标回退到面板自带的 glyph，
`settings.providers` 里没有条目时 `providerEnabled()` 默认启用。

Command Code 的账单接口可用，但走的是 CLI 内部的 `/alpha` 路由（未公开契约）：

| 接口 | 用途 |
|---|---|
| `GET /alpha/whoami?limits=1` | 账号身份与组织 id（组织账号后续请求带 `orgId`） |
| `GET /alpha/billing/credits` | 5 小时与每周滚动窗口、剩余 credits |
| `GET /alpha/billing/subscriptions` | `planId`、订阅状态、账期（月度窗口重置时间） |
| `GET /alpha/usage/summary` | 仅在 `planId` 不在已知套餐表时兜底推导月度配额 |

请求必须带非 urllib 默认的 `User-Agent`（collector 用 `omarchy-agent-usage-commandcode/1.0`），
否则 Cloudflare 直接 403。

## 组成

| 仓库源文件 | 目标 | 作用 |
|---|---|---|
| `dot_local/bin/executable_omarchy-agent-usage-commandcode` | `~/.local/bin/omarchy-agent-usage-commandcode` | 采集器；默认打印 JSON，`--write` 原子写入 `usage/commandcode.json` |
| `dot_config/systemd/user/meow-commandcode-usage.service` | `~/.config/systemd/user/` | 每 5 分钟执行一次 `--limits-only --write`（限额每次探询，本地会话扫描复用 15 分钟缓存） |
| `dot_config/systemd/user/meow-commandcode-usage.timer` | 同上 | 定时器 |

为什么不直接让 `omarchy-agent-usage-update` 带上它：该脚本只扫 `$OMARCHY_PATH/bin/omarchy-agent-usage-*`，
而 `/usr/share/omarchy` 归包管理所有，升级会覆盖，所以走独立的 systemd user timer。
面板仍会定时刷新其他 agent；本记录由 timer 独立刷新，打开面板时 `FileView` 自动重载。

## 凭据来源

按优先级读取：

1. 环境变量 `COMMAND_CODE_API_KEY`、`CMD_API_KEY`
2. `~/.config/omarchy/agents/commandcode.json` 的 `apiKey`（显式入口，权限 600）
3. `~/.commandcode/auth.json` 的 `apiKey`（官方 CLI `cmd login` 落盘处）
4. `~/.env_self`、`~/.pi/agent/.env`、`~/.omp/agent/.env` 的 `CMD_API_KEY` / `COMMAND_CODE_API_KEY`

当前机器靠第 4 条的 `~/.env_self` 生效，不需要复制 key。
环境变量只对交互式 shell 可见，systemd user service 继承不到，所以 collector 直接读文件。

## 计费口径与记录内容

Command Code 官方 Usage Limits 文档把 Go/GOAT/Pro 的 credits 定义为 usage-value units，而不是美元：
GOAT 每月 70 credits、5 小时窗口 14 credits、每周窗口 35 credits；同样的 credit 在不同模型上对应的
$ 用量不同（GOAT 在 DeepSeek V4.1 Flash 一类满额模型上等价“up to $100”，在 GLM-5.2 这类 $70 模型上等价 $70）。
Max/Ultra/Teams Pro 等套餐才是 1 credit = $1；Provider 是纯按量付费，没有月度池。
所以面板不能把 GOAT 的 70 credits 显示成 `$70`，也不能把 credits 和美元充值混在同一个余额里。

- 限额：`windowLimits.fiveHour` → `Session (5-hour)`、`weekly` → `Weekly (7-day)`，
  `percent = used / cap`（0-1），`resetAt` 从 epoch 毫秒转 ISO UTC；`exceeded` 为真时按 100% 显示。
- 月度窗口：`Monthly (billing period)` 的百分比按 CLI 套餐表计算
  （`pool = max(plan 月度 credits, monthlyCredits)`，`spent = pool - monthlyCredits`），
  `resetsAt` 取 `subscriptions.data.currentPeriodEnd`。未知 `planId` 才回退用
  `usage/summary` 的 `totalMonthlyCredits` 推导本月已用。
- 余额：Go/GOAT/Pro 显示 `currency: "credits"`，`remaining = monthlyCredits`（面板显示 `CREDITS 50.73` 这类
  无单位歧义的数值）；`funded` 置 0，避免在 `Monthly` 窗口旁再画一条同比例的仪表。
  购买/赠送的美元额度（`purchasedCredits`/`freeCredits`）不混进 credits 账本；当前账号为 0。
  Max/Ultra/Teams Pro 等美元套餐按美元显示 remaining/funded；Provider 只显示可用余额。
- 套餐：`tierLabel` 由 `planId` 按 CLI 套餐表匹配（`individual-goat` → `GOAT`，支持
  `individual-go-v1`、`individual-goat-monthly` 这类带版本或周期后缀的 id）。
- 本地统计：扫 pi/omp 会话里 `"provider":"commandcode"` 的回复，占用与其它 collector 相同的扫描缓存。
- 失败降级：接口失败保留上次成功结果并标记 stale，transport 失败置 `retryAdvised`，401/403 显示 “Sign-in expired”。
  缓存键是 key 的哈希（`LimitsCache`），换 key 不会串号。

## 启用与验证

```bash
chezmoi apply ~/.local/bin/omarchy-agent-usage-commandcode \
  ~/.config/systemd/user/meow-commandcode-usage.service \
  ~/.config/systemd/user/meow-commandcode-usage.timer
systemctl --user daemon-reload
systemctl --user enable --now meow-commandcode-usage.timer
systemctl --user start meow-commandcode-usage.service
jq '{tierLabel, limits, balance, totalPrompts, hasLocalStats}' \
  ~/.local/state/omarchy/agents/usage/commandcode.json
```

期望 `tierLabel` 为 `GOAT`，`limits` 含 Session/Weekly 两项，`balance.remaining` 为剩余 credits。
干净环境验证凭据读取（不依赖 shell 环境变量）：

```bash
env -u CMD_API_KEY -u COMMAND_CODE_API_KEY \
  ~/.local/bin/omarchy-agent-usage-commandcode --force | jq '{tierLabel, limits, balance}'
```

## 升级核对点

- Command Code 的 `/alpha/billing/*`、`/alpha/usage/summary`、`/alpha/whoami` 是内部接口，
  升级 CLI 或套餐体系变动后核对响应字段是否仍为 `windowLimits.{fiveHour,weekly}.{used,cap,resetAt}`、
  `credits.{monthlyCredits,purchasedCredits,freeCredits}`、`data.planId`。
- 套餐名与月度额度表（`PLAN_LABELS`、`PLAN_CREDITS`）来自 CLI 内置表，新套餐出现时需要补。
- collector 通过 `$OMARCHY_PATH/shell/plugins/agents/collectors.py` 复用共享代码；
  omarchy 升级若改了这个模块的路径或 `emit`/`LimitsCache`/`cached_scan` 签名，需要同步核对。
- systemd timer 依赖 `systemctl --user`，新机器 apply 后需手动 `enable --now`（本仓库不自动启用用户单元）。
