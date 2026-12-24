#!/system/bin/sh
echo "[ksu] script-start uid=$(id -u) selinux=$(getenforce)"
if ! exec >/data/local/tmp/ksu2.out 2>&1; then exec >/dev/null 2>&1; fi
echo "[ksu] start uid=$(id -u) selinux=$(getenforce)"
grep -E '^(Cap|Seccomp)' /proc/self/status
echo "[ksu] uidline: $(grep -E '^Uid:' /proc/self/status)"
ls -lZ /proc/sys/kernel/kptr_restrict 2>&1
echo 1 > /proc/sys/kernel/kptr_restrict 2>&1; echo "write1 rc=$?"
echo 0 > /proc/sys/kernel/kptr_restrict 2>&1; echo "write0 rc=$?"
echo "[ksu] kptr=$(cat /proc/sys/kernel/kptr_restrict 2>&1)"
echo "[ksu] kptr=$(cat /proc/sys/kernel/kptr_restrict 2>&1)"
echo "[ksu] kallsyms: $(head -1 /proc/kallsyms 2>&1)"
PKG=''
KSUD=''
[ -x "$KSUD" ] || KSUD=/data/local/tmp/ksud
if [ ! -x "$KSUD" ] && [ -n "$PKG" ]; then
  a=$(pm path "$PKG" 2>/dev/null | head -1 | cut -d: -f2)
  if [ -n "$a" ]; then KSUD="$(dirname "$a")/lib/arm64/libksud.so"; fi
fi
if [ ! -x "$KSUD" ]; then
  for p in me.weishu.kernelsu me.weishu.kernelsu.pr com.sukisu.ultra com.sukisu.ultra.pr com.resukisu.resukisu org.bakasu.bakasu com.rifsxd.ksunext com.kowx712.supermanager; do
    a=$(pm path "$p" 2>/dev/null | head -1 | cut -d: -f2)
    if [ -n "$a" ]; then
      k="$(dirname "$a")/lib/arm64/libksud.so"
      if [ -x "$k" ]; then KSUD="$k"; PKG="$p"; break; fi
    fi
  done
fi
if [ ! -x "$KSUD" ]; then
  KSUD=$(find /data/app -path '*/lib/arm64/libksud.so' 2>/dev/null | head -1)
fi
if [ ! -x "$KSUD" ]; then
  for k in $(find /data/app -path '*/lib/arm64/*.so' -size +1000k 2>/dev/null); do
    if grep -aq 'late-load' "$k" 2>/dev/null; then KSUD=$k; break; fi
  done
fi
if [ -z "$PKG" ] && [ -n "$KSUD" ]; then
  case "$KSUD" in
    /data/app/*/lib/*) PKG=$(basename "$(dirname "$(dirname "$(dirname "$KSUD")")")"); PKG=$(echo "$PKG" | cut -d- -f1) ;;
  esac
fi
[ -x "$KSUD" ] || KSUD=/data/local/tmp/ksud
[ -x "$KSUD" ] || KSUD=/data/local/tmp/libksud.so
[ -x "$KSUD" ] || KSUD=/data/adb/ksu/bin/ksud
if [ ! -x "$KSUD" ]; then echo '[ksu] ksud missing'; exit 1; fi
echo "[ksu] ksud=$KSUD pkg=$PKG version=$("$KSUD" --version 2>&1 | head -1)"
if [ -n "$PKG" ]; then
  "$KSUD" late-load --kmi android15-6.6 --allow-shell --package-name "$PKG"
else
  "$KSUD" late-load --kmi android15-6.6 --allow-shell
fi
echo "[ksu] late-load rc=$?"
i=0
while [ $i -lt 50 ]; do
  grep -q '^kernelsu ' /proc/modules && break
  i=$((i+1)); sleep 0.1
done
if grep -q '^kernelsu ' /proc/modules; then echo KSU_LOADED; else echo KSU_MISSING; fi
echo 1 > /sys/fs/selinux/enforce 2>/dev/null
echo "[ksu] enforce=$(getenforce)"
