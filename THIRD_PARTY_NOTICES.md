# Third-party notices

- `cve143466_x` (`uar143466`), `cve143466_p` (`root_payload`), `loader.base`, and the gate-loader
  repacking approach are from **NanalyCollins/cve-2026-143466-sukisu-nova** v1.1.1,
  licensed **AGPL-3.0** (see `LICENSE_NanalyCollins_AGPL3.txt`):
  https://github.com/NanalyCollins/cve-2026-143466-sukisu-nova
  (assets taken from its `cve143466-sukisu-nova-v1.1.1.apk`).
- The gate-loader payload embeds the official KernelSU 3.3.2 android15-6.6 kernel module
  extracted with `/data/adb/ksud debug extract-binary android15-6.6_kernelsu.ko`
  (KernelSU: https://github.com/tiann/KernelSU, GPL-2.0).
- `loader.base` also contains SukiSU Nova's loader code; SukiSU Nova is a KernelSU fork (GPL).
- Old d489 `own127`/ic-timer payload and prior work were already described in the 2026-12-24 bundle.
