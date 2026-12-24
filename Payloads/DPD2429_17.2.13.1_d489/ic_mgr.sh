#!/system/bin/sh
# ic_mgr.sh -- robust manager launch for the YcIQRoot / ic-timer chain.
# version 1.2.0  2026-11-18
#
# Why this file exists
#   The chain used to run exactly one `am force-stop <pkg>` followed by one
#   `am start -n me.weishu.kernelsu/.ui.MainActivity`.  On HyperOS / ColorOS /
#   OriginOS that is a single point of failure:
#     * the component is hard-coded, so every non-official fork is unlaunchable
#     * a blocked start (self-start / background-start policy) is silent
#     * a failed force-stop used to abort the launch completely
#   This script keeps the useful half (replace a stale, dead-fd instance) and
#   replaces the fragile half with a verified launch matrix.
#
# What it does
#   1. resolves the real launcher component with `cmd package resolve-activity`
#   2. a process started AFTER --since is considered live: keep it, only bring
#      it to the front; a process started BEFORE --since is stale: replace it
#   3. per round: am start -n  ->  monkey -p  ->  am start -p, each verified
#      with pidof, plus a 2 s stability check (the "opens then closes itself"
#      dead-fd symptom shows up here instead of in the user's face)
#   4. prints a machine readable verdict; never claims a success it did not see
#
# usage:
#   sh ic_mgr.sh [--pkg PKG] [--since TICKS] [--rounds N] [--keep] [--quiet]
#     --pkg PKG      manager package; default: auto-detect a KSU-family manager
#     --since TICKS  /proc/uptime tick (seconds*100) when this root run began.
#                    Any manager process started after it is treated as live.
#                    0 / omitted = conservative: never treat an instance as
#                    stale (same behaviour as the old chain, minus the risk).
#     --rounds N     launch rounds, default 3
#     --keep         never force-stop, even a stale instance
#     --quiet        only print the MGR_* result lines
#
# exit: 0 launched or already live | 2 could not launch | 3 manager not installed
#
# The MGR_* lines are stable: MGR_RESULT, MGR_PKG, MGR_PID, MGR_VIA, MGR_ACT,
# MGR_ROUNDS, MGR_STALE, MGR_STABLE, MGR_LOG.

PKG=""
SINCE=0
ROUNDS=3
KEEP=0
QUIET=0

while [ $# -gt 0 ]; do
    case "$1" in
        --pkg)    PKG="$2"; shift 2 ;;
        --since)  SINCE="$2"; shift 2 ;;
        --rounds) ROUNDS="$2"; shift 2 ;;
        --keep)   KEEP=1; shift ;;
        --quiet)  QUIET=1; shift ;;
        -h|--help)
            echo "usage: sh ic_mgr.sh [--pkg PKG] [--since TICKS] [--rounds N] [--keep] [--quiet]"
            exit 0 ;;
        *) shift ;;
    esac
done

case "$SINCE" in
    ''|*[!0-9]*) SINCE=0 ;;
esac
case "$ROUNDS" in
    ''|*[!0-9]*) ROUNDS=3 ;;
esac

log() {
    [ "$QUIET" = "1" ] || echo "[mgr] $*"
}

now_ticks() {
    # /proc/uptime has 0.01 s resolution; Android arm64 CLK_TCK is 100, so
    # seconds*100 is exactly the unit of /proc/<pid>/stat field 22.
    awk '{printf "%d", $1 * 100}' /proc/uptime 2>/dev/null
}

pids_of() {
    _p=$(pidof "$1" 2>/dev/null)
    if [ -z "$_p" ]; then
        _p=$(ps -A -o PID,NAME 2>/dev/null | awk -v n="$1" '$2 == n {print $1}')
    fi
    echo "$_p"
}

have_pid() {
    [ -n "$(pids_of "$1")" ]
}

first_pid() {
    pids_of "$1" | awk '{print $1}' | head -n 1
}

# field 22 of /proc/<pid>/stat = starttime in clock ticks since boot.
# comm sits in parentheses and may contain spaces, so drop everything up to
# the LAST ')' first -- after that the starttime is field 20.
proc_start() {
    _f="/proc/$1/stat"
    [ -r "$_f" ] || { echo 0; return 1; }
    sed 's/.*) //' "$_f" 2>/dev/null | awk '{print $20}'
}

installed() {
    pm path "$1" 2>/dev/null | grep -q '^package:'
}

detect_pkg() {
    # Every candidate first, narrowed by name, then prefer the one that really
    # ships libksud.so (that is the manager, and it is what the handoff needs).
    _hits=""
    for _p in $(pm list packages 2>/dev/null | sed 's/^package://'); do
        case "$_p" in
            *kernelsu*|*sukisu*|*bakasu*|*ksunext*|*resukisu*|*sakisu*) _hits="$_hits $_p" ;;
        esac
    done
    [ -n "$_hits" ] || return 1
    for _p in $_hits; do
        _apk=$(pm path "$_p" 2>/dev/null | head -n 1 | sed 's/^package://')
        [ -n "$_apk" ] || continue
        if [ -f "$(dirname "$_apk")/lib/arm64/libksud.so" ]; then
            echo "$_p"
            return 0
        fi
    done
    for _p in $_hits; do
        echo "$_p"
        return 0
    done
    return 1
}

