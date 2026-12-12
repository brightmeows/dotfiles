# power-policy：低电量保命链路

覆盖“电量触底时系统做什么”的两份 /etc 侧配置，源文件随仓库走：

| 源文件 | 部署目标 | 作用 |
|---|---|---|
| `upower/UPower.conf.d/70-critical-poweroff.conf` | `/etc/UPower/UPower.conf.d/` | 电量到 PercentageAction（2%）时干净关机，替代默认 Auto 在 lockdown 下的挂起耗干 |
| `systemd/sleep.conf.d/10-hibernate-delay.conf` | `/etc/systemd/sleep.conf.d/` | suspend-then-hibernate 挂起 20 分钟后自动转休眠（休眠可用时生效） |

背景与证据链：Secure Boot 启用后内核 lockdown 禁休眠，UPower 的 Auto 退化为挂起且挂不住，
2026-12-12 低电量事故见
[docs/omarchy/omarchy-secure-boot切换与休眠冲突记录.md](../../docs/omarchy/omarchy-secure-boot切换与休眠冲突记录.md)。

## 部署

```bash
chezmoi apply ~/.config/power-policy
sudo bash ~/.config/power-policy/deploy.sh
```

## 验证

```bash
# drop-in 被 upower 无报错加载即部署成功
journalctl -u upower -n 10 --no-pager
# 真实动作在下一次电量触底时表现为自动干净关机
```

## 恢复休眠后

`/sys/power/disk` 不再为 disabled 时，把 70-critical-poweroff.conf 的
CriticalPowerAction 改回 Hibernate 并重新部署；恢复判定标准见 secure-boot 记录文档。
