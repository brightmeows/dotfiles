# npx skills 使用规范与踩坑记录

> 记录 npx skills CLI 的作用域机制、全局配置约束、remove 假成功 bug 与安全使用姿势。

## 背景

本机通过 npx skills 管理全局技能（`~/.agents/skills`）。自 2026-12-21 起，全局配置
（`~/.config/skills/config.yaml`，dotfiles 源文件 `dot_config/skills/private_config.yaml`）
把默认作用域固定为 `global`，并把可目标 agent 收窄为 `pi`（Pi 的 `globalSkillsDir` 就是 `.agents/skills`），
让 npx skills 只写 canonical，不再向各 agent 专属目录写链接或副本。
早年因多 agent 专属目录副本与 remove 假成功导致的踩坑保留在下方机制说明与变更历史里。

## 全局配置约束（skills CLI 1.12.1）

配置文件：`~/.config/skills/config.yaml`（dotfiles 源文件 `dot_config/skills/private_config.yaml`，chezmoi 的 `private_` 属性对应 0600 权限）。

```yaml
# yaml-language-server: $schema=https://skills.sh/schemas/config.json
{ scope: global, agents: { include: [pi], default: [pi] } }
```

- `scope: global`：未显式指定 `-g` / `-p` 的命令默认按全局作用域执行。
- `agents.include: [pi]` 与 `agents.default: [pi]`：只允许 `pi` 作为目标 agent；Pi 的 `globalSkillsDir` 是 `.agents/skills`，安装直接落 `~/.agents/skills`，不产生任何专属目录链接或副本。
- 用 `-a` 点名其他 agent 会被拒（`SKILLS_AGENT_NOT_ALLOWED`）；`--all` / `--agent '*'` 也只对 `pi` 生效。
- 显式 `-p` / `--project` 仍会写项目目录与项目锁；`--no-config` 或 `SKILLS_NO_CONFIG=1` 会绕过本配置。
- 修改后运行 `npx skills config validate -g` 校验。

## 关键机制（源码层面，skills CLI 1.12.1）

### universal agent 与 canonical 目录

- `~/.agents/skills` 是 canonical/universal 目录；`skillsDir = ".agents/skills"` 且 `globalSkillsDir = ".agents/skills"` 的 agent（codex、opencode、pi 等）直接读写它，不需要专属目录。
- 仍有独立全局目录的 agent（`globalReadsCanonical: false` 或路径不同）：
  - claude-code → `~/.claude/skills`
  - hermes-agent → `~/.hermes/skills`
  - antigravity → `~/.gemini/config/skills`
  - codebuddy → `~/.codebuddy/skills`
  - 其余如 goose、trae、openclaw 的目录本机不存在
- `detectInstalled` 只检查根目录存在性：`~/.claude`、`~/.hermes`、`~/.gemini`、`~/.codebuddy`、`~/.pi/agent` 等在本机仍存在（Omarchy 链接或历史日志），因此只能靠 `agents.include` 约束目标，不能靠删目录。

### remove 的假成功 bug（1.5.22 记录）

1.5.22 的 remove 逻辑会跳过 canonical 路径，并用 `remainingAgents` 判断 canonical 是否仍被其他 universal agent 使用；只要还有剩余 agent 的安装路径指向 canonical，就报成功但实际不删。
2026-08-11 实测 lark-* 27 个技能曾因 `remove -g -a codex -a opencode` 假成功残留，最终靠不带 `-a` 才真删。

当前 1.12.1 在 `agents.include: [pi]` 配置下 `targetAgents` 只有 `pi`，`npx skills remove <技能名> -g -y` 会直接删 canonical 和 lock；2026-12-21 用探针技能复核通过。

### `--all` 的危险

`remove --all` = `--skill '*'` 加全部 agent；在当前配置下 agent 虽收窄为 `pi`，仍会清空 canonical 全部已入账技能。
2026-08-10 事故中它曾顺着 opencode symlink（`~/.config/opencode/skills` → `~/.agents_meow/skills`）删掉仓库源文件；
该 symlink 已于 2026-10-06 随仓库技能分发退役删除，但**仍然不要用 `--all`**。

### add 的行为

- 当前配置下 `npx skills add <repo> -g -y` 只写 canonical `~/.agents/skills`，安装摘要只列 `Pi`，不产生专属目录链接或副本。
- `-a` 点名非 `pi` agent 会被 `agents.include` 拒绝；`--all` / `--agent '*'` 也只对 `pi` 生效。
- 无配置的机器仍会按已安装 agent 展开，向 claude-code、hermes-agent、antigravity、codebuddy 等专属目录写链接，这正是 2026-12-21 清理的外溢链接主要来源；本机不再依赖 `-a codex` 旧姿势。

