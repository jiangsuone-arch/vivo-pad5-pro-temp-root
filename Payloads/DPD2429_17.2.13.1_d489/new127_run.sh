#!/system/bin/sh
# iQOO Neo10 Pro+ / PD2463D / 17.2.9.12
# kernel 6.6.127-android15-8-gd489d4ad2a70-abogki567717946-4k (7946)
# Reference k7 own127 chain (assets copied verbatim from the working APK);
# only orchestration/manager opening is ours.
D=/data/local/tmp
cd "$D" || exit 1
# 让 own127 在拿到 root 后执行 KSU 接管（YcIQRootV2 应用就是这样传的）
export IC_KSU=1
export IC_RUNTIME_SYMS=/data/local/tmp/ic-syms.txt
export IC_HANDOFF_PATH=/data/local/tmp/ksu_handoff.sh
export IC_APP_MANAGES_MANAGER=1
export IC_ALLOW_ANY_KERNEL=1
exec 2>&1
echo "[new127] start kernel=$(uname -r) uid=$(id -u) selinux=$(getenforce 2>/dev/null)"

# Same safety gate as the reference: do not start before 60 s uptime.
i=0
while [ $i -lt 60 ]; do
  UP=$(cut -d. -f1 /proc/uptime 2>/dev/null)
  case "$UP" in ''|*[!0-9]*) UP=0;; esac
  [ "$UP" -ge 60 ] && break
  if [ $((i % 10)) -eq 0 ]; then
    echo "[new127] 等待开机满 60 秒：当前 $UP 秒"
  fi
  sleep 2
  i=$((i+2))
done

if grep -q '^kernelsu ' /proc/modules 2>/dev/null; then
  echo "[new127] KSU already loaded"
  echo "[core] exit=0"
  exit 0
fi

# One real attempt per boot; the chain is probabilistic and repeated runs
# can wedge this kernel.
BOOT=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null || echo unknown)
LOCK="$D/98260_new/.attempt_$BOOT"
mkdir -p "$D/98260_new" 2>/dev/null
if ! mkdir "$LOCK" 2>/dev/null; then
  echo "[new127] 本次开机已经尝试过一次，需冷重启后再试"
  echo "[core] exit=1"
  exit 10
fi

chmod 755 "$D/own127" "$D/dk" 2>/dev/null
chmod 644 "$D/kernelsu_patched.ko" 2>/dev/null
chmod 755 "$D/guard.sh" 2>/dev/null
rm -rf "$D/ksu_final"
rm -f "$D/own127.log" "$D/.lock2" "$D/ksu_slide.txt" "$D/cve-2026-98260.log"
rm -rf "$D/chan"
mkdir -p "$D/chan" 2>/dev/null
chmod 777 "$D/chan" 2>/dev/null
: > "$D/cve-2026-98260.log" 2>/dev/null
chmod 666 "$D/cve-2026-98260.log" 2>/dev/null

echo "[new127] launching reference own127 fake"
(setsid "$D/own127" fake > "$D/own127.log" 2>&1 < /dev/null &)

LAST=0
i=0
while [ $i -lt 240 ]; do
  if grep -q '^kernelsu ' /proc/modules 2>/dev/null; then
    echo "[new127] KSU_LIVE"
    echo "[new127] module=$(grep -m1 '^kernelsu ' /proc/modules 2>/dev/null)"
    echo "--- activation stage tail ---"
    tail -40 /data/local/tmp/ksu_stage.log 2>/dev/null
    echo "[core] exit=0"
    exit 0
  fi
  S=$(wc -c < "$D/cve-2026-98260.log" 2>/dev/null || echo 0)
  case "$S" in ''|*[!0-9]*) S=0;; esac
  if [ "$S" -gt "$LAST" ]; then
    tail -c +$((LAST+1)) "$D/cve-2026-98260.log" 2>/dev/null
    LAST=$S
  fi
  if [ $((i % 20)) -eq 0 ]; then
    echo "[new127] waiting $i s"
  fi
  sleep 1
  i=$((i+1))
done

echo "[new127] FAILED: kernelsu not loaded"
echo "--- own127.log tail ---"
tail -40 "$D/own127.log" 2>/dev/null
echo "--- dk meta ---"
cat "$D/ksu_final/meta.txt" 2>/dev/null
echo "--- dk_baka / own127 stage tail ---"
tail -80 /data/local/tmp/ksu_stage.log 2>/dev/null
echo "--- modules ---"
grep -i kernelsu /proc/modules 2>/dev/null
echo "[core] exit=1"
exit 1