# ---------------------------------------------------------------- preamble
log "start uid=$(id -u) pkg=${PKG:-auto} since=$SINCE rounds=$ROUNDS keep=$KEEP"

if [ -z "$PKG" ]; then
    PKG=$(detect_pkg)
    if [ -z "$PKG" ]; then
        log "no KSU-family manager package found"
        echo "MGR_RESULT=NOPKG"
        exit 3
    fi
    log "auto-detected pkg=$PKG"
fi

if ! installed "$PKG"; then
    log "$PKG is not installed"
    echo "MGR_RESULT=NOPKG"
    echo "MGR_PKG=$PKG"
    exit 3
fi

echo "MGR_PKG=$PKG"

# ------------------------------------------------- keep-or-replace decision
STALE=0
if have_pid "$PKG"; then
    _pid=$(first_pid "$PKG")
    _st=$(proc_start "$_pid")
    [ -n "$_st" ] || _st=0
    log "existing instance pid=$_pid start_ticks=$_st"
    if [ "$KEEP" = "0" ] && [ "$SINCE" -gt 0 ] && [ "$_st" -gt 0 ] && [ "$_st" -lt "$SINCE" ]; then
        STALE=1
        log "instance started before this run -> stale (dead-fd candidate) -> replace"
        am force-stop "$PKG" >/dev/null 2>&1
        sleep 1
        if have_pid "$PKG"; then
            log "force-stop did not take effect; continuing anyway"
        fi
    else
        log "instance is live (or --keep/--since=0) -> keep it"
        monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
        sleep 1
        if have_pid "$PKG"; then
            # Same 2 s stability check as the launch path: a live-looking
            # process that dies right after being brought forward is the
            # dead-fd symptom, not a healthy instance.
            sleep 2
            if have_pid "$PKG"; then
                echo "MGR_STALE=0"
                echo "MGR_VIA=already"
                echo "MGR_PID=$(first_pid "$PKG")"
                echo "MGR_STABLE=1"
                echo "MGR_RESULT=ALREADY"
                log "kept live instance pid=$(first_pid "$PKG")"
                exit 0
            fi
            log "instance died after being brought to front -> dead-fd symptom, replacing"
            am force-stop "$PKG" >/dev/null 2>&1
            sleep 1
        else
            log "instance vanished while bringing it to front -> launch fresh"
        fi
    fi
fi

# ---------------------------------------------------------- launch matrix
# Colors of the same intent, cheapest and most reliable first:
#   A. am start -n <resolved component>      exact activity, survives forks
#   B. monkey -p <pkg> -c LAUNCHER           what actually works on ColorOS
#   C. am start -a MAIN -c LAUNCHER -p <pkg> equivalent to tapping the icon
ACT=$(cmd package resolve-activity --brief -a android.intent.action.MAIN \
          -c android.intent.category.LAUNCHER "$PKG" 2>/dev/null | tail -n 1)
case "$ACT" in
    */*) log "resolved component: $ACT" ;;
    *)   ACT=""; log "resolve-activity failed; relying on package-level launches" ;;
esac

i=0
while [ "$i" -lt "$ROUNDS" ]; do
    i=$((i + 1))
    log "round $i/$ROUNDS"

    VIA=""
    if [ -n "$ACT" ]; then
        am start -n "$ACT" >/dev/null 2>&1
        sleep 1
        have_pid "$PKG" && VIA="am-component"
    fi
    if [ -z "$VIA" ]; then
        monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
        sleep 1
        have_pid "$PKG" && VIA="monkey"
    fi
    if [ -z "$VIA" ]; then
        am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER \
            -p "$PKG" >/dev/null 2>&1
        sleep 1
        have_pid "$PKG" && VIA="am-package"
    fi

    if [ -n "$VIA" ]; then
        # 2 s stability check: the old chain's "manager opens, shows jailbreak
        # mode, then closes itself" symptom is a dead-fd instance dying here.
        sleep 2
        if have_pid "$PKG"; then
            echo "MGR_STALE=$STALE"
            echo "MGR_VIA=$VIA"
            echo "MGR_ACT=$ACT"
            echo "MGR_ROUNDS=$i"
            echo "MGR_PID=$(first_pid "$PKG")"
            echo "MGR_STABLE=1"
            echo "MGR_RESULT=OK"
            log "launched via $VIA on round $i, pid=$(first_pid "$PKG")"
            exit 0
        fi
        log "instance died within 2 s ($VIA) -> dead-fd symptom, next round"
        VIA=""
    fi
done

echo "MGR_STALE=$STALE"
echo "MGR_ROUNDS=$ROUNDS"
echo "MGR_STABLE=0"
echo "MGR_RESULT=FAIL"
log "could not launch $PKG in $ROUNDS rounds"
log "root and KernelSU are unaffected -- tap the manager icon once by hand"
exit 2
