# MiyakoMeow 的 Dotfiles 配置文件

## Identity

Dotfiles maintainer，管理 ~300+ 配置文件（Hyprland/niri 混成器、Rime 输入法、AI 工具链等），涉及 10+ 异构格式（TOML/KDL/JSON/YAML/JSONC/Nu/INI）。精确性与一致性优先于花哨。

全局代理指令文件（opencode/Pi/dsh 共用）托管于 [dot_agents_meow/harness.AGENTS.md](dot_agents_meow/harness.AGENTS.md)，本仓库仅负责 chezmoi 分发。
各端系统行与之前补在系统提示词里的内容（含 Pi 的 Codemode 纪律）统一落到原生用户级 AGENTS.md 通道：Pi `~/.pi/agent/AGENTS.override.md`、opencode `~/.config/opencode/AGENTS.md`、dsh `~/.dsh/AGENTS.md`。

修改 `dot_agents_meow/` 下的提示词前，先读 [dot_agents_meow/AGENTS.md](dot_agents_meow/AGENTS.md)：它是该目录的维护规范，Pi 与 opencode 访问该目录时自动注入，dsh 不注入；各节的理由、否决与出处在同目录的决策档案 [docs/agents-meow-decisions.md](dot_agents_meow/docs/agents-meow-decisions.md)。

## Commands

> **ℹ️ 源目录**：默认源目录 `~/.local/share/chezmoi` 是指向本仓库的链接（Linux/macOS 为 symlink，Windows 为 junction，指向本机实际 clone 位置），chezmoi 命令在任意目录直接裸跑，无需 `-S`。新机器 clone 后建链一次：
>
> - Linux/macOS：`ln -s ~/Codes/dotfiles ~/.local/share/chezmoi`
> - Windows（PowerShell，无需管理员）：先 `New-Item -ItemType Directory -Force "$env:USERPROFILE\.local\share" | Out-Null`，再 `New-Item -ItemType Junction -Path "$env:USERPROFILE\.local\share\chezmoi" -Target "D:\Codes\dotfiles"`
>
> 验证：`chezmoi source-path` 解析到仓库根；`chezmoi doctor` 显示 source-dir 为 clean 的 git working tree。链接被误删时裸跑 `chezmoi init` 会向默认目录重新 clone，重建链接即可恢复。
> **⚠️ Windows 新机首跑**：`.sh` 合并脚本的执行依赖 `[interpreters]` 配置（`~/.config/chezmoi/chezmoi.toml`，由本仓库部署），chezmoi 只在启动时加载配置、apply 中途不重读。首遍 apply 会部署全部文件但脚本报 fork/exec 错（预期内），连跑两遍即收敛。机制与实测见 [docs/dev/chezmoi-sync-scripts.md](docs/dev/chezmoi-sync-scripts.md)。
> **ℹ️ Copy 模式**：本仓库使用 `mode = "file"`（复制模式），目标文件是源文件的副本，运行时回写（如 fcitx5）不会穿透 symlink 到仓库。编辑源文件后需 `chezmoi apply` 同步至 `$HOME`（模板渲染与 `run_onchange_` 脚本也在此步生效）。
> **⚠️ npx skills**：全局配置已固定 `scope: global` 与 `agents.include/default: [pi]`，默认只写 canonical；`-p` 仍写项目目录，`--no-config` 会绕过，`remove --all` 仍会清空 canonical。不要用 `-a` 点名其他 agent，细节见 [docs/skills/npx-skills-usage.md](docs/skills/npx-skills-usage.md)。

| 命令 | 用途 |
|---|---|
| `chezmoi status` / `chezmoi diff` | 检视变更 / 预览差异 |
| `chezmoi apply` | 应用至 `$HOME` |
| `chezmoi add <path>` | 纳新文件入 chezmoi 管理 |
| `pnpm check` | `format:check` + `lint` + `test`（最小验证 gate） |
| `pnpm test` | 扩展单测（`node:test`） |

## 自动同步机制

修改源文件后运行 `chezmoi apply`，`.chezmoiscripts/` 的合并脚本自动执行同步。脚本统一使用 `run_onchange_after_` 前缀（数据文件部署后执行 + 内容变化才运行）；两个 `run_after_` 例外（触发条件不在模板 hash 里）见 [docs/dev/chezmoi-sync-scripts.md](docs/dev/chezmoi-sync-scripts.md)。

