# VivoRootTool payload — DPD2429 17.2.13.1 (kernel d489d4ad2a70)

> **仅适用于 17.2.13.1 / d489。** 17.2.14.1 / g817 已修复 CVE-2026-98260，本载荷在该版实测失败；请使用 [`../DPD2429_17.2.14.1_g817ec2b_143466`](../DPD2429_17.2.14.1_g817ec2b_143466)。

用于 vivo Pad5 Pro / PA2573 / DPD2429E_A_17.2.13.1.W10、内核
`6.6.127-android15-8-gd489d4ad2a70-abogki573773666-4k` 的临时 root 载荷。

- `ic-syms.txt`：由 17.2.13.1 的 `boot_a.img`
  (sha256 800e5c55943302fb95fa03e90f31a02a10a171b0ba636c44af9208685bf199c8)
  离线恢复 kallsyms 生成，并与 17.2.13.1 旧表逐条一致，也与当机
  `/proc/kallsyms + slide` 实测 71/71 对上。
- `own127` + `new127_run.sh` + `ksu_stage.sh`/`ksu_handoff.sh`/`dk`/`guard.sh`：
  CVE-2026-98260 链与 KernelSU LKM 接管。
- `kernelsu_patched.ko`、`ksud331`、其它脚本：接手 KernelSU 用。
- 运行方式：VivoRootTool 已把「推送载荷」步骤设为 `adb push {{PAYLOAD}}/. /data/local/tmp/`，
  「触发提权」步骤执行 `adb shell 'cd /data/local/tmp && sh new127_run.sh'`。
- 验证：2026-12-24 10:15，重启后自动跑完整流程 6/6 success；
  `su -c id` = uid=0 (context u:r:ksu:s0)，`kernelsu … Live (O)`。

注意：临时 root，重启失效；同一开机只允许尝试一次。
