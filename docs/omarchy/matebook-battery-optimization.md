# MateBook 续航优化盘问与实施记录

> 盘问日期：2026-09-19 夜至 2026-09-20
> 机器：HUAWEI MateBook（BOM-WXX9 / M1010），Ryzen 5 5500U，14 GiB
> 系统：Omarchy（Arch），内核 linux-omarchy 7.2.5-3（2026-09-18 起）
> 方法：grilling 逐轮盘问 + journal/upower 历史取证 + 逐项改动配验证与回退

## 结论先行

续航无单一元凶，是“电池老化 + 长期结构性耗电 + 若干可修项”的叠加。电池健康度 71.9%（39.74/55.24 Wh，271 循环）是不可逆底盘；本次修掉/接管的有：电池时 CPU boost 不关（已装自动规则）、mihomo 的 DoT 直连 IP 触发 TUN 探测警告风暴（已移除该 fallback）、文件索引器电池上照常索引（已关）、无功率观测手段（已建常驻采样）。内核切换（9-18）对放电率的影响在数据上高度可疑（见下表）但未定罪，对照实验待数据积累后决定。

**2026-12-12 复盘**：三个悬项收口，一个结论修正。修正：充电阈值“无约束力”只对 BAT1 的 sysfs 与 upower 两个通道成立，huawei-wmi 平台接口（charge_control_thresholds）实证生效，现由 Omarchy `omarchy battery limit` 命令管理（状态 on，threshold 40-70）。
收口：待机耗电实测 0.6-1.1%/h（0.25-0.45 W），无需优化。实证：档位闭环工作正常，12-12 电池重负载会话全程 power-saver 生效，boost 关闭、CPU 约 2.05 GHz 封顶、峰值 19 W。
电池健康度 71.5%（39.5/55.2 Wh，315 循环），较 9 月 271 循环的 71.9% 仅降 0.4 个百分点，老化速度正常。

## 放电数据（upower 历史，已过滤 0 值坏点）

| 日期 | 放电采样均值 | 内核 | 备注 |
|------|------------|------|------|
| 09-13 | 8.81 W | 7.2.3-arch1-3 | |
| 09-14 | 8.41 W | 7.2.3-arch1-3 | |
| 09-15 | 10.37 W | 7.2.3-arch1-3 | |
| 09-16 | 13.36 W | 7.2.3-arch1-3 | 晚间安装并反复测试动态壁纸（journal 佐证） |
| 09-17 | 9.39 W | 7.2.3-arch1-3 | |
| 09-18 | 15.58 W | 08:44 起切 7.2.5-3-omarchy | 白天仍为旧内核 |
| 09-19 | 14.78 W | 7.2.5-3-omarchy | 用户报告“续航不好（今天下午开始）” |
| 09-20 | 11.10 W | 7.2.5-3-omarchy | 改动于 19:53 后陆续落地，未覆盖全天 |

9-18/19 相比 9-13/14/17 平均高约六成，方向与内核切换吻合，但均值混淆使用强度（9-18/19 电池使用时长也更长），不能定罪。最干净的对照是挂起时段功率（负载无关），留待 power-log 积累后做旧内核对照实验（limine 可选旧内核或 snapper 快照启动）。

## 排除项（取证后否决）

| 嫌疑 | 证据 | 结论 |
|------|------|------|
| 充电阈值削减可用容量 | sysfs 报 40-70、upower 报 75-80，实测一路充到 100% 才停 | 2026-09 结论：两接口均无约束力，排除。2026-12 修正：BAT1 sysfs 与 upower 无约束力维持，huawei-wmi 平台接口经 omarchy battery limit 实证生效，12-12 凌晨开机停在 70% 为直接证据，限充已开启（threshold 40-70） |
| mihomo 日志风暴是“这几天的变化” | 9-14 有 77 万行、9-17 有 63.5 万行，9-19 反而 2.8 万 | 长期现象，但仍是真实耗电项，已修（见下） |
| xkbcomp 键位重编译、DNS 降级 | 每天都有，量级稳定 | 长期现象，非变化点 |
| 动态壁纸、workbuddy 常驻 | 壁纸服务自 9-16 晚测试后未再运行；workbuddy 未常驻 | 排除 |
| 用户误设充电阈值 | 用户确认非其所设 | 与实测“不生效”互洽 |