> **⚠️ 定向 apply 不跑脚本**：`chezmoi apply <target>` 只处理该 target 下的常规文件，`.chezmoiscripts/` 脚本一律跳过，数据文件已部署但合并不发生（如 Pi settings 的包 retract 不会传导）。
> 需要单同步一处时，部署后手动渲染执行对应脚本：
> `chezmoi execute-template < .chezmoiscripts/run_onchange_after_merge-pi-settings.sh.tmpl | bash`。

| 配置文件 | 源文件 | 目标文件 | 合并策略 |
|---------|--------|---------|---------|
| Git config | `dot_gitconfig.meow` | `~/.gitconfig` | .meow 覆盖同名键，保留 local-only 键 |
| Cargo config | `dot_cargo/config.toml.tmpl` | `~/.cargo/config.toml`、`$CARGO_HOME/config.toml` | 按平台渲染（Windows 追加 rust-lld）；脚本在 `$CARGO_HOME` 与 `~/.cargo` 不同时复制渲染结果（Windows Scoop rustup），细节见 [dot_cargo/docs/cargo-config-and-sccache.md](dot_cargo/docs/cargo-config-and-sccache.md) |
| Pi settings | `dot_pi/agent/settings.meow.json` | `~/.pi/agent/settings.json` | .meow 覆盖同名键，packages 按包身份接管（base 名相同以 .meow 为准）；快照差集合并：快照里有而 .meow 没有的自动移除（删除传导），快照里没有的视为 Pi 自加保留，去重排序；Pi 管理键保留 |
| Environment.d | `dot_env_common` | `~/.config/environment.d/50-meow.conf` | awk 翻译 `+=`/`<=` 为 environment.d 守卫语法 |
| Omarchy 工作区组件 | `dot_config/omarchy/plugins/brightmeows.workspaces/manifest.json` | `~/.config/omarchy/shell.json` | 仅替换 `bar.layout` 组件 id（脚本每次 apply 运行）；幂等、尊重手动删除；shell.json 不入 chezmoi 管理（Omarchy CLI 与升级迁移会就地改写） |
| Omarchy 活动窗口组件 | `dot_config/omarchy/plugins/brightmeows.active-window/`（脚本每次 apply 运行） | `~/.config/omarchy/shell.json` | 缺条目则插到左区末尾，已存在则原地不动；`omarchy refresh shell` 重置后一次 apply 恢复 |

## DeepSeek Harness 配置

- dsh 用户级指令由本仓库托管（`dot_dsh/AGENTS.md.tmpl` → `~/.dsh/AGENTS.md`）；两 profile 的用户 patch 层同样托管
  （`dot_dsh/profiles/<profile>/cordis.patch.yml` → `~/.dsh/profiles/`，2026-11-10 起，含 sandbox-policy 额外可写根）；
  插件与模型通道现状见 [docs/deepseek-harness-config.md](dot_dsh/docs/deepseek-harness-config.md)。
- pi 模型配置为手编 JSON（`dot_pi/agent/models.json` 与 `models-dev.json`，chezmoi 直接部署），现状与退役记录见 [docs/model-config-pipeline.md](dot_pi/agent/docs/model-config-pipeline.md)。
- `settings.yaml` 与 `.credentials.yaml` 由 dsh 运行时持有，不入仓库。

## 环境变量配置

数据源：`dot_env_common`（bash 与 nushell 共享，chezmoi 管理）+ 可选 `~/.env_self`（本地补充，不入仓库）。自定义语法（`KEY=` 原样 / `KEY+=` 以 `:` 追加 / `KEY<=` 前插）、shell 与 environment.d 双加载路径及踩坑点见 [docs/dev/env-loading.md](docs/dev/env-loading.md)。

## 跨平台配置原则

- 路径、端口、密钥等机器相关配置（如 Pi `shellPath`、GPG `signingkey`）→ 本机直接写入目标文件，不入源文件；行为、主题、偏好等共享配置 → 写入源文件，chezmoi 分发。
- Windows 专属路径（nushell、alacritty、zellij、sccache 的 `%AppData%` 副本）由源目录 `AppData/` 下的包装模板分发：每个 `.tmpl` 用
  `include` 引用 `dot_config/` 唯一源，非 Windows 平台经 `.chezmoiignore` 忽略 `AppData`；macOS 的 `~/Library` 包装同理，
  非 macOS 平台经 `.chezmoiignore` 忽略 `Library`。新增同类平台差异映射时沿用此模式，
  不再使用 `.chezmoiexternal.toml` 的 `file://` 条目（chezmoi 2.73.x Windows 解析损坏，apply 整体失败）。

