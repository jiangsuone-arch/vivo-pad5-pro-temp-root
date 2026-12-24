#!/system/bin/sh
# ic_finish.sh -- finish an YcIQRoot / ic-timer run.
# version 1.1.0  2026-11-18
#
# The core (ic-timer) owns the last word on the manager: once `kernelsu`
# becomes resident it does one `am force-stop <pkg>` + one `am start -n
# me.weishu.kernelsu/.ui.MainActivity`.  That single start is what fails
# silently on HyperOS / ColorOS / OriginOS.
#
# Run this after the core has exited (or after the App's own force-stop +
# Intent step).  It waits for the module to be really resident, makes sure the
# userspace su exists, then hands the launch to ic_mgr.sh -- which keeps a live
# instance, replaces a stale one, and retries three launch methods per round.
#
# Safe to run repeatedly: it never re-runs the exploit and never reboots.
#
# usage:
#   sh ic_finish.sh [--pkg PKG] [--wait-mod 60] [--wait-su 60] [--rounds 3]
#
# exit: 0 ok | 2 module not resident | 4 could not launch

PKG=""
WAIT_MOD=60
WAIT_SU=60
ROUNDS=3
RESTART=0
SELF_DIR=$(dirname "$0")

while [ $# -gt 0 ]; do
    case "$1" in
        --pkg)      PKG="$2"; shift 2 ;;
        --wait-mod) WAIT_MOD="$2"; shift 2 ;;
        --wait-su)  WAIT_SU="$2"; shift 2 ;;
        --rounds)   ROUNDS="$2"; shift 2 ;;
        --restart)  RESTART=1; shift ;;
        -h|--help)
            echo "usage: sh ic_finish.sh [--pkg PKG] [--wait-mod 60] [--wait-su 60] [--rounds 3] [--restart]"
            exit 0 ;;
        *) shift ;;
    esac
done

log() { echo "[fin] $*"; }

MGR="$SELF_DIR/ic_mgr.sh"
[ -f "$MGR" ] || MGR=/data/local/tmp/ic_mgr.sh

log "start uid=$(id -u) selinux=$(getenforce 2>/dev/null) pkg=${PKG:-auto}"

# --------------------------------------------------- 1. module must be live
i=0
while [ "$i" -lt "$WAIT_MOD" ]; do
    if grep -qiE '^(kernelsu|ksu|sukisu)[[:space:]]' /proc/modules 2>/dev/null; then
        break
    fi
    i=$((i + 1))
    sleep 1
done
if ! grep -qiE '^(kernelsu|ksu|sukisu)[[:space:]]' /proc/modules 2>/dev/null; then
    log "module not resident after ${WAIT_MOD}s -- the exploit did not reach late-load"
    log "hint: cold reboot, then run the chain once; do not retry on the same boot"
    echo "MGR_RESULT=NOMODULE"
    exit 2
fi
log "module resident after ${i}s: $(grep -iE '^(kernelsu|ksu|sukisu)' /proc/modules 2>/dev/null | head -n 1)"

# ------------------------------------------------------- 2. userspace su
su_ok() {
    # timeout: a su that is not authorised yet would otherwise sit on the
    # prompt forever and hang the whole finish step.
    for _s in /data/adb/ksu/bin/su /system/bin/su $(command -v su 2>/dev/null); do
        [ -x "$_s" ] || continue
        timeout 8 "$_s" -c id 2>/dev/null | grep -q 'uid=0' && return 0
    done
    timeout 8 /data/adb/ksu/bin/ksud su -c id 2>/dev/null | grep -q 'uid=0' && return 0
    return 1
}

j=0
while [ "$j" -lt "$WAIT_SU" ]; do
    su_ok && break
    j=$((j + 1))
    sleep 1
done

if su_ok; then
    log "su usable after ${j}s: $(timeout 8 /data/adb/ksu/bin/su -c id 2>/dev/null | head -n 1)"
    echo "FIN_SU=ok"
else
    log "su not usable yet after ${WAIT_SU}s (the manager can install it from its jailbreak page)"
    echo "FIN_SU=pending"

    # Only when the userspace binary is missing: ask the manager's own ksud to
    # install it.  Never when su already works -- a redundant install on a live
    # KernelSU has been seen to trigger a soft reboot.
    if [ ! -x /data/adb/ksu/bin/su ]; then
        _k=""
        for _c in /data/adb/ksu/bin/ksud /data/adb/ksud; do
            [ -x "$_c" ] && { _k="$_c"; break; }
        done
        if [ -n "$_k" ]; then
            log "running $_k install (userspace su missing)"
            timeout 180 "$_k" install 2>&1 | sed 's/^/[fin]   /'
        else
            log "no ksud found; install happens inside the manager"
        fi
    fi
fi

# --------------------------------------------------------------- 3. launch
if [ "$RESTART" = "1" ]; then
    # --restart: whatever is alive now is suspect (e.g. the manager is up but
    # still shows "kernel module needs update").  --since 1 makes every
    # existing instance count as stale, so ic_mgr replaces it cleanly.
    SINCE=1
    log "restart requested: any existing instance will be replaced"
else
    # Default: the core has already done its force-stop, so whatever is alive
    # is either a fresh (good) instance or nothing.  Keep it, bring it to the
    # front, and let the 3 s stability check catch a dead-fd zombie.
    SINCE=$(awk '{printf "%d", $1 * 100}' /proc/uptime 2>/dev/null)
    [ -n "$SINCE" ] || SINCE=0
fi

if [ "$RESTART" = "1" ]; then
    sh "$MGR" --pkg "$PKG" --since "$SINCE" --rounds "$ROUNDS"
else
    sh "$MGR" --pkg "$PKG" --since "$SINCE" --rounds "$ROUNDS" --keep
fi
RC=$?

log "exit=$RC"
exit $RC