## 已落地改动

| 项 | 内容 | 落点 | 验证 | 回退 |
|----|------|------|------|------|
| battery-boost | udev 规则：拔电关 CPU boost，插电恢复。**2026-09-27 已退役**，理由见下方“退役记录” | 系统侧 `/usr/local/bin/battery-boost.sh`、`/etc/udev/rules.d/99-battery-boost.rules`（源 `dot_config/battery-boost/` 已删除） | 退役后验证：电池上 `powerprofilesctl set` 不再报 `policyN/boost: Invalid argument` | 恢复 `git checkout` 源目录 + `deploy.sh`（需先确认上游 MR #235 状态） |
| mihomo DoT 移除 | fallback 去掉 `tls://8.8.4.4:853`，保留两个 DoH 域名源 | `/etc/mihomo/config.yaml`（源：[dot_config/clash-meta](../../dot_config/clash-meta/)） | 下次挂起恢复/换网后 `get empty name` 日志量 | 恢复 `config.yaml.bak-20260920` |
| localsearch 电池不索引 | `index-on-battery=false` | dconf（gsettings） | 电池时段索引日志消失 | 设回 true |
| power-log 常驻采样 | systemd user 服务，5 秒粒度记录功率/电量/频率/负载/GPU | `~/.local/bin/power-log.sh`、`~/.config/systemd/user/power-log.service`（源：[dot_local/bin](../../dot_local/bin/)、[dot_config/systemd](../../dot_config/systemd/)） | `~/.local/state/power-log/*.csv` 持续落盘 | `systemctl --user disable --now power-log` |
| critical-poweroff drop-in | 2026-12-12 落地：UPower drop-in 把低电量动作从 Auto 钉成 PowerOff（lockdown 禁休眠后 Auto 退化为挂起且挂不住，凌晨事故实证，根因见 [secure-boot 记录](omarchy-secure-boot切换与休眠冲突记录.md)的低电量事故节）；sleep.conf.d 的 HibernateDelaySec 一并纳管 | 系统侧 `/etc/UPower/UPower.conf.d/70-critical-poweroff.conf`、`/etc/systemd/sleep.conf.d/10-hibernate-delay.conf`（源 [dot_config/power-policy](../../dot_config/power-policy/README.md)） | upower 重启无解析报错；真实动作在下次电量触底表现为自动干净关机 | 删两份 drop-in 文件并 `systemctl restart upower`；休眠恢复后应把动作改回 Hibernate |

## 退役记录

**battery-boost 退役（2026-09-27）**：它与 omarchy-power-profiles-daemon（PPD，4.5 起由 Omarchy 构建替代 stock）双头控制 boost 冲突。
内核语义是全局 boost=0 时对任意 per-policy boost 属性的任何写入都返回 EINVAL，
而 PPD 0.30 把 boost 写失败当 fatal、直接中止整个档位应用：只要 battery-boost 在电池上把全局 boost 置 0，
PPD 切档就必然失败（插拔瞬间则是与 udev 异步的竞速），电池开机时 PPD 初始应用也失败。
上游已确认根因（issue #172/#188/#189，MR #235 “amd-pstate: don’t fail profile switch when boost is disabled globally”，
2026-08-13 提交时尚未合并发布），Kali bug #9784 独立复现。
退役决策：battery-boost 的目标（电池关 boost）已包含在 Omarchy 记忆的 `battery=power-saver` 档内
（PPD 对 power-saver 写 boost=0），由 Omarchy shell（`UPower.OnBattery` → `omarchy-powerprofiles-set` → PPD）作为唯一权威。
语义变化：boost 改为跟档位走，电池上手动切 balanced 会重新打开 boost；
若将来需要“电池强制关 boost”硬规则，须等 MR #235 发布后再评估。

## 待数据再定

- **内存项**（swappiness/THP/beatoraja JVM）：逐项 A/B 实测，收益不明确即回退。

## 已收口（2026-12-12）

