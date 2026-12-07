# uv 全局配置（~/.config/uv/uv.toml）

该文件不在 chezmoi 管理链内，直接编辑本机文件；改动需手工记录于此。

## 包索引用 pypi.org 而非 USTC（2026-12-08）

USTC PyPI 镜像对本机 uv 持续返回 403：透明代理（fake-ip TUN）下 uv 的连接被
按出口拒绝，同机 curl 访问同一 URL 返回 200，Python urllib 则握手超时。
属于客户端 TLS 指纹与出口路由的组合问题。UV_DEFAULT_INDEX 环境变量可解，
但每条命令都要带，故默认索引改回官方源。pre-commit 钩子经 `uv run` 间接
依赖此配置，全局不修则每次 git commit 都会被 403 卡住。

## python-install-mirror 保留 USTC

python-build-standalone 发行包走 USTC github-release 镜像，未观察到同类
拦截；若新装 Python 解释器超时，先查此行。