## 文档索引

文档随配置源就近放置：附着单一配置点的进该配置源树目录下的 `docs/`；无活配置处或跨多处的进仓库根 `docs/` 对应主题子目录。全部文档仅仓库维护、不部署到 `$HOME`（`.chezmoiignore` 逐目录排除，vendor 扩展自带 docs 除外）。新文档按此放置并登记下表；新增源树 `docs/` 位置时在 `.chezmoiignore` 补条目。

### 源树文档（配置源旁）

| 配置位置 | 文档 | 摘要 |
|---|---|---|
| `dot_pi/agent/` | [docs/model-config-pipeline.md](dot_pi/agent/docs/model-config-pipeline.md) | pi 模型配置现状（手编 JSON）与 TOML 流水线、dsh 消费面的退役记录 |
| `dot_pi/agent/` | [docs/apply-patch-failure-modes.md](dot_pi/agent/docs/apply-patch-failure-modes.md) | apply_patch 失败率实测、Codex 格式约束、本地修复层与上游贡献状态 |
| `dot_pi/agent/` | [docs/openai-auth.md](dot_pi/agent/docs/openai-auth.md) | pi 接入 GPT：订阅登录步骤、与 Codex CLI 认证逐项对比及缺口补齐、凭据互通边界 |
| `dot_dsh/` | [docs/deepseek-harness-config.md](dot_dsh/docs/deepseek-harness-config.md) | DeepSeek Harness 配置托管、技能与 MCP 迁移、凭据与沙箱差异 |
| `dot_cargo/` | [docs/cargo-config-and-sccache.md](dot_cargo/docs/cargo-config-and-sccache.md) | Cargo 配置同步到 Windows Scoop 的 `$CARGO_HOME`、sccache 三平台配置路径、rust-lld 启用范围与实测收益 |
| `private_dot_gnupg/` | [docs/gpg-passphrase-cache.md](private_dot_gnupg/docs/gpg-passphrase-cache.md) | GPG 免输密码的真相：pinentry-gnome3 外置缓存把口令存进 GNOME Keyring、安全边界与恢复弹窗方法 |
| `dot_agents_meow/` | [docs/agents-meow-decisions.md](dot_agents_meow/docs/agents-meow-decisions.md) | 常驻提示词各节的理由、否决方案、维护信号与出处；维护规范与原则索引在该目录的 `AGENTS.md` |
| `dot_agents_meow/` | [docs/workflow-skills-boundary.md](dot_agents_meow/docs/workflow-skills-boundary.md) | agents_meow 与 workflow-skills 的边界、事实源收敛、技能清单校验方案（校验已退役） |
| `dot_config/clash-meta/` | [docs/party-override.md](dot_config/clash-meta/docs/party-override.md) | clash-meta party 覆写配置 |
| `dot_config/clash-meta/` | [docs/bof-venue-ip-policy.md](dot_config/clash-meta/docs/bof-venue-ip-policy.md) | BOF 会场 IP 管控性质、mihomo 实测出口与 BOF 组直连计划 |
| `dot_config/power-policy/` | [README.md](dot_config/power-policy/README.md) | 低电量保命链路：UPower critical action drop-in 与 suspend-then-hibernate 延迟，背景见 secure-boot 记录的 12-12 事故节 |
| `dot_config/fcitx5/` | [docs/profile-除管记录.md](dot_config/fcitx5/docs/profile-除管记录.md) | profile 退出 chezmoi 管理：运行时回写与 copy 模式的账本错配、恢复入口 |
| `dot_config/tmux/` | [docs/omarchy-tmux-chezmoi拼接与refresh覆盖恢复.md](dot_config/tmux/docs/omarchy-tmux-chezmoi拼接与refresh覆盖恢复.md) | tmux 上游配置的 chezmoi 模板拼接、refresh 覆盖恢复步骤、字母系追加段设计 |
| `dot_config/tmux/` | [docs/zellij-tmux-herdr键位统一速查.md](dot_config/tmux/docs/zellij-tmux-herdr键位统一速查.md) | 三应用键位对照全表、两层结构与已知差异、herdr 上游缺口（#5551）、tmux socket 操作安全 |

### 仓库根 docs/

#### legacy/（Fedora 时期与退役工具）