## 安全操作姿势

### 安装

```bash
npx skills add <owner>/<repo> -g -y
```

不需要 `-a`；配置已把目标锁定为 `pi`，显式 `-g` 或依赖默认的 `scope: global` 均可。

### 删除

```bash
# 不带 -a：配置下 targetAgents 只有 pi，会同时删 canonical 与 lock
npx skills remove <技能名> -g -y
```

不要在 `remove` 里用 `-a`；配置下只允许 `pi`，旧文档里的 `-a codex` 或 `-a opencode` 已被配置拒绝。

### 删除后必须验证（CLI 报成功 ≠ 真删）

```bash
ls ~/.agents/skills/                    # 目标技能目录应消失
lock="$HOME/.agents/.skill-lock.json"
[[ -n "${XDG_STATE_HOME:-}" ]] && lock="$XDG_STATE_HOME/skills/.skill-lock.json"
jq '.skills | length' "$lock"           # 对应条目应消失
find ~ -maxdepth 4 -type d -name "<技能名>" 2>/dev/null | grep -v "\.npm\|node_modules\|\.cache"
```

### 铁律

1. **永远不要 `npx skills remove --all`**（仍会清空 canonical 全部已入账技能）
2. 每次操作后检查 canonical 目录和 lock 文件确认实际效果，不信任 CLI 的 success 报告
3. 作用域由 `~/.config/skills/config.yaml` 约束为 `global` 加 `pi`；不要用 `-p`（除非有意做项目级安装），不要用 `--no-config` 或 `SKILLS_NO_CONFIG=1` 绕过

## WorkBuddy 桥接（2026-10-15）

WorkBuddy（腾讯 WorkBuddy 桌面版，CodeBuddy 的换牌构建）不读 canonical 目录。它的技能扫描根是：

- 用户级：`$CODEBUDDY_CONFIG_DIR/skills`，桌面版把该变量指到 `~/.workbuddy`，实际是 `~/.workbuddy/skills`
- 连接器：`~/.workbuddy/connectors/skills`
- 项目级：`<workspace>/.codebuddy/skills`（代码里扫描的路径；WorkBuddy 自带技能文本写的是 `<workspace>/.workbuddy/skills`，两者不一致，未实测）
- 插件与内置技能；内部环境变量 `CODEBUDDY_SESSION_SKILL_DIRS` 还可再追加扫描根（本机未使用）

