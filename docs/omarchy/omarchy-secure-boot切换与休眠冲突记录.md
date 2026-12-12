# Omarchy Secure Boot 切换与休眠冲突记录

2026-12-08 于 MateBook（Omarchy 4.6.0）完成 Limine 到 systemd-boot 的迁移并启用 Secure Boot，14 项 status 全 PASS。代价是休眠被内核 lockdown 禁用；本文记录切换机制、冲突原理、上游动态与回退路径。

## 现状与裁决

- 引导器：systemd-boot（Limine 已退役清理），boot store 在 `/var/lib/omarchy/boot/`，阶段状态 active。
- Secure Boot：`omarchy-boot-secure status` 14 项全 PASS，固件 `SecureBoot=1 SetupMode=0`，Omarchy CA 已入 db。
- 内核 cmdline 五个安全参数随 Type 1 entry 自动注入：`lockdown=integrity`、`iommu.passthrough=0`、`intel_iommu=on`、`sysctl.kernel.kexec_load_disabled=1`，另有 `resume=` 残留（见休眠节）。
- 休眠：内核 lockdown 禁用，`/sys/power/disk` 为 `[disabled]`，`systemctl hibernate` 报“Sleep verb ‘hibernate’ is not configured”。
  接受现状，理由是 journal 全历史（12-07 至今两段开机）suspend 与 hibernate 真实使用记录为零，battery 优化文档零提及，且本机 swap 在 LUKS 加密卷内，镜像本受卷加密保护，休眠的实际损失面为零。
  2026-12-12 修订：零使用前提被低电量事故证伪，低电量正是休眠唯一刚需场景，且 journal 留存窗口仅两段开机、基数太弱。
  裁决改为：低电量动作钉成 PowerOff 兜底（见低电量关机事故节），休眠恢复判定标准不变。

## 切换机制与过程

`omarchy boot switch` 分四阶段推进，每阶段记录在 boot store，可从任意中断点续跑或 revert：

1. staged：cmdline 移出 Limine 配置，boot images 构建入 store，systemd-boot 上 ESP 但固件引导顺序未变。
2. trial：BootNext 单次试启动 systemd-boot，Limine 仍是引导顺序第一，失败一个 reset 即回落。
3. promoted：开机后 `omarchy-boot-confirm.service` 确认成功，systemd-boot 升为引导顺序第一，Limine 降为 fallback。
4. active：再次开机确认后清理 Limine 包与文件、删除旧快照引导项，并按新栈新拍一份回滚快照。

confirm 服务每次开机推进一级。本次实际三次重启完成：trial、promoted 到 active、enable 后验签生效。

`omarchy boot secure enable` 有顺序门：secure-check 会以“The switch to systemd-boot is not finished yet”拒绝 promoted 状态下的启用，必须等 active。
enable 自身顺序安全：签名 loader 与 Type 1 entries 先发布、PK enrollment 后写，中断不会留下无签名的默认引导项。
enable 前 BIOS 侧无需清 keys（本机出厂即 Setup Mode），TPM 2.0 与 IOMMU 分组前置检查在 status 中确认。
IOMMU 检查要求 group 类型仅为 DMA、DMA-FQ 或 identity，本机 8 DMA 加 1 identity 合规，FAIL 的真实原因只是 cmdline 缺显式 `iommu.passthrough=0`，enable 后自动带上。

## 休眠与 lockdown 的冲突原理

冲突链条：UEFI Secure Boot 开启时内核自动进入 lockdown（Omarchy 内核 `CONFIG_LOCK_DOWN_IN_EFI_SECURE_BOOT=y`），lockdown=integrity 拦截 `LOCKDOWN_HIBERNATION`。内核日志实证：`Lockdown: hibernation is restricted`。

威胁模型：休眠把完整内存快照（含内核代码页与凭证）以不签名不加密的方式写到 swap，恢复时直接灌回内存并跳转执行。有 root 权限者可改 swap 镜像后触发 resume，向内核空间注入任意数据，绕过固件验签建立的整条信任链。lockdown 将休眠与 `/dev/mem`、kexec、PCI BAR 直写归入同类口子。

一刀切的矛盾：本机镜像受 LUKS 卷加密保护，离线篡改不成立，但内核不评估卷加密状态、没有镜像验证手段，只能整体禁用。这是已知设计争议，非本机特有；Fedora、Ubuntu 开启 Secure Boot 后同样禁休眠，属内核行为的行业性连带。

## 低电量关机事故（2026-12-12）

凌晨 03:17:45 电量到 2%，UPower 触发关键动作，机器未保存任何状态，03:20:39 后的下一个采样点未落盘，确认硬死机。证据链：

- `/sys/power/disk` 为 `[disabled]`，logind 的 CanHibernate、CanHybridSleep、CanSuspendThenHibernate 全为 no。
- 内核日志连打六条 `Lockdown: systemd-logind: hibernation is restricted`，随后 logind 记录 `suspend requested from client PID 1696 ('upowerd')`：Auto 的休眠腿被 lockdown 拦截，只剩挂起腿。
- power-log 5 秒采样无间断，03:17:45 至 03:20:39 一直 Discharging 约 6.5 W、load1 约 1.0：挂起没挂住，机器醒着耗干最后的电，2% 到 1% 只撑了约 3 分钟。
- UPower.conf 为包原版（unmodified），其注释声称 Auto 最终回退 PowerOff，实际 1.91.5 退到挂起，注释已过时。