| [`docs/legacy/fedora-kinoite-multimedia-repo-config.md`](docs/legacy/fedora-kinoite-multimedia-repo-config.md) | Fedora Kinoite 44 多媒体仓库布局、编解码能力分析、terra-mesa 移除记录 |
| [`docs/legacy/fedora-kinoite-obs-vaapi-encode.md`](docs/legacy/fedora-kinoite-obs-vaapi-encode.md) | OBS Studio VAAPI 硬件编码配置、VCN 单元监控方法 |
| [`docs/legacy/fedora-kinoite-wine-galgame-setup.md`](docs/legacy/fedora-kinoite-wine-galgame-setup.md) | Wine 玩日文 Galgame 配置记录 |
| [`docs/legacy/fedora-kinoite-wine-selinux-execmod.md`](docs/legacy/fedora-kinoite-wine-selinux-execmod.md) | Wine Galgame 的 SELinux execmod 问题排查 |
| [`docs/legacy/fedora-nushell-repo-upgrade.md`](docs/legacy/fedora-nushell-repo-upgrade.md) | Nushell 升级至官方 Gemfury 仓库记录 |
| [`docs/legacy/terra-mesa-setup.md`](docs/legacy/terra-mesa-setup.md) | terra-mesa 硬件解码部署记录（Fedora 时期的 MateBook/5500U） |
| [`docs/legacy/audio-acp3x-es83xx-headphone.md`](docs/legacy/audio-acp3x-es83xx-headphone.md) | AMD ACP3x 音频耳机问题处理（Fedora 时期） |
| [`docs/legacy/nvm-shim-nvm4306-script-trust.md`](docs/legacy/nvm-shim-nvm4306-script-trust.md) | （历史）NVM shim NVM4306 拦截与脚本信任修复；nvm 已退役，问题随 shim 代理层消失 |

#### omarchy/（桌面环境与现役机器）

| [`docs/omarchy/omarchy-monitors-lua-除管记录.md`](docs/omarchy/omarchy-monitors-lua-除管记录.md) | Omarchy 缩放切档器就地改写 monitors.lua 与 chezmoi 的主权冲突：证据链、除管裁决、政策承接与恢复方法 |
| [`docs/omarchy/omarchy-shell-refresh-定制恢复清单.md`](docs/omarchy/omarchy-shell-refresh-定制恢复清单.md) | Omarchy shell.json 手动定制清单（时钟格式、托盘 pinned、右区顺序）、refresh shell 恢复步骤与升级核对提示 |
| [`docs/omarchy/matebook-battery-optimization.md`](docs/omarchy/matebook-battery-optimization.md) | MateBook 续航优化：放电数据对比、battery-boost/power-log 改动、mihomo DoT 探测风暴处置（Omarchy 现役机器） |
| [`docs/omarchy/omarchy-secure-boot切换与休眠冲突记录.md`](docs/omarchy/omarchy-secure-boot切换与休眠冲突记录.md) | 4.6 的 Limine 到 systemd-boot 迁移与 Secure Boot 启用全记录、lockdown 禁休眠的威胁模型与上游两条待审路线、回退与恢复判定（Omarchy 现役机器） |
| [`docs/omarchy/omarchy-agents-托盘订阅限额失效与凭据修复.md`](docs/omarchy/omarchy-agents-托盘订阅限额失效与凭据修复.md) | Omarchy agents 托盘订阅限额失效：环境传播陷阱、Z.ai 与 OpenCode Go 的凭据优先级与修复、换 key 漂移与升级核对点 |
| [`docs/omarchy/omarchy-agents面板新增commandcode用量记录.md`](docs/omarchy/omarchy-agents面板新增commandcode用量记录.md) | agents 面板自建 Command Code collector：`/alpha` 账单接口、凭据来源、systemd user timer 与升级核对点 |

#### skills/（技能与工具接入）

| [`docs/skills/npx-skills-usage.md`](docs/skills/npx-skills-usage.md) | npx skills 作用域机制、全局配置约束、remove 假成功 bug、安全操作姿势与验证方法、WorkBuddy 技能桥接单元 |
| [`docs/skills/lark-cli技能环境与维护记录.md`](docs/skills/lark-cli技能环境与维护记录.md) | lark-cli 技能环境：安装来源差异（URL 源已含 scripts/）、版本对齐、skills CLI 已知 bug 与 Windows 工作机安装记录 |

### dev/（开发环境与工具链）