- **待机耗电**：power-log 跨夜挂起间隙实测 0.6-1.1%/h，折合 0.25-0.45 W，s2idle 状态良好，唤醒源与设备挂起配置不再立项。
  独立复算互证：19 段真实挂起共 54.1h，功率中位 0.37 W、平均 0.50 W，总耗约 29 Wh，占同期放电总量 2083 Wh 的 1.4%。
  另有 9 段 1.5~4.6 W 的半醒态挂起（集中在 9 月底 10 月中傍晚），属关键动作未生效而非待机功率问题，见 [secure-boot 记录](omarchy-secure-boot切换与休眠冲突记录.md)的低电量事故节。
- **内核对照**：现内核 7.3.6-17-omarchy，12-12 重负载会话 13.4 W 落在 9 月 8.8-15.6 W 历史区间内，9-18 异常未复现，干净对照撤销排队，再现异常再立题。
  分期空闲段补测（load1 不超过 0.35 的中位）：7.2.5-3 为 3.54 W、7.2.8-9 为 4.02 W、7.2.15 为 4.60 W，单调走高约三成，但与 4.5 到 4.6 升级、Secure Boot 切换同期，power-log 只记电池端功率，无法把内核从桌面环境变化里分离出来，维持不排队；7.3.6 空闲样本（当前为零）积累后顺带复核。
- **WiFi powersave**：不采纳。Omarchy 全局强制关闭（/etc/NetworkManager/conf.d/omarchy-wifi-powersave.conf，wifi.powersave = 2），官方理由是省电仅瓦特零头、代价 20-300 ms 空闲链路延迟尖峰与 Intel 固件掉链。
  本机网卡 Realtek RTL8822CE 不在 Omarchy 唯一白名单（AX211）内，收益 0.3-0.5 W（轻载底盘约 5%）压不过稳定性风险。

## 更激进限制策略盘点（2026-12-12，均不采纳）

配置面在 PPD 档位与硬件限充之外的可选项，按激进度排列：

| 策略 | 机制与预期收益 | 否决理由 |
|------|------|------|
| scaling_max_freq 电池侧封顶（如 1.6 GHz） | udev 规则跟电源事件写 cpufreq 上限，重负载可省 2-4 W | 唯一有实义的一档，但代价正是电池上重负载场景的性能，未实施，需要时配 power-log A/B 再立项 |
| ryzenadj STAPM/cTDP 封顶 | 整 APU 功率预算硬上限，比频率封顶更彻底 | 内核 lockdown integrity 挡 MSR 写，放行需 msr.allow_writes=on，属主动绕过 lockdown 的安全回退；且 Lucienne 的 stapm-limit 在上游支持矩阵标注效果存疑（fast-limit 可用），收益与频率封顶同质，否 |
| ASPM policy=powersave / powersupersave | PCIe 链路空闲省瓦特级 | rtw88 上游 2026 年仍在给 RTL8822CE 机型加禁 ASPM 的 DMI quirk（8 月 ASUS TUF FA506IH、11 月 HP 15s-fr5xxx，ASPM 加深 LPS 令固件无法唤醒），本卡有案底，否 |
| TLP 常驻 | 聚合电池策略守护进程 | 与 PPD 双头控制，重蹈 battery-boost 覆辙，现有收益已入账，否 |
| 核心离线（cpuN/online） | 减少并发核数 | 现代 AMD 空闲 C-state 收得很好，空闲收益近零、突发性能受损，纯亏，否 |

结论：比当前更狠的杠杆只剩“用性能换瓦数”一类，与电池上的实际用途（重负载）直接冲突，全部不采纳。轻载侧省电的实际大头是屏幕亮度，属使用习惯，不在配置面。

## 观测口径

power-log 的 CSV 每行：`ts,time,status,current_uA,voltage_uV,watts,capacity_pct,cpu_mhz_avg,load1,gpu_busy_pct`。功率由电池端电流电压乘积计算（µA×µV），与 upower 的 energy-rate 同源不同采样，交叉验证用两者差值。
> 复盘：2026-12-12（限充通道修正、待机耗电收口、档位闭环实证、更激进策略盘点）
| 12-12 | 13.4 W | 7.3.6-17-omarchy | 凌晨重负载会话（load 5-13、GPU 20-35%），功率积分口径，取样自 power-log 全样本；电量百分比口径为 15.7 W，差 17%，系老电池负载压降令百分比偏悲观 |