前提修正：本记录裁决时依据的零使用窗口只有 12-07 起两段开机；power-log 里 10-09 22:30 还出现过一次电量 2% 的同类挂起段（9 分钟耗 1%），休眠链路在 Secure Boot 切换前是否真正承接过低电量动作，现有数据无法证实。
处置：`dot_config/power-policy/` 的 UPower drop-in 把 CriticalPowerAction 钉成 PowerOff，低电量时干净关机，应用层自动保存（浏览器会话、编辑器、输入法）得以落地；休眠恢复后改回 Hibernate。
另据 battery 文档数据回填节，本机挂起在 Secure Boot 切换前就有 9 段未挂住的半醒记录，挂起路径不宜再当保命手段。

## 上游动态（2026-12 记录，判定标准见文末）

内核主线两条路线并行，均未合并：

- Matthew Garrett（NVIDIA）2026-10-08 发 17 补丁 RFC：`CONFIG_HIBERNATION_TPM_SIGNATURE`，内核独占 TPM NV index，配合 PCR 5 在 ExitBootServices 前的度量证明与 audited TPM session 生成仅内核可创建的签名密钥，签名休眠镜像。
  integrity 模式放行签名镜像；镜像不加密，confidentiality 模式仍禁。作者标注两个开放设计问题：NV index 注册为占位、用户态直发 TPM 命令的过滤依赖。
- Sean Rhodes 2026-07-09 发 PATCH：`hibernate=allow_locked_down` 内核参数，显式 opt-in 绕过拦截，面向外部策略（如 LUKS）已保护镜像的场景，即本机形态。内核不验证镜像，纯信任声明。

Omarchy 层未处理：`docs/secure-boot.md` 不提休眠冲突，status 14 项不含休眠，Type 1 entry 保留无效的 `resume=` 参数，issue 区无相关报告。需注意 release notes 中仍在为 ARM 机器增强休眠（#20076），功能受重视但与 Secure Boot 的交互未文档化。
2026-12-12 复核：低电量场景 Omarchy 层已有同款问题单 omacom/omarchy#13256（Auto 走 suspend-then-hibernate，2% 触发，挂起耗干先于休眠镜像），修复 PR #13540（omarchy-hibernation-setup 加装 UPower drop-in）open 未合，PR #13610 已关闭未合并。
本机 4.6.1 的 omarchy-hibernation-setup 只搭链路，不接管 critical action；drop-in 由本仓库 `dot_config/power-policy/` 先行。

**恢复判定标准**：`/sys/power/disk` 不再为 `[disabled]` 即上游到货。
届时跟进动作：确认 Omarchy 内核启用对应 config 或接受 `hibernate=allow_locked_down` 参数、将其加入 `/etc/limine-entry-tool.conf` 的 `KERNEL_CMDLINE[default]`（boot store 会同步进 Type 1 entry）。

## 回退路径

- 仅关 Secure Boot、保留 systemd-boot：`sudo omarchy boot secure disable`，回到未签名 UKI 模式，休眠恢复。引导器不回退。
- 连引导器一起回 Limine：`sudo omarchy boot switch revert`。
- EFI 变量备份：`/var/lib/omarchy/boot/efivars-backup/`。
- 注意：Secure Boot enabled 时 `omarchy-system-factory-reset` 拒绝执行，需先 disable。
- 休眠确需启用且不愿关 SB 时的过渡手段：等 Sean Rhodes 参数进主线并由 Omarchy 采纳；不建议自编译内核。

## 验证清单

- 14 项检查：`sudo omarchy-boot-secure status`，全 PASS 为达标。
- 切换阶段：`omarchy-boot-switch status`，终态 active。
- cmdline 关键参数：`cat /proc/cmdline` 应含 `lockdown=integrity`、`iommu.passthrough=0`、`sysctl.kernel.kexec_load_disabled=1`、`resume=/dev/mapper/root`。
- 休眠状态：`cat /sys/power/disk`，`[disabled]` 为 lockdown 拦截中；变为可选模式即上游落地，可实测 `systemctl hibernate`。
- 低电量动作：`cat /etc/UPower/UPower.conf.d/70-critical-poweroff.conf` 存在且 `journalctl -u upower` 无解析报错；休眠恢复后该文件应改回 Hibernate。
- UEFI 层复核：`bootctl status` 的 Secure Boot 行。

## 与其他记录的关系

`resume=` 与 15G swapfile（`/swap/swapfile`，btrfs 子卷内）是年中电池优化时期搭建的休眠链路，保留不动：swap 兼具内存溢出职责，参数在 SB 下无害，将来解除禁用时链路现成。
显示器面板迁移见 `omarchy-monitors-lua-除管记录.md` 的 4.6 语义重写节；Omarchy 4.6.0 升级引发的 pi 扩展冲突与裁决见 dot_pi/agent/AGENTS.md 与 `dot_pi/web-search.md`。
低电量动作的 UPower drop-in 与 sleep.conf.d 源在 `dot_config/power-policy/`，部署与回退见其 README。