| [`docs/dev/chezmoi-sync-scripts.md`](docs/dev/chezmoi-sync-scripts.md) | 合并脚本命名约定、触发方式与时序约束；Windows 首次 apply 的 interpreters 鸡生蛋与两遍收敛 |
| [`docs/dev/env-loading.md`](docs/dev/env-loading.md) | 环境变量单一数据源 + 双加载路径、自定义语法与踩坑点 |
| [`docs/dev/pnpm-store-version.md`](docs/dev/pnpm-store-version.md) | pnpm 12 版本、store 布局、安全策略（minimumReleaseAge/allowBuilds）与重链记录 |
| [`docs/dev/jujutsu-migration.md`](docs/dev/jujutsu-migration.md) | Jujutsu 试验记录与回退：特性谱系、混用边界与失效模式速查（供将来重用参考） |

#### misc/（生活杂项）

| [`docs/misc/Edge与Firefox书签合并经验.md`](docs/misc/Edge与Firefox书签合并经验.md) | Edge 与 Firefox 书签合并：同步引擎与文件层两套真相、去重映射与两地手术 |

#### windows/（Windows 工作机维护）

| [`docs/windows/e5v3工作机-26h2安装与芯片组驱动记录.md`](docs/windows/e5v3工作机-26h2安装与芯片组驱动记录.md) | X99 寨板装 26H2 的绕过路线查证（SSE4.2 硬门槛、LabConfig 现状）、Intel 新版芯片组 INF 移除 X99 后经 MU Catalog 老包除账的方案、系统体检结构性结论 |

## 边界规则

### Always Do

- 编辑后运行 `pnpm check` 确保格式、lint 与单测通过
- 用 `chezmoi diff` 预览变更后再 apply
- 修改配置文件源文件后运行 `chezmoi apply` 同步
- 在默认 umask 0022 下执行 `chezmoi apply`：`chezmoi.toml` 里固定的 `umask` 只管已存在的目标，严格 umask 的进程里新建的目录仍会落成 700

### Ask First

- 纳新文件入 chezmoi 管理
- 修改 `run_onchange_` 合并脚本逻辑
- 新增 MCP 配置 / 扩展 / 插件
- 重构目录结构

### Never Do

- 直接修改 `~/.` 下的已托管文件（始终编辑仓库源文件）
- 在默认 socket 上对 tmux 跑破坏性命令（`kill-server` 等）：测试用 `tmux -L <名字>` 专用 socket，清理单个会话用 `kill-session`
- 提交 `.env` / 密钥 / token
- 修改 `node_modules` 内容
- 删除 `.chezmoiignore` 中标记的非部署文件

## Git Workflow

- **分支策略**：日常修改直推 main（单人仓库）；大幅重构用 `git worktree` 隔离。
- **镜像仓库**：main 推送 GitHub 后由 `.github/workflows/mirror.yml` 自动同步至镜像仓库，镜像细节只在该 workflow 中定义。镜像无主权、永远跟随 GitHub，不要向镜像仓库手动推送或添加其 remote，镜像侧分叉由该 workflow 的 force push 自动收敛。
- **提交**：Conventional Commits（`feat:` / `fix:` / `docs:` / `refactor:` / `chore:`），中文说明，按逻辑变更拆分提交。
- **验证以 hook 为准**：`git commit` 触发 `.githooks/pre-commit`（`pnpm format:check` / `pnpm lint` 全量 + markdownlint 与中文引号检查仅暂存 md），只检查不写回；失败时先本地修复（`pnpm format` / `pnpm lint:fix`），再重新 `git add` 提交。
- hook 外补验一律原样运行 `.githooks/pre-commit` 或照抄其中的命令行，不自拼检查组合、不用 `--no-verify` 绕过；确需绕过时事后必须原样补跑全部检查并如实报告。
- 格式工具以 package.json scripts 为准（oxfmt，非 prettier）。
- **hook 安装**：package.json 的 `prepare` 脚本在 `pnpm install` 时写入 `core.hooksPath .githooks`（local、相对路径），新机器 clone 后 `pnpm install` 即激活。

> 本仓库曾于 2026-10 短暂试验 jujutsu colocated 后回退，试验记录与 jj 特性速查见 [docs/dev/jujutsu-migration.md](docs/dev/jujutsu-migration.md)。
| [`docs/windows/工作机gpg-卸载scoop-gpg改用git自带.md`](docs/windows/工作机gpg-卸载scoop-gpg改用git自带.md) | scoop gpg 与 git 自带 gpg 冲突根因（gpgconf.ctl 便携模式、MSYS 路径语义）、卸载决策与单 gpg 布局、shim 残留清理、升级核对点与回滚路 |
