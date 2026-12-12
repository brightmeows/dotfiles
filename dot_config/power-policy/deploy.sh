#!/usr/bin/env bash
# 将低电量保命链路的两份 /etc 配置部署到位并重载 upower。
#
# 分层与 clash-meta 相同，“配置归仓库、服务归系统”：
#   - 仓库（chezmoi）：源文件部署到 ~/.config/power-policy/
#   - 本脚本（手动 sudo）：install 到 /etc + 重启 upower
#
# 用法：sudo bash ~/.config/power-policy/deploy.sh
set -euo pipefail

src_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

install -Dm644 "$src_dir/upower/UPower.conf.d/70-critical-poweroff.conf" \
  /etc/UPower/UPower.conf.d/70-critical-poweroff.conf
install -Dm644 "$src_dir/systemd/sleep.conf.d/10-hibernate-delay.conf" \
  /etc/systemd/sleep.conf.d/10-hibernate-delay.conf
systemctl restart upower

echo "已部署并重启 upower，最近日志："
journalctl -u upower -n 5 --no-pager
