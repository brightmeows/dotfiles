# chezmoi 合并脚本机制

记录 `.chezmoiscripts/` 合并脚本的触发方式与时序约束，供新增或修改合并脚本时查阅。

## 命名与触发

合并脚本统一使用 `run_onchange_after_` 前缀：`after_` 保证脚本在数据文件部署之后执行；`onchange` 配合模板 hash，内容变化才运行。

`run_after_` 例外有两个，共同点是“触发条件不在模板 hash 里”：

- `run_after_omarchy-active-window-enable.sh.tmpl`（活动窗口组件调和，插入 `centerBegin`），每次 apply 都运行：`omarchy refresh shell` 会把 shell.json 重置为默认，模板 hash 未变时 onchange 不会重跑、无法恢复布局条目。
- `run_after_omarchy-workspaces-enable.sh.tmpl`（工作区组件 id 替换），每次 apply 都运行：理由同上（refresh shell 后 hash 未变不重跑）；脚本自带 cmp 守卫，无变化时不动 shell.json。

两个脚本因此每次 apply 都在“待执行”集合里，`chezmoi diff` / `status` 按默认行为把将执行的脚本渲染成 new file 条目（脚本动作是执行，无文件基线可比），属固定显示而非待部署。
该显示已在 chezmoi 配置用 `diff.exclude = ["scripts"]` 与 `status.exclude = ["scripts"]` 静音（exclude 是数组语法，写成字符串会让 chezmoi 拒绝加载全部命令）；脚本执行过程用 `chezmoi apply --verbose` 查看。

## 时序约束（为什么必须 after_）

chezmoi 按 entry 名字母序应用条目，`.chezmoiscripts/`（c）排在 `.gitconfig.meow`、`.pi`、`.env_common` 等数据源之前：

- 脚本不加 `after_` 会先于数据文件运行，读到上一轮旧值；
- 且触发 hash 被消耗后不再重跑，合并永久滞后。

此坑已修复（参照 b52aefc 同款坑，两个脚本已同步改名）。新增合并脚本时沿用 `run_onchange_after_` 前缀。

## Windows 首次 apply：interpreters 鸡生蛋

`.sh` 脚本在 Windows 上没有默认解释器：chezmoi 把未配置 `interpreters` 的脚本临时落盘后直接
`fork/exec`（当作 Win32 程序执行），报 `%1 is not a valid Win32 application`。执行通道由
`dot_config/chezmoi/chezmoi.toml.tmpl` 提供：`lookPath "bash"` 命中（git 自带 bash 在 PATH）时渲染出
`[interpreters] sh = { command = "bash" }`，运行时按 PATH 解析。

不要把 `lookPath "bash"` 的结果写进配置：它在 PowerShell 与 Git Bash 下分别落到 Scoop shim 和带版本号的 Git 目录，
既造成 `chezmoi status` 漂移，Git 升级后版本路径还会失效。

坑在于该配置文件由本仓库自身部署，而 chezmoi 只在启动时读取配置、apply 中途不重读。全新 Windows 机器（或配置文件丢失后）的第一遍 apply 里，脚本执行时 interpreters 尚未生效：字母序首个脚本 `gen-environmentd` fork/exec 失败即中止本轮 apply，其余脚本不再尝试。

实测（chezmoi 2.75，临时 source/destination 探针，另经 2026-12-18 本机全新首跑验证）确认三个兜底特性，首跑因此不致损坏：

- `after_` 前缀保证脚本排在全部文件条目之后，第一遍中止时 `~/.config/chezmoi/chezmoi.toml` 连同所有数据文件均已落盘；
- 脚本失败不回滚已部署条目（exec 类失败中止本轮后续，脚本自身 exit 非零则继续收集到收尾一并报告，两类都不影响已落盘文件）；
- 失败的脚本不记录 hash，下一遍 apply 自动重试。

处置：新 Windows 机器建好 junction 后连跑两遍 `chezmoi apply` 即收敛：第一遍部署全部文件、脚本报 fork/exec 错（预期内），第二遍 interpreters 生效、脚本真正执行，第三遍起幂等无输出。等价的一遍到位法是先手动渲染部署配置再 apply：

```sh
mkdir -p ~/.config/chezmoi
chezmoi execute-template < dot_config/chezmoi/chezmoi.toml.tmpl > ~/.config/chezmoi/chezmoi.toml
chezmoi apply
```

Linux/macOS 无此坑：`.sh` 脚本由内核按 hashbang 直接执行，不依赖 interpreters 配置。
