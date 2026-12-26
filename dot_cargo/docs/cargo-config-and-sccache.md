# Cargo 与 sccache 配置

`dot_cargo/config.toml.tmpl` 是 Cargo 全局配置唯一源，部署到 `~/.cargo/config.toml`；`dot_config/sccache/config` 是 sccache 配置唯一源。本文记录跨平台分发路径与平台差异坑。

## Cargo 配置同步到 $CARGO_HOME

Cargo 只读取 `$CARGO_HOME/config.toml` 和当前目录各级祖先的 `.cargo/config.toml`，不读 `~/.cargo/config.toml`（除非 `CARGO_HOME` 就是 `~/.cargo`）。

Linux 与 macOS 默认 `CARGO_HOME=~/.cargo`，chezmoi 直接部署即可。

Windows 上 Scoop 的 rustup 包把 `CARGO_HOME` 设为 `%SCOOP%\persist\rustup\.cargo`（本机是 `D:\ScoopGlobal\persist\rustup\.cargo`），位于 `$HOME` 之外，chezmoi 管不到。

`D:\Codes` 下的项目也不会命中 `C:\Users\...\.cargo\config.toml` 的祖先查找。

症状是 `rustc-wrapper` 与 rsproxy 镜像只在用户目录下的项目生效，D 盘项目走默认 crates.io 且不经过 sccache。

`.chezmoiscripts/run_onchange_after_sync-cargo-config.sh.tmpl` 在渲染后的 `~/.cargo/config.toml` 更新后把它复制到 `$CARGO_HOME/config.toml`。源目录与目标目录相同时直接退出，因此 Linux 与 macOS 上是空操作。

Windows 盘符路径先经 `cygpath -u` 转成 MSYS 路径再比较。

改动配置后如果只做定向 apply，脚本不会运行，需手动执行：

```sh
chezmoi execute-template < .chezmoiscripts/run_onchange_after_sync-cargo-config.sh.tmpl | bash
```

## sccache 配置路径按平台不同

sccache 按平台读取固定位置（可用 `SCCACHE_CONF` 覆盖）：

| 平台 | 路径 | 仓库源 |
|---|---|---|
| Linux | `~/.config/sccache/config` | `dot_config/sccache/config` |
| Windows | `%APPDATA%\Mozilla\sccache\config\config` | `AppData/Roaming/Mozilla/sccache/config/config.tmpl` |
| macOS | `~/Library/Application Support/Mozilla.sccache/config` | `Library/Application Support/Mozilla.sccache/config.tmpl` |

后两处是包装模板，`include` 同一个源文件；非对应平台由 `.chezmoiignore` 忽略。Windows 上 `~/.config/sccache/config` 不会被读取，曾导致 30 GiB 上限不生效，服务端回落到默认 10 GiB。

## rust-lld 只对 Windows 启用

`config.toml.tmpl` 用 `.chezmoi.os` 条件在 Windows 上追加：

```toml
[target.x86_64-pc-windows-msvc]
linker = "rust-lld"
```

截至 2026 年 12 月（Rust 1.101），`x86_64-pc-windows-msvc` 仍默认 `link.exe`，rustup 分发的工具链自带 `rust-lld.exe`，无需另装。

Linux 的 `x86_64-unknown-linux-gnu` 已默认 `rust-lld`，其它平台不写 linker。

遇到 C/C++ 依赖或 PDB 兼容问题，删掉这一段重新 apply 即可回退。

## sccache 实际收益与边界

sccache 0.23.0 不缓存三类 rustc 调用：incremental 编译（dev profile 下工作区成员与 path 依赖默认开启）、需要系统链接器的 crate（`bin`、`dylib`、`cdylib`、`proc-macro`）。

它缓存的是 registry 依赖的 rlib，收益集中在 `cargo clean`、切分支、新 worktree、工具链升级这类冷构建，日常增量编译不受影响。

2026-12-26 在 Windows（i5-12490F，rustc 1.101.0）实测 `bmsrs`：干净 `cargo build --locked --workspace` 基线 30.7 秒，sccache 热缓存 22.0 秒，35 个可缓存调用全部命中，缓存约 29 MB。

可选开关默认未启用，按需加到 shell 环境：

- `SCCACHE_BASEDIRS_GIT_ROOT=true`：跨 git worktree 复用缓存。
- `SCCACHE_CACHE_PROC_MACROS=1`：尝试缓存 proc-macro，受链接器与原生库限制。
- `SCCACHE_ALLOW_INCREMENTAL=cache`：连 incremental crate 一起缓存，命中后下一次增量编辑会变慢，不建议默认开。