npx skills 的 agent 表里没有 workbuddy（上游 [vercel-labs/skills#1353](https://github.com/vercel-labs/skills/issues/1353) 仍开着），
所以 `npx skills add` 不会落到它头上。腾讯官方 find-skills 插件给的也是同一条路：往 `~/.workbuddy/skills/` 建指向 canonical 的符号链接。

本机把这批链接交给一对 systemd user 单元维护（源文件在仓库，chezmoi 部署）：

| 单元 / 脚本 | 作用 |
|---|---|
| `workbuddy-skills-sync.path` | 监听 `~/.agents/skills`，目录一变就拉起服务 |
| `workbuddy-skills-sync.service` | oneshot 执行同步脚本，挂 `default.target` 供登录时对账 |
| `~/.local/bin/skills-sync-workbuddy` | 幂等同步脚本本体 |

同步脚本的行为约定：

- canonical 里每个含 `SKILL.md` 的技能在 `~/.workbuddy/skills` 建相对链接 `../../.agents/skills/<名字>`
- 已存在的实体目录跳过不覆盖（WorkBuddy 市场装的 `grilling`、手放的 `omarchy` 保持原样）
- 只清理指向 canonical 且源已消失的断链，别处的链接一律不碰
- `~/.workbuddy` 不存在（WorkBuddy 未安装）时静默退出，不留下任何东西
- npx skills 的全局配置与 agent 目标限制不作用于本桥接，它只跟随 canonical 目录内容

由此 `add` 后链接自动补上，`remove`（含不带 `-a` 的真删）留下的断链由同一次刷新清掉；机制与 npx skills 版本无关。
新装的技能要在 WorkBuddy 界面里出现需重启应用或新开会话（应用自身有技能缓存）。

排查用的验证姿势：

```bash
# 建探针技能，几秒内应自动出现链接；删源后链接应自动消失
mkdir -p ~/.agents/skills/zz-probe
printf -- '---\nname: zz-probe\ndescription: probe\n---\n' > ~/.agents/skills/zz-probe/SKILL.md
ls -l ~/.workbuddy/skills/zz-probe
rm -rf ~/.agents/skills/zz-probe
journalctl --user -u workbuddy-skills-sync.service -n 6 --no-pager
```

单元启用（新机器 apply 后需手动执行一次）：

```bash
systemctl --user daemon-reload
systemctl --user enable --now workbuddy-skills-sync.path workbuddy-skills-sync.service
```

## 本机 agent 状态备忘

| agent | 根目录 / 扫描根 | 全局技能路径 | 备注 |
|-------|------|-----------|------|
| codex | `~/.codex` | `~/.agents/skills` | 直接读 canonical；`~/.codex/skills` 只保留 `.system/` 与 7 条 Omarchy 只读技能链接 |
| opencode | `~/.config/opencode` | `~/.agents/skills` | 根目录已不存在，技能读 canonical |
| claude-code | `~/.claude` | `~/.claude/skills` | 根目录仍在（Omarchy 主题与 7 条 omarchy 技能链接）；2026-12-21 清掉 36 条 npx 链接，配置下不再成为目标 |
| goose | `~/.config/goose` | `~/.config/goose/skills` | 根目录不存在，npx 不检测 |
| trae | `~/.trae` | `~/.trae/skills` | 根目录不存在，npx 不检测 |
| openclaw | `~/.openclaw` | `~/.openclaw/skills` | 根目录不存在，npx 不检测 |
| hermes-agent | `~/.hermes` | `~/.hermes/skills` | 根目录仍在（只剩 7 条 omarchy 技能链接）；2026-12-21 清掉 36 条 npx 链接 |
| antigravity | `~/.gemini/config` | `~/.gemini/config/skills` | 根目录仍在（7 条 omarchy 技能链接）；2026-12-21 清掉 30 条 npx 链接 |
| codebuddy | `~/.codebuddy` | `~/.codebuddy/skills` | 只剩 `logs/`、`diagnostics/`；`skills/` 2026-12-21 删除（45 条 npx 链接与 14 个 wrangler 旧副本），wrangler 安装记录同时清理 |
| pi | `~/.pi/agent` | `~/.agents/skills` | 直接读 canonical；`~/.pi/agent/skills` 只剩 7 条 omarchy 链接；`~/.pi/skills` 9 条旧链接 2026-12-21 删除 |
| workbuddy | `~/.workbuddy/skills` | 不在 agent 表 | CodeBuddy 换牌桌面版，用户技能目录由 `CODEBUDDY_CONFIG_DIR` 决定；npx 不识别它，链接由 `skills-sync-workbuddy` 单元从 canonical 桥接（2026-12-21 保留 68 条链接） |

## 本机技能目录现状（2026-12-21 盘点）

| 目录 | 数量 | 状态 |
|------|------|------|
| `~/.agents/skills` | 70 项 | npx canonical 区，技能唯一存放点：npx 账本 60 条，另有 7 条 Omarchy 只读技能链接与 3 个未入账本地技能（codeberg-github-migration、git-hash-repo-conversion、querying-clippy-lints） |
| `~/.claude/skills`、`~/.hermes/skills`、`~/.gemini/config/skills` | 各 7 项 | 只剩 Omarchy 只读技能链接；npx 链接 2026-12-21 已清 |
| `~/.codex/skills` | `.system/` 加 7 项 | codex 系统技能与 Omarchy 只读技能链接 |
| `~/.pi/agent/skills` | 7 项 | 只剩 Omarchy 只读技能链接 |
| `~/.codebuddy/skills` | 已删 | 45 条 npx 链接与 14 个 wrangler 旧副本，2026-12-21 清理 |
| `~/.pi/skills` | 已删 | 9 条旧链接，2026-12-21 清理 |
| `~/.workbuddy/skills` | 68 条链接加 2 个实体目录 | WorkBuddy 桥接保留，由 systemd 单元维护 |
| `~/.agents_meow/skills` | 已删 | 原仓库本地技能分发区，2026-10-06 随 `dot_agents_meow/skills` 迁往自有 GitHub 仓库而退役；opencode/dsh symlink、Pi settings skills 数组同步移除 |

注意：npx 的 canonical lock 是 `$XDG_STATE_HOME/skills/.skill-lock.json`（本机为 `~/.local/state/skills/.skill-lock.json`；
未设 `XDG_STATE_HOME` 时回退到 `~/.agents/.skill-lock.json`），格式版本 3，现存 60 条与 canonical 中 npx 管理的技能对应；
`lastSelectedAgents` 已于 2026-12-21 清空为 `[]`。canonical 另外 10 项为 7 条 Omarchy 链接与 3 个未入账本地技能，不计入 npx 账本。
家目录 `~/skills-lock.json` 是旧格式副本（version 1，只覆盖 2 个 workflow 技能），保留作历史备份，不参与校验。

## 变更历史

- 2026-12-21：npx skills 1.12.1 全局配置收紧。新增 `~/.config/skills/config.yaml`（dotfiles 源 `dot_config/skills/private_config.yaml`）：
  `scope: global`、`agents.include: [pi]`、`agents.default: [pi]`；清理 156 条 canonical 外溢链接（claude 36、hermes 36、
  gemini/antigravity 30、codebuddy 45、pi 9）、codebuddy 下 14 个 wrangler 旧副本、wrangler 记录
  `agents-skills-install.jsonc` 与 `cloudflare-skills-repo-cache.json`，并把 lock 的 `lastSelectedAgents` 清空；
  WorkBuddy 桥接与 `~/Codes/bmz-player` 项目级技能保留
- 2026-10-15：新增 WorkBuddy 桥接。WorkBuddy 不读 canonical，npx skills 也无 workbuddy agent 条目（上游 #1353 未合并），
  改用 systemd user 单元在 `~/.agents/skills` 变化时把技能链接进 `~/.workbuddy/skills`；本机已桥接 54 个
  （另 2 个为 WorkBuddy 自有实体目录 grilling、omarchy）。源文件入仓库 `dot_local/bin/`、`dot_config/systemd/user/`
- 2026-10-06：仓库技能分发退役。`dot_agents_meow/skills` 全部 5 技能（codeberg-github-migration、
  git-hash-repo-conversion、grilling、querying-clippy-lints、writing-for-agents）已迁往自有 GitHub 仓库
  （skills-scratch、rust-meta-skills、workflow-skills），本机 `~/.agents/skills` 经 npx 安装承载（4 仓库 9 技能）；
  删除仓库分发区、`~/.agents_meow/skills`（含 10 项历史孤儿副本）、opencode/dsh symlink、Pi settings skills 数组
- 2026-10-06：重装自有 4 个未存档 skills 仓库（bms-skills、skills-scratch、rust-meta-skills、workflow-skills；
  agent-docs-skills 已存档跳过），CLI 重建 lock 并将存量技能入账；canonical 曾手工清除 4 项 obra/superpowers
  旧副本（brainstorming、receiving-code-review、test-driven-development、using-git-worktrees），后核实上游仍在，
  已自上游重装并恢复 lock 条目；querying-clippy-lints 仓库旧副本删除，收敛至 rust-meta-skills 分发
- 2026-10-04：meow 分发区新增本地技能 writing-for-agents（中文本地化，译自 mattpocock/skills 的
  skills/productivity/writing-for-agents，基准提交 d81f3a1，含 SKILL.md 与 SKILL-MECHANICS.md）；
  上游同名技能不要再用 npx 安装，避免 canonical 与本地版本重名
- 2026-10-02：canonical 增装 humanizer-zh（op7418/Humanizer-zh，基于
  blader/humanizer v3.0.0 的中文润色技能，revision 2026-09-23）；安全姿势
  `npx skills add … -g -a codex -y`，专属目录零副本；lock 文件仍未生成，
  `skills update` 账本继续不覆盖，升级需重新 add
- 2026-09-24（二次清理）：弃用并删除 claude-code（`~/.claude`）与 hermes（`~/.hermes`）根目录，npx 不再检测二者；删除 `~/.codex/skills` 下 16 项 npx 副本（保留 `.system/` 与 Omarchy 只读技能）。CLI 1.7.0 源码确认无作用域配置机制
  （agent 表硬编码、detectInstalled 为目录存在性检查），“只管 canonical”只能靠姿势：add 永远 `-a codex`
- 2026-09-24：删除 `~/.pi/agent/skills`（45 项纯冗余副本，验证技能索引集合前后 diff 为零、collision 日志消失）；14 个 cloudflare 系技能自 meow 分发区迁入 canonical，meow 区职责纯化为仓库本地技能分发区；更新本表 pi 行与技能目录现状节
- 2026-08-11：移除 bash/nushell 的 `skills` wrapper；清空全部全局技能（33 个 + lark-* 27 个副本）；本文档建立
- 2026-08-10：`npx skills remove` 曾顺着 opencode symlink 删除仓库源文件（事故）
