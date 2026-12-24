# vivo临时root — vivo Pad5 Pro (PA2573) 临时 root 工具

macOS 上的命令编排 App + 对应机型的 KernelSU LKM 提权载荷包。App 只负责 adb 命令编排与日志诊断，**不内置漏洞代码**；载荷由 Releases 单独提供。

> 仅用于自有设备的研究/学习。提权属于临时性质，重启即失效；操作前请备份数据。

**目录**：[1. 本机适配信息](#1-本机适配信息实测) · [2. KernelSU 版本信息](#2-kernelsu-版本信息关键) · [3. Releases 内容](#3-releases-内容) · [4. 使用步骤](#4-使用步骤) · [5. 注意事项](#5-注意事项--已知坑) · [6. 符号表可复现性](#6-符号表可复现性)

---

## 1. 本机适配信息（实测）

| 项目 | 值 |
|---|---|
| 机型 | vivo Pad5 Pro |
| 型号代码 | **PA2573** |
| 主板/代号 | **DPD2429** |
| 系统版本 | **DPD2429E_A_17.2.13.1.W10**（Android 17） |
| 内核版本 | `6.6.127-android15-8-gd489d4ad2a70-abogki573773666-4k` |
| 内核 commit | `d489d4ad2a70`（简称 **d489**） |
| 安全补丁 | 2026-11-01 |
| 提权方式 | CVE-2026-98260（POSIX CPU timer UAF）→ own127 fake 链 → KernelSU LKM handoff |
| KernelSU 版本 | 见 [§2 KernelSU 版本信息](#2-kernelsu-版本信息关键) |
| 载荷目录 | `DPD2429_17.2.13.1_d489` |
| root 有效性 | **临时 root，重启失效**；一次开机只能尝试一次（脚本用 `boot_id` 锁） |

验证结果（`su -c id` / `/proc/modules`）：

```text
uid=0(root) gid=0(root) groups=0(root) ... context=u:r:ksu:s0
kernelsu 180224 0 - Live (O)
```

---

## 2. KernelSU 版本信息（关键）

| 项目 | 值 |
|---|---|
| 加载模式 | **LKM（Loadable Kernel Module）越狱模式**，late_load |
| 内核模块 | `kernelsu_patched.ko` |
| 内核侧 `ksud debug info` | `version: 32680` / `uapi_version: 7` / `lkm: true` / `late_load: true` |
| **KernelSU Manager** | **[v3.3.2 (32767-7)](https://github.com/tiann/KernelSU/releases/tag/v3.3.2)** — 必须这个版本（[直接下载 APK](https://github.com/tiann/KernelSU/releases/download/v3.3.2/KernelSU_v3.3.2_32767-release.apk)） |
| UAPI | **7** |

> 版本引用：[KernelSU 官方 Releases](https://github.com/tiann/KernelSU/releases) ｜ [v3.3.2 发布页](https://github.com/tiann/KernelSU/releases/tag/v3.3.2) ｜ [KernelSU issue #4016](https://github.com/tiann/KernelSU/issues/4016)

**别装错 Manager：** v3.3.1 (32680-5, UAPI 5) 会提示「需要更新管理器」，且底部导航 / 超级用户 / 模块 / 设置整条消失（[issue #4016](https://github.com/tiann/KernelSU/issues/4016)，`isFullFeatured=false`）。装完 3.3.2 后若显示「未安装」，强制停止 KernelSU 再打开即可恢复「工作中 [越狱模式]」。不要点 3.3.1 的降级。

---

## 3. Releases 内容

| 文件 | 说明 |
|---|---|
| `vivo-temp-root.dmg` | macOS 应用「vivo临时root」（设置 → 关于里带本项目 GitHub 地址），macOS 13+，arm64，ad-hoc 签名 |
| `DPD2429_17.2.13.1_d489.zip` | 13 个文件的提权载荷包，仅对应 17.2.13.1 / d489 内核 |

载荷包清单：`new127_run.sh`、`own127`、`ic-syms.txt`、`kernelsu_patched.ko`、`ksud331`、`ksu_handoff.sh`、`ksu_stage.sh`、`ic_finish.sh`、`ic_mgr.sh`、`guard.sh`、`dk`、`preload.so`、`ic-syms-boot-derived.txt`、`README.md`。

---

## 4. 使用步骤

1. 下载 Releases 里的 `vivo临时root.dmg`，把 `vivo临时root.app` 拖进「应用程序」。
2. 解压 `DPD2429_17.2.13.1_d489.zip` 到固定目录（不要放在带空格/中文的特殊路径）。
3. 平板开启 USB 调试并授权电脑；确认 `adb` 可用（设置 → 路径 → 填绝对路径，如 `/opt/homebrew/bin/adb`）。
4. 打开 App →「提权流程」→「载荷文件 / 选择…」选中解压后的载荷目录。
5. 点「顺序执行全部」，6 步流程约 1–5 分钟；执行期间保持屏幕常亮、不要锁屏或操作平板。

App 内置 6 步：

1. 环境自检（型号 PA2573、内核 d489、安全补丁、SELinux）
2. 前置设置（关闭 adb_timeout / package_verifier_enable）
3. 推送载荷到 `/data/local/tmp/` 并 chmod
4. 触发提权（`sh new127_run.sh`）
5. 确认 `kernelsu` 已 Live
6. 结果验证（`su -c id`、`/proc/modules`）

重启后重新打开 App 点「顺序执行全部」即可再次获得临时 root；支持无人值守入口：

```sh
VIVOROOT_AUTORUN=1 /Applications/vivo临时root.app/Contents/MacOS/VivoRootTool
```

---

## 5. 注意事项 / 已知坑

- **版本必须严格匹配**：`ic-syms.txt` 是由 17.2.13.1 的 `boot_a.img` 恢复 kallsyms 生成的 d489 符号表。17.2.14.1 的内核是 `g817ec2b044e8-abogki585406832-4k`，符号表不同，**禁止混用**（地址算错可能 kernel panic）。
- `new127_run.sh` 里的 `IC_KSU=1 / IC_RUNTIME_SYMS=… / IC_HANDOFF_PATH=… / IC_ALLOW_ANY_KERNEL=1` 这几个 export 是必需的，不要覆盖成缺少 export 的版本。
- `preload.so` 属于 GhostLock（CVE-2026-43499），本内核已修，不是本链路的 LD_PRELOAD 载荷。
- **不要 `ksud unload`**（实测会 kernel panic）；失败后重启再试，不要在不满足条件时重复触发。
- App 设置 → 关于 中可直接点开本项目 GitHub 地址。
- 所有日志可在「执行日志」页导出，用于排障。

---

## 6. 符号表可复现性

`boot_a.img`（100,663,296 B，SHA-256 `800e5c55943302fb95fa03e90f31a02a10a171b0ba636c44af9208685bf199c8`）
→ Android boot v4 → LZ4 legacy → 36,997,632 B Image → 恢复 110,398 个 kallsyms
→ 生成 66 个必需符号 + `root_user/init_ucounts/init_groups` 3 个 fake-cred 符号。

校验：71 个符号加同一 KASLR slide 后与 `/proc/kallsyms` 实测 **71/71 一致**。

---

## 7. 目录结构

```text
App/源码/                         Swift 源码 + Xcode 工程 + 图标源
Payloads/DPD2429_17.2.13.1_d489/  17.2.13.1 (d489) 提权载荷包
README.md                         本文
```
