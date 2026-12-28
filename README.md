# vivo临时root — vivo Pad5 Pro (PA2573) 临时 root 工具

macOS 上的命令编排 App（v1.1）+ 对应机型的 KernelSU LKM 提权载荷包。App 只负责 adb 命令编排与日志诊断，**不内置漏洞代码**；载荷按系统版本分目录提供。

> 仅用于自有设备的研究/学习。提权属于临时性质，重启即失效；操作前请备份数据。

**目录**：[1. 本机适配信息](#1-本机适配信息实测) · [2. KernelSU 版本信息](#2-kernelsu-版本信息关键) · [3. 载荷与发布物](#3-载荷与发布物) · [4. 使用步骤](#4-使用步骤) · [5. 注意事项 / 已知坑](#5-注意事项--已知坑) · [6. 为什么换了利用链](#6-为什么换了利用链17.2.13.1--17.2.14.1) · [7. 目录结构](#7-目录结构)

---

## 1. 本机适配信息（实测）

| 项目 | 值 |
|---|---|
| 机型 | vivo Pad5 Pro |
| 型号代码 | **PA2573** |
| 主板/代号 | **DPD2429** |
| 系统版本 | **DPD2429E_A_17.2.14.1.W10**（Android 17） |
| 内核版本 | `6.6.127-android15-8-g817ec2b044e8-abogki585406832-4k` |
| 内核 commit | `g817ec2b044e8`（简称 **g817**） |
| 提权方式 | **CVE-2026-143466**（IPv6 socket UAF）→ uid0 root shell（127.0.0.1:14444）→ gate loader → 官方 KernelSU 3.3.2 模块 |
| 当前有效载荷 | `Payloads/DPD2429_17.2.14.1_g817ec2b_143466` |
| 历史载荷 | `Payloads/DPD2429_17.2.13.1_d489` — **仅 17.2.13.1 / d489 可用**，禁止用于 17.2.14.1 |
| root 有效性 | **临时 root，重启失效**；一次开机只能尝试一次 |

真机验证结果（2026-12-28，干净重启后 App 6/6 success，trigger 4.2s / handoff 16.5s）：

```text
PWN_SUCCESS → root shell uid=0, context=u:r:ueventd:s0
kernelsu 192512 0 - Live
su -c id → uid=0(root) gid=0(root) groups=0(root) ... context=u:r:ksu:s0
ksud debug info → version: 32767 / uapi_version: 7 / lkm: true / late_load: true
SELinux: Enforcing
```

---

## 2. KernelSU 版本信息（关键）

| 项目 | 值 |
|---|---|
| 加载模式 | **LKM（Loadable Kernel Module）越狱模式**，late_load |
| 内核模块 | `kernelsu_new_32767.ko`（官方 ksud 3.3.2 提取的 `android15-6.6_kernelsu.ko`，uapi 7），已重打包进 `exploit-vivo301` |
| 内核侧 `ksud debug info` | `version: 32767` / `uapi_version: 7` / `lkm: true` / `late_load: true` |
| **KernelSU Manager** | **[v3.3.2 (32767-7)](https://github.com/tiann/KernelSU/releases/tag/v3.3.2)** — 必须这个版本（[直接下载 APK](https://github.com/tiann/KernelSU/releases/download/v3.3.2/KernelSU_v3.3.2_32767-release.apk)） |
| UAPI | **7** |

> 版本引用：[KernelSU 官方 Releases](https://github.com/tiann/KernelSU/releases) ｜ [v3.3.2 发布页](https://github.com/tiann/KernelSU/releases/tag/v3.3.2) ｜ [KernelSU issue #4016](https://github.com/tiann/KernelSU/issues/4016)

**别装错 Manager：** v3.3.1 (32680-5, UAPI 5) 会提示「需要更新管理器」，且底部导航 / 超级用户 / 模块 / 设置整条消失（issue #4016，`isFullFeatured=false`）。装完 3.3.2 后若显示「未安装」，强制停止 KernelSU 再打开即可恢复「工作中 [越狱模式]」。不要点 3.3.1 的降级。

---

## 3. 载荷与发布物

| 路径 | 说明 |
|---|---|
| `Payloads/DPD2429_17.2.14.1_g817ec2b_143466/` | **当前有效**：CVE-2026-143466 + gate loader + 官方 KSU 3.3.2 模块，10 个文件 |
| `Payloads/DPD2429_17.2.13.1_d489/` | 历史：仅 17.2.13.1 / d489 内核（CVE-2026-98260 / own127 链） |
| `App/源码/` | macOS App v1.1 的 Swift 源码 + Xcode 工程 + 图标源 |
| `Inputs/ic-syms-17214.txt` | 由 17.2.14.1 boot 恢复的 71 符号表（仅供研究/复现，新链不依赖它） |

当前载荷清单：`cve143466_x`、`cve143466_p`、`exploit-vivo301`、`kernelsu_new_32767.ko`、`loader.base`、`mac_17214.py`、`start_uar.sh`、`build_loader.py`、`SHA256SUMS`、`README.md`。

**发布物**：[v1.1.0 Release](https://github.com/jiangsuone-arch/vivo-pad5-pro-temp-root/releases/tag/v1.1.0) 提供 `vivo-temp-root.dmg`（App v1.1）与 `DPD2429_17.2.14.1_g817ec2b_143466.zip`；旧 [v1.0.0 Release](https://github.com/jiangsuone-arch/vivo-pad5-pro-temp-root/releases/tag/v1.0.0) 的 `vivo-temp-root.dmg` / `DPD2429_17.2.13.1_d489.zip` 仅对应 17.2.13.1 / d489，禁止用于 17.2.14.1。

**第三方许可**：`cve143466_x` / `cve143466_p` / `loader.base` 基于 [NanalyCollins/cve-2026-143466-sukisu-nova](https://github.com/NanalyCollins/cve-2026-143466-sukisu-nova) v1.1.1 的 g817 适配资产，遵循 **AGPL-3.0**；见 `THIRD_PARTY_NOTICES.md` 与 `LICENSE_NanalyCollins_AGPL3.txt`。

---

## 4. 使用步骤

1. 安装 [v1.1.0 Release](https://github.com/jiangsuone-arch/vivo-pad5-pro-temp-root/releases/tag/v1.1.0) 的 `vivo-temp-root.dmg`（App v1.1），拖进「应用程序」；也可自行用 Xcode 编译 `App/源码/VivoRootTool.xcodeproj`。
2. 解压 `DPD2429_17.2.14.1_g817ec2b_143466.zip` 到固定目录（不要放在带空格/中文的特殊路径）。
3. 平板开启 USB 调试并授权电脑；确认 `adb` 可用（设置 → 路径 → 填绝对路径，如 `/opt/homebrew/bin/adb`）。
4. 打开 App →「提权流程」→「载荷文件 / 选择…」选中上述载荷目录。
5. 点「顺序执行全部」，6 步流程约 1 分钟；执行期间保持屏幕常亮、不要锁屏或操作平板。

App 内置 6 步（v1.1）：

1. 环境自检（型号 PA2573、内核必须含 `g817ec2b044e8`，否则退出 1）
2. 前置设置
3. 推送 `DPD2429_17.2.14.1_g817ec2b_143466/` 到 `/data/local/tmp/` 并 chmod
4. `python3 mac_17214.py exploit {{ADB}}`（等 uptime ≥ 60s → `uar143466` → `PWN_SUCCESS`）
5. `python3 mac_17214.py handoff {{ADB}}`（adb forward 14444 → root shell → `exploit-vivo301 fake` → 等 `kernelsu Live` / `su`）
6. 结果验证（`su -c id`、`ksud debug info`、`/proc/modules`）

重启后重新打开 App 点「顺序执行全部」即可再次获得临时 root。无人值守入口：

```sh
open -n --env VIVOROOT_AUTORUN=1 ~/Applications/vivo临时root.app
```

> 直接执行二进制的 `VIVOROOT_AUTORUN=1 .../MacOS/VivoRootTool` 不会建窗口、`.task` 不触发；必须用上面的 `open -n --env` 方式。

---

## 5. 注意事项 / 已知坑

- **版本必须严格匹配**：17.2.14.1 已修复 CVE-2026-98260，旧 own127 / `ic-syms` 链在本版实测两轮均失败（`no verified slide` → `KERNELSU_NOT_LOADED`），**不是调参能救**，必须用 143466 载荷。
- 不要把 `Payloads/DPD2429_17.2.13.1_d489/` 当成 17.2.14.1 的载荷发，也不要把旧 own127 g817 版当有效载荷发。
- `new127_run.sh` 的 `IC_KSU=1 / IC_RUNTIME_SYMS=… / IC_HANDOFF_PATH=… / IC_ALLOW_ANY_KERNEL=1` 几个 export 仅对旧 d489 链有意义，别混进新链。
- `preload.so` 属于 GhostLock（CVE-2026-43499），本内核已修，不是新链路的载荷。
- **不要 `ksud unload`**（实测会 kernel panic）；失败后重启再试，一个开机只尝试一次。
- `adb forward` 的本地端口在设备 14444 还没起来时也会连接成功 → `mac_17214.py` 先 `id; echo __PORT_READY__` 握手。
- App 设置 → 关于 中可直接点开本项目 GitHub 地址；所有日志可在「执行日志」页导出用于排障。

---

## 6. 为什么换了利用链（17.2.13.1 → 17.2.14.1）

17.2.14.1 内核在 `begin_new_exec()` 中把 `posix_cpu_timers_exit` / `exit_itimers` 提前到 `de_thread()` 之后，合入 CVE-2026-98260 修复；旧 d489 的 own127 fake 链因此失效。证据见 [`Docs/02_旧链为何失效-证据.md`](Docs/02_旧链为何失效-证据.md)，成功/失败日志摘要见 [`Docs/03_验证记录-20261228.md`](Docs/03_验证记录-20261228.md)。

新链改用公开项目 NanalyCollins 的 g817 适配资产（CVE-2026-143466，IPv6 socket UAF）→ 127.0.0.1:14444 root shell → gate loader 加载官方 KernelSU 3.3.2 6.6 模块（387,560 B）。`loader.base` 与官方 `kernelsu_new_32767.ko` 已重打包成 `exploit-vivo301`，运行时无需再解包；管理器升级后可用 `build_loader.py` 重新打包。

历史 boot 与符号表复现（仅作研究，新链不需要）：`Inputs/ic-syms-17214.txt` 由 `boot_17214.img`（100,663,296 B，SHA-256 `718bb3d5d9d7e41f25318229b9f6aabc0382745defa886520091547e8fbbd8b7`，Android boot v4 → LZ4 legacy → 36,997,632 B Image → 110,410 个 kallsyms）恢复出 71 个符号，相对 d489 有 41 个地址变化。

---

## 7. 目录结构

```text
App/源码/                                     Swift 源码 + Xcode 工程 + 图标源
Payloads/DPD2429_17.2.14.1_g817ec2b_143466/   17.2.14.1 (g817) 当前有效载荷
Payloads/DPD2429_17.2.13.1_d489/               17.2.13.1 (d489) 历史载荷
Docs/                                          旧链失效证据与验证记录
Inputs/ic-syms-17214.txt                       17.2.14.1 符号表（研究用）
THIRD_PARTY_NOTICES.md / LICENSE_*AGPL3.txt    第三方来源与许可
README.md                                      本文
```
