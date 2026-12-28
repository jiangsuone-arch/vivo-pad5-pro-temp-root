# DPD2429 17.2.14.1 (g817ec2b044e8) 临时 root 载荷

设备：vivo Pad5 Pro / PA2573 / DPD2429E_A_17.2.14.1.W10
内核：`6.6.127-android15-8-g817ec2b044e8-abogki585406832-4k`
日期：2026-12-28 真机成功

## 为什么换链

17.2.14.1 已合入 CVE-2026-98260 修复（`begin_new_exec()` 中的
`posix_cpu_timers_exit` / `exit_itimers` 调用提前到 `de_thread()` 后），
旧 d489 的 own127 链在本版**必败**。本载荷改用 **CVE-2026-143466**（IPv6 socket UAF）。

## 流程

| 步 | 文件 | 说明 |
|---|---|---|
| 1 | `cve143466_x` | NanalyCollins 的 uar143466 利用程序（改名为 cve143466_x），uid 2000 shell 运行 |
| 2 | `cve143466_p` | root_payload：PWN 后提供 127.0.0.1:14444 root shell |
| 3 | `exploit-vivo301` | gate loader（NanalyCollins `loader.base` 重打包），内嵌由官方 ksud 3.3.2 `debug extract-binary android15-6.6_kernelsu.ko` 提取的模块，经 go 开 uapi 7 |
| 4 | `mac_17214.py` | macOS 侧脚本：start exploit、等 `PWN_SUCCESS`、adb forward 14444、发送 gate loader 命令、等 `kernelsu ... Live` / `su -c id` |

## 真机结果（2026-12-28）

- `PWN_SUCCESS` → root shell uid=0, context=u:r:ueventd:s0, SELinux Permissive
- gate loader 约 37 秒：`kernelsu 192512 0 - Live`，`BIND_OK bound=242 missing=0`
- `su -c id` → `uid=0(root) gid=0(root) groups=0(root) context=u:r:ksu:s0`
- `ksud debug info` → `version: 32767`, `uapi_version: 7`, `lkm: true`, `late_load: true`
- KernelSU Manager：v3.3.2 (32767-7)（UAPI 7，必须；v3.3.1 会因 UAPI 5 不匹配而隐藏导航）
- 加载后 SELinux 自动恢复 Enforcing

## 注意

- 临时 root，重启失效；一个开机只能尝试一次（失败就重启）。
- `loader.base` 是 NanalyCollins 的 gate loader；`exploit-vivo301` 已用
  `loader.base` + `kernelsu_new_32767.0.ko` 重打包，无需运行时再解包。
- 若 KernelSU Manager 升级，需重新 `adb shell '/data/adb/ksud debug extract-binary
  android15-6.6_kernelsu.ko /data/local/tmp/kernelsu_new.ko'`，再
  `python3 build_loader.py loader.base kernelsu_new.ko exploit-vivo301`。
- 不依赖旧 d489 的 own127/ic-syms；旧目录仅作历史备份。
