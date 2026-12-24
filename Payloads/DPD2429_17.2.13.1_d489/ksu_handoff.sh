#!/system/bin/sh
# ksu_handoff.sh -- hand this exploit's root to a KernelSU-family manager.
#
#   sh ksu_handoff.sh [package] [kmi] [safe_mode]
#
#   package   empty = auto-detect every installed KSU-family manager
#   kmi       empty = derive from uname -r (6.1.x -> android14-6.1)
#   safe_mode 1 = disable every /data/adb/module*/<id> before late-load
#
# What changed for 0.11 (the X300/t61269 lessons):
#   * ksud is re-extracted from the manager APK on every run.  The old script
#     preferred /data/adb/ksu/bin/ksud, which can be a stale copy from an
#     older manager and then fails with a harmless-looking rc=0.
#   * SukiSU/7kimisu randomise or rename the embedded payload, so the whole
#     lib/arm64 directory is scanned; each large .so is executed with
#     --version / late-load --help and the one that answers "uapi" wins.
#   * Every installed manager is tried, not just the first detected one:
#     a kernel that pins one manager's signature rejects the others, and
#     trying all of them is what turns a silent rc=0 into a loaded module.
#   * Module visibility is not required: some KSU forks hide /proc/modules.
#     su -c id and /sys/module/* count as success too.
#   * SAFE_MODE touches <module>/disable for every module (KernelSU skips a
#     module with that file) and records the list so --restore can undo it.
#   * ksud install + launching the manager run after the module is live, so
#     the manager's "越狱模式" page can install the userspace su if needed.

PKG="$1"
KMI="$2"
SAFE="${3:-0}"
CORE="${4:-0}"
if [ "${KSU_SAFE_MODE:-0}" = "1" ]; then SAFE=1; fi
TAG="[ksu]"
# Our fake cred uses the kernel SID, so the child starts in u:r:kernel:s0.
# The reference Neo10 rootd explicitly moves itself to u:r:shell:s0 before
# asking a manager ksud to late-load; do the same (SELinux is permissive).
CURCTX=$(cat /proc/self/attr/current 2>/dev/null | tr -d "\000")
ORIG_CTX="$CURCTX"
echo "$TAG context before: $CURCTX"
if [ -f /data/local/tmp/bindko ]; then
    # Tiquan activation writes /sys/kernel/bsp_security/{khs_num,write_hash}
    # and calls init_module.  Those are kernel-context operations; switching
    # to shell here causes EPERM on both writes.  Keep the fake-cred kernel
    # context until the module is live.
    echo "$TAG tiquan assets present: keep kernel context"
else
    case "$CURCTX" in
        *u:r:shell:s0*) ;;
        *) echo u:r:shell:s0 > /proc/self/attr/current 2>/dev/null ;;
    esac
fi
echo "$TAG context after: $(cat /proc/self/attr/current 2>/dev/null | tr -d "\000")"
# /proc/uptime carries 0.01 s resolution and costs no extra process here;
# the timestamp shows which handoff step actually dominates a run.
now_s() { read -r _t _ < /proc/uptime 2>/dev/null && echo "$_t"; }
say() { echo "$TAG [$(now_s)] $*"; }

# Tick when this handoff started. ic_mgr.sh compares it with the manager
# process start time to tell an instance started by *this* run (live) from
# one that was already open before it (stale, caches a dead driver fd).
MGR_SINCE=$(awk '{printf "%d", $1 * 100}' /proc/uptime 2>/dev/null)
[ -n "$MGR_SINCE" ] || MGR_SINCE=0

KNOWN="me.weishu.kernelsu com.sukisu.ultra org.bakasu.bakasu \
com.resukisu.resukisu com.sakisu.sakisu com.sevenk.core \
com.sevenkimimasy.love me.inkdye.vivoksu com.rifsxd.ksunext me.yuki.fina com.sukisu.nova"

KERNEL=$(uname -r 2>/dev/null)
if [ -z "$KMI" ]; then
	case "$KERNEL" in
	6.1.*) KMI=android14-6.1 ;;
	5.10.*) KMI=android12-5.10 ;;
	5.15.*) KMI=android13-5.15 ;;
	6.6.*) KMI=android15-6.6 ;;
	6.12.*) KMI=android16-6.12 ;;
	*) KMI= ;;
	esac
fi
say "kernel=$KERNEL kmi=${KMI:-auto} safe_mode=$SAFE"

BINDIR=/data/adb/ksu/bin
mkdir -p "$BINDIR" 2>/dev/null
if [ ! -d "$BINDIR" ]; then
	say "cannot create $BINDIR (not root? SELinux?)"
	exit 5
fi

# ---------------------------------------------------------------- helpers
apk_of() {
	p=$1
	a=""
	# /data/app glob first: no process spawn, and the handoff runs as root.
	for d in /data/app/*/"$p"-*/; do
		[ -d "$d" ] || continue
		a=$(ls "$d"/*.apk 2>/dev/null | head -n 1)
		[ -n "$a" ] && break
	done
	if [ -z "$a" ]; then
		a=$(pm path "$p" 2>/dev/null | sed -n 's/^package://p' | head -n 1)
	fi
	[ -n "$a" ] && [ -f "$a" ] && echo "$a"
}

installed() {
	[ -n "$(apk_of "$1")" ]
}

module_present() {
	[ -d /sys/module/kernelsu ] || [ -d /sys/module/ksu ] && return 0
	grep -qiE '^(kernelsu|ksu|sukisu|suki)[[:space:]]' /proc/modules 2>/dev/null
}

su_works() {
	for s in /data/adb/ksu/bin/su /data/adb/ksu/bin/ksud \
		 /system/bin/su /system/xbin/su $(command -v su 2>/dev/null); do
		[ -x "$s" ] || continue
		case "$s" in
		*ksud) timeout 6 "$s" su -c id 2>/dev/null | grep -q 'uid=0' && return 0 ;;
		*) timeout 6 "$s" -c id 2>/dev/null | grep -q 'uid=0' && return 0 ;;
		esac
	done
	return 1
}

ksu_live() {
	module_present && return 0
	su_works && return 0
	return 1
}

wait_live() { # seconds
	n=$1
	while [ "$n" -gt 0 ]; do
		ksu_live && return 0
		sleep 1
		n=$((n - 1))
	done
	ksu_live
}

# Try every ksud-shaped payload in the manager's extracted native lib dir.
# Emits the staged path on stdout; returns 1 when nothing usable exists.
find_fresh_ksud() {
	p=$1
	LAST=""
	apk=$(apk_of "$p")
	[ -n "$apk" ] || return 1
	libdir=$(dirname "$apk")/lib/arm64
	[ -d "$libdir" ] || libdir=$(dirname "$apk")/lib/arm64-v8a
	stage="$BINDIR/ksud-h$$"

	# Preferred names first, then any large .so (SukiSU renames it).
	list=""
	for f in "$libdir/libksud.so" "$libdir/libksuinit.so" "$libdir"/*.so; do
		[ -f "$f" ] || continue
		sz=$(wc -c < "$f" 2>/dev/null)
		[ "${sz:-0}" -gt 1000000 ] || continue
		list="$list $f"
	done
	for f in $list; do
		cp -f "$f" "$stage.$p" 2>/dev/null || continue
		chmod 755 "$stage.$p" 2>/dev/null
		[ -x "$stage.$p" ] || continue
		ver=$(timeout 5 "$stage.$p" --version 2>&1 | head -n 2 | tr '\n' ' ')
		# --version already proves the payload; skip the extra help spawn.
		case "$ver" in
		*uapi*|*UAPI*) printf '%s\n' "$stage.$p"; return 0 ;;
		esac
		help=$(timeout 5 "$stage.$p" late-load --help 2>&1 | head -n 20)
		case "$ver $help" in
		*uapi*|*UAPI*|*late-load*|*--kmi*)
			printf '%s\n' "$stage.$p"
			return 0 ;;
		esac
		# A libksud.so that refuses --version is still the manager's own
		# payload; keep it as a last resort.
		case "$f" in
		*libksud.so) LAST="$stage.$p" ;;
		esac
	done
	if [ -n "${LAST:-}" ] && [ -x "$LAST" ]; then
		printf '%s\n' "$LAST"
		return 0
	fi
	# No extracted lib (some managers keep it in the APK only).
	if [ -n "$apk" ] && command -v unzip >/dev/null 2>&1; then
		unzip -p "$apk" lib/arm64-v8a/libksud.so > "$stage.apk" 2>/dev/null &&
			chmod 755 "$stage.apk" 2>/dev/null &&
			{ printf '%s\n' "$stage.apk"; return 0; }
	fi
	return 1
}

late_one() { # bin args...
	bin=$1
	shift
	out=$(timeout 180 "$bin" late-load "$@" 2>&1)
	rc=$?
	if [ -n "$out" ]; then
		printf '%s\n' "$out" | sed 's/^/[ksu]   /'
	else
		say "  late-load($*) rc=$rc (empty output)"
	fi
	wait_live 20
}

safe_mode_apply() {
	[ "$SAFE" = "1" ] || return 0
	list=/data/adb/ksu/ic-disabled-modules.txt
	mkdir -p /data/adb/ksu 2>/dev/null
	: > "$list" 2>/dev/null
	n=0
	for d in /data/adb/modules/* /data/adb/modules_update/*; do
		[ -d "$d" ] || continue
		case "$d" in *.disable_all) continue ;; esac
		[ -f "$d/disable" ] && continue
		if touch "$d/disable" 2>/dev/null; then
			echo "$d" >> "$list"
			n=$((n + 1))
		fi
	done
	say "safe-mode: disabled $n module(s); list=$list"
	say "safe-mode: use 'sh cleanup.sh --restore-modules' to undo"
}

# ---------------------------------------------------------------- flow
safe_mode_apply

# sig_enforce must be 0 for an unsigned kernelsu.ko to load; run_lpe.sh
# clears it before the chain when the kernel reports 1.
say "module bypass: sig_enforce=$(cat /sys/module/module/parameters/sig_enforce 2>/dev/null || echo '?') modules_disabled=$(cat /proc/sys/kernel/modules_disabled 2>/dev/null || echo '?')"

# Neo10 (PD2425 / 6.1.172) activation path, self-tested.
NEO10_LKM=0
KSUD_NEO10=/data/local/tmp/ksud-neo10
KMI_NEO10=$(echo "$KERNEL" | grep -o 'android[0-9]*' | head -1)-$(echo "$KERNEL" | cut -d. -f1-2)
[ -n "$KMI_NEO10" ] || KMI_NEO10=android14-6.1
if [ -e /data/local/tmp/neo10-mode ]; then
    say "neo10-SELFTEST app=$(cat /data/local/tmp/neo10-mode 2>/dev/null) kernel=$KERNEL kmi=$KMI_NEO10"
    say "neo10-SELFTEST sizes: $(wc -c /data/local/tmp/ksud-neo10 /data/local/tmp/ksu-final.ko /data/local/tmp/prep_patch /data/local/tmp/ic-insmod /data/local/tmp/syms_local.txt /data/local/tmp/libcve98260-neo10 /data/local/tmp/cve98260/profile.framed 2>&1 | tr '\n' ' ')"
    say "neo10-SELFTEST exec: ksud=$([ -x /data/local/tmp/ksud-neo10 ] && echo yes || echo no) prep=$([ -x /data/local/tmp/prep_patch ] && echo yes || echo no) insmod=$([ -x /data/local/tmp/ic-insmod ] && echo yes || echo no) libcve=$([ -x /data/local/tmp/libcve98260-neo10 ] && echo yes || echo no)"
    say "neo10-SELFTEST slide=$(cat /data/local/tmp/ic-slide.txt 2>/dev/null) ksu_live=$(ksu_live && echo yes || echo no) module=$(module_present && echo yes || echo no)"
    say "neo10-SELFTEST selinux=$(getenforce 2>/dev/null) sig_enforce=$(cat /sys/module/module/parameters/sig_enforce 2>/dev/null || echo '?') modules_disabled=$(cat /proc/sys/kernel/modules_disabled 2>/dev/null || echo '?')"
    say "neo10-SELFTEST kprobe_events=$(cat /sys/kernel/tracing/kprobe_events 2>/dev/null | head -4 | tr '\n' ' ')"
    say "neo10-SELFTEST kprobe_list=$(cat /sys/kernel/debug/kprobes/list 2>/dev/null | head -4 | tr '\n' ' ')"
    say "neo10-SELFTEST kprobes_enabled=$(cat /sys/kernel/debug/kprobes/enabled 2>/dev/null || echo '?') debugfs=$(mount | grep -c debugfs)"
    say "neo10-SELFTEST ksudver=$(/data/local/tmp/ksud-neo10 --version 2>&1 | head -2 | tr '\n' ' ')"
fi
if [ -e /sys/kernel/debug/kprobes/enabled ]; then
    echo 0 > /sys/kernel/debug/kprobes/enabled 2>/dev/null && say "neo10: all kprobes globally disabled"
fi
echo 0 > /sys/kernel/tracing/events/kprobes/enable 2>/dev/null
if [ -x "$KSUD_NEO10" ] && ! ksu_live; then
    say "neo10-KSUD: binary=$KSUD_NEO10 kmi=$KMI_NEO10"
    for _a in "--kmi $KMI_NEO10 --allow-shell --package-name me.weishu.kernelsu" "--kmi $KMI_NEO10 --allow-shell" "--allow-shell --package-name me.weishu.kernelsu" "--allow-shell"; do
        _out=$(timeout 240 "$KSUD_NEO10" late-load $_a 2>&1)
        _rc=$?
        say "neo10-KSUD: late-load [$_a] rc=$_rc"
        printf '%s\n' "$_out" | head -20 | sed 's/^/[ksu]   /'
        sleep 3
        if module_present; then NEO10_LKM=1; say "neo10-KSUD: module loaded"; break; fi
    done
    if [ "$NEO10_LKM" != "1" ]; then
        say "neo10-KSUD: late-load failed; dmesg tail"
        dmesg 2>/dev/null | tail -n 10 | sed 's/^/[ksu]   /'
    fi
else
    say "neo10-KSUD: skipped (missing/not exec or ksu_live)"
fi
if [ -f /data/local/tmp/ksu-final.ko ] && [ -x /data/local/tmp/prep_patch ] && [ -s /data/local/tmp/syms_local.txt ] && [ "$NEO10_LKM" != "1" ] && ! ksu_live; then
    SLIDE=$(cat /data/local/tmp/ic-slide.txt 2>/dev/null)
    say "neo10-LKM: slide=${SLIDE:-none}"
    if [ -n "$SLIDE" ]; then
        for _p in panic_on_warn panic_on_oops panic_timeout softlockup_panic hung_task_panic hung_task_warnings panic_on_rcu_stall dmesg_restrict kptr_restrict; do
            echo 0 > /proc/sys/kernel/$_p 2>/dev/null
        done
        say "neo10-LKM: gates panic_on_warn=$(cat /proc/sys/kernel/panic_on_warn 2>/dev/null) panic_on_oops=$(cat /proc/sys/kernel/panic_on_oops 2>/dev/null)"
        rm -f /data/local/tmp/ksu-ready.ko
        _out=$(timeout 180 /data/local/tmp/prep_patch /data/local/tmp/ksu-final.ko /data/local/tmp/syms_local.txt "$SLIDE" /data/local/tmp/ksu-ready.ko 2>&1)
        say "neo10-LKM: prep_patch ${_out:-rc=$?}"
        if [ -f /data/local/tmp/ksu-ready.ko ] && [ -x "$KSUD_NEO10" ]; then
            _out=$(timeout 240 "$KSUD_NEO10" late-load --kmi "$KMI_NEO10" --module /data/local/tmp/ksu-ready.ko --package-name me.weishu.kernelsu --allow-shell 2>&1)
            say "neo10-LKM: ksud --module rc=$?"
            printf '%s\n' "$_out" | head -20 | sed 's/^/[ksu]   /'
            sleep 3
            module_present && NEO10_LKM=1
        fi
        if [ -f /data/local/tmp/ksu-ready.ko ] && [ "$NEO10_LKM" != "1" ]; then
            timeout 60 /data/local/tmp/ic-insmod /data/local/tmp/ksu-ready.ko 2>&1 | sed 's/^/[ksu]   /'
            say "neo10-LKM: ic-insmod rc=$?"
            sleep 1
            module_present && NEO10_LKM=1
        fi
        if [ "$NEO10_LKM" != "1" ]; then
            insmod /data/local/tmp/ksu-ready.ko 2>&1 | sed 's/^/[ksu]   /'
            say "neo10-LKM: toybox insmod rc=$?"
            sleep 1
            module_present && NEO10_LKM=1
        fi
        if [ "$NEO10_LKM" != "1" ]; then
            dmesg 2>/dev/null | tail -n 12 | sed 's/^/[ksu]   /'
        fi
    fi
else
    say "neo10-LKM: skipped (assets missing or ksu_live)"
fi
if [ "$NEO10_LKM" != "1" ] && ! ksu_live && [ -x /data/local/tmp/libcve98260-neo10 ] && [ -f /data/local/tmp/cve98260/profile.framed ]; then
    say "neo10-libcve: ks u-takeover attempt"
    cp -f "$KSUD_NEO10" /data/local/tmp/ksud 2>/dev/null
    chmod 755 /data/local/tmp/ksud 2>/dev/null
    cat /data/local/tmp/ic-slide.txt > /data/local/tmp/slide.txt 2>/dev/null
    _SLIDE=$(cat /data/local/tmp/ic-slide.txt 2>/dev/null)
    _out=$(cd /data/local/tmp && CVE98260_HOME=/data/local/tmp CVE98260_KSUD=/data/local/tmp/ksud CVE98260_SLIDE="$_SLIDE" CVE98260_KMI="$KMI_NEO10" timeout 240 ./libcve98260-neo10 ksu-takeover 2>&1)
    _rc=$?
    printf '%s\n' "$_out" | head -20 | sed 's/^/[ksu]   /'
    say "neo10-libcve: rc=$_rc"
    sleep 2
    module_present && NEO10_LKM=1
fi
# The LKM we just loaded is the official KernelSU module, so hand the
# userspace install to the official manager even if another fork was selected.
if [ -f /data/local/tmp/ksu-final.ko ] && installed me.weishu.kernelsu; then
    PKG=me.weishu.kernelsu
    say "neo10-LKM: prefer official KernelSU manager"
fi

# The X300 flow stops the vendor anti-root HAL before installing the
# userspace; OriginOS uses the same name when it is present.  Harmless when
# absent, and it is not restarted (a reboot brings it back).
if [ "$(getprop init.svc.riskdetect 2>/dev/null)" = "running" ]; then
	timeout 10 stop riskdetect 2>/dev/null
	say "riskdetect: stopped -> $(getprop init.svc.riskdetect 2>/dev/null)"
fi

if ksu_live; then
	say "KernelSU already live (module=$([ -d /sys/module/kernelsu ] && echo yes || echo hidden))"
fi

# Z9 Turbo: a hidden module left by a previous manager is not usable by the
# newly selected manager.  Unload it, then let the selected manager late-load
# its own module.  Only do this on the explicitly marked Z9T path.
if [ "${IC_HIDDEN_RELOAD:-0}" = "1" ] && ksu_live && \
   [ ! -d /sys/module/kernelsu ] && [ ! -d /sys/module/ksu ]; then
	for m in $(awk '/^(kernelsu|ksu|sukisu|suki)/{print $1}' /proc/modules 2>/dev/null); do
		say "hidden module $m: unloading"
		rmmod "$m" 2>&1 | sed 's/^/[ksu]   /'
	done
	sleep 1
fi

# Reference bigfish/tiquan 9.8 activation flow: bindko patches the SukiSU
# module against this exact slide, writes hash8.bin, wl.sh registers the
# vendor bsp_security khs_num/write_hash allowlist, and initmod performs
# finit_module.  This is exactly the reference flow that works on 7741.
if ! ksu_live && [ -x /data/local/tmp/bindko ] && [ -x /data/local/tmp/initmod ] && \
   [ -f /data/local/tmp/ko_sukisu-4.3.0.ko ] && [ -f /data/local/tmp/ic-slide.txt ]; then
	SLIDE=$(cat /data/local/tmp/ic-slide.txt 2>/dev/null | tr -d '\r\n ')
	say "tiquan: bindko slide=$SLIDE"
	cp -f /data/local/tmp/ko_sukisu-4.3.0.ko /data/local/tmp/kprep.ko
	: > /data/local/tmp/bindko.log
	/data/local/tmp/bindko /data/local/tmp/kprep.ko "$SLIDE" /data/local/tmp/kprep_slide.ko >> /data/local/tmp/bindko.log 2>&1
	say "tiquan: bindko rc=$?"
	tail -5 /data/local/tmp/bindko.log 2>/dev/null | sed 's/^/[ksu]   /'
	if [ -f /data/local/tmp/kprep_slide.ko ]; then
		# bsp_security khs_num/write_hash must be written from the fake-cred
		# kernel context.  The manager late-load path switches to shell first;
		# switch back for the reference whitelist + init_module flow.
		if [ -n "$ORIG_CTX" ]; then
			echo "$ORIG_CTX" > /proc/self/attr/current 2>/dev/null
			say "tiquan: context=$(cat /proc/self/attr/current 2>/dev/null | tr -d '\000')"
		fi
		# The reference one.sh runs wl.sh and load.sh through its own su wrapper;
		# that wrapper restores the full capability set before exec.  Running
		# them directly after the fake-cred child re-exec loses CAP_SYS_MODULE
		# and the bsp_security writes fail with EPERM.
		if [ -x /data/local/tmp/tiquan-su ]; then
			/data/local/tmp/tiquan-su -c "sh /data/local/tmp/wl.sh" 2>&1 | sed 's/^/[ksu] wl: /'
			/data/local/tmp/tiquan-su -c "/data/local/tmp/initmod /data/local/tmp/kprep_slide.ko" 2>&1 | sed 's/^/[ksu] initmod: /'
		else
			sh /data/local/tmp/wl.sh 2>&1 | sed 's/^/[ksu] wl: /'
			/data/local/tmp/initmod /data/local/tmp/kprep_slide.ko 2>&1 | sed 's/^/[ksu] initmod: /'
		fi
		sleep 2
		wait_live 20
	fi
	if ksu_live; then
		say "tiquan: SukiSU module live"
		echo u:r:shell:s0 > /proc/self/attr/current 2>/dev/null
		# Install/launch the matching SukiSU manager; the official KernelSU
		# manager does not drive this SukiSU module.
		if [ -f /data/local/tmp/mgr_sukisu.apk ]; then
			pm install -r -g -d /data/local/tmp/mgr_sukisu.apk > /data/local/tmp/pm_sukisu.log 2>&1
			say "tiquan: pm install SukiSU rc=$?"
			tail -3 /data/local/tmp/pm_sukisu.log 2>/dev/null | sed 's/^/[ksu]   /'
		fi
		if installed com.sukisu.ultra; then
			PKG=com.sukisu.ultra
			am force-stop com.sukisu.ultra 2>/dev/null
			monkey -p com.sukisu.ultra -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
			say "tiquan: launched com.sukisu.ultra"
		fi
	fi
fi

# 6.6.127 vendor kernels: the official manager's ksud late-load can return
# rc=0 with empty output and still not load a module.  The App stages a
# vermagic-matched patched module for that exact kernel; insmod it before
# trying the manager payloads again.
if ! ksu_live && [ -f /data/local/tmp/kernelsu_patched_proplus.ko ]; then
	# The official manager ksud returns rc=0 but does not load here.  Use the
	# reference own127 insmod path: it binds the module symbols against the
	# current slide, registers the vendor bsp_security khs_num/hash allowlist,
	# and calls finit_module.  This is not a signature bypass; it is the
	# "already registered module" path the vendor security checks expect.
	if [ -x /data/local/tmp/own127 ]; then
		cp -f /data/local/tmp/kernelsu_patched_proplus.ko /data/local/tmp/kernelsu_patched.ko
		[ -f /data/local/tmp/ic-slide.txt ] && cat /data/local/tmp/ic-slide.txt > /data/local/tmp/ksu_slide.txt
		# Reference dk uses "own127 gate" for the whole gate+bind+allowlist+
		# finit_module sequence; "insmod" alone is a lower-level probe and can
		# park before it reaches init_module.  Try gate first.
		say "own127 gate: gate + bind symbols + khs allowlist + finit_module"
		: > /data/local/tmp/own127-gate.log
		setsid /data/local/tmp/own127 gate >> /data/local/tmp/own127-gate.log 2>&1 < /dev/null &
		GPID=$!
		i=0
		while [ "$i" -lt 60 ]; do
			module_present && break
			grep -aq "gate127] done" /data/local/tmp/own127-gate.log 2>/dev/null && break
			kill -0 "$GPID" 2>/dev/null || break
			i=$((i+1))
			sleep 1
		done
		sleep 1
		tail -30 /data/local/tmp/own127-gate.log 2>/dev/null | sed 's/^/[ksu]   /'
		if module_present; then
			say "own127 gate: kernelsu live"
		else
			say "own127 gate: still absent after ${i}s"
		fi
		kill -9 "$GPID" 2>/dev/null
		wait "$GPID" 2>/dev/null
		wait_live 20
	fi
	if ! ksu_live && [ -x /data/local/tmp/own127 ]; then
		say "own127 insmod: bind symbols + khs allowlist + finit_module"
		: > /data/local/tmp/own127-insmod.log
		# own127 parks after a successful finit_module, so a foreground timeout
		# would sit for minutes and look like a failure.  Run it detached and
		# poll /proc/modules; stop it as soon as kernelsu is live.
		setsid /data/local/tmp/own127 insmod >> /data/local/tmp/own127-insmod.log 2>&1 < /dev/null &
		OPID=$!
		i=0
		while [ "$i" -lt 45 ]; do
			module_present && break
			kill -0 "$OPID" 2>/dev/null || break
			i=$((i+1))
			sleep 1
		done
		sleep 1
		tail -30 /data/local/tmp/own127-insmod.log 2>/dev/null | sed 's/^/[ksu]   /'
		if module_present; then
			say "own127 insmod: kernelsu live"
		else
			say "own127 insmod: still absent after ${i}s"
		fi
		kill -9 "$OPID" 2>/dev/null
		wait "$OPID" 2>/dev/null
		wait_live 20
	fi
fi
if ! ksu_live && [ -f /data/local/tmp/kernelsu_patched_proplus.ko ]; then
	say "patched-ko fallback: plain insmod"
	insmod /data/local/tmp/kernelsu_patched_proplus.ko 2>&1 | sed 's/^/[ksu]   /'
	sleep 1
	wait_live 20
fi

# Candidate order: explicitly selected manager first, then every other
# installed known manager.  This is the main fix for a kernel that pins one
# fork's signature: a wrong first choice must not end the handoff.
CANDS=""
if [ -n "$PKG" ]; then
	if installed "$PKG"; then
		CANDS="$PKG"
	else
		say "warning: $PKG is not installed"
	fi
fi
for p in $KNOWN; do
	[ "$p" = "$PKG" ] && continue
	installed "$p" && CANDS="$CANDS $p"
done
# 7kimisu's two ids: keep whichever is actually installed, not both failures.
if [ -z "$CANDS" ]; then
	say "no known manager APK installed; falling back to /data/adb/ksu/bin/ksud"
	CANDS=""
fi

DONE=0
for p in $CANDS; do
	[ "$DONE" = "1" ] && break
	apk=$(apk_of "$p")
	[ -n "$apk" ] || continue
	say "manager candidate: $p ($apk)"
	KS=$(find_fresh_ksud "$p")
	if [ -z "$KS" ]; then
		say "  no fresh ksud inside $p; skipping"
		continue
	fi
	say "  fresh ksud: $KS"
	say "  version: $(timeout 5 "$KS" --version 2>&1 | head -n 1)"

	if ! ksu_live; then
		late_one "$KS" --allow-shell --kmi "$KMI" --package-name "$p" ||
			late_one "$KS" --allow-shell --package-name "$p" ||
			late_one "$KS" --allow-shell --kmi "$KMI" ||
			late_one "$KS" --allow-shell
	fi
	# Even when the LKM is already live, install the userspace from this
	# manager: that is what creates /data/adb/ksu/bin/su on a stock device.
	if module_present || ksu_live; then
		out=$(timeout 180 "$KS" install 2>&1)
		rc=$?
		if [ -n "$out" ]; then
			printf '%s\n' "$out" | sed 's/^/[ksu]   /'
		else
			say "  install rc=$rc (empty output)"
		fi
		wait_live 30
		# The core (arg 4 = core) force-stops and launches the manager itself
		# after it has verified the module and the init stages; launching here
		# would only leave a dead-fd instance for that start to bring forward,
		# and costs a force-stop + monkey round-trip on every run.
		if [ "$CORE" = "1" ] || [ "$CORE" = "core" ]; then
			IS_CORE=1
		else
			IS_CORE=0
		fi
		[ -n "$NEO10_LKM" ] || NEO10_LKM=0
		[ -n "$IC_MGR_DELAY" ] || IC_MGR_DELAY=10
		IC_MGR=/data/local/tmp/ic_mgr.sh
		[ -f "$IC_MGR" ] || IC_MGR=/data/local/tmp/ic_mgr.sh.txt
		if [ "$IS_CORE" = "0" ] || [ "$NEO10_LKM" = "1" ]; then
			if [ -f "$IC_MGR" ]; then
				sh "$IC_MGR" --pkg "$p" --since "$MGR_SINCE" 2>&1 | sed 's/^/[mgr]   /'
			else
				am force-stop "$p" 2>/dev/null
				monkey -p "$p" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
			fi
			say "  launched $p"
		elif [ -f "$IC_MGR" ]; then
			setsid sh -c "sleep $IC_MGR_DELAY; sh '$IC_MGR' --pkg '$p' --since '$MGR_SINCE' >> /data/local/tmp/ic_mgr.log 2>&1" >/dev/null 2>&1 < /dev/null &
			say "  manager launch queued in $IC_MGR_DELAY s (log /data/local/tmp/ic_mgr.log)"
		fi
	fi
	if ksu_live; then
		DONE=1
		PKG_OK=$p
	fi
done

if [ "$DONE" != "1" ]; then
	# No APK at all: use an installed ksud, but say that it was not freshly
	# extracted (the one case where we cannot guarantee the manager match).
	for c in /data/adb/ksu/bin/ksud /data/adb/ksud; do
		[ -x "$c" ] || continue
		say "fallback ksud: $c"
		if ! ksu_live; then
			late_one "$c" --allow-shell ${KMI:+--kmi "$KMI"}
		fi
		timeout 120 "$c" install 2>&1 | sed 's/^/[ksu]   /'
		wait_live 20
		ksu_live && { DONE=1; PKG_OK="(installed ksud)"; }
		break
	done
fi

# ---------------------------------------------------------------- verdict
say "modules:"
grep -iE '^(kernelsu|ksu|sukisu|suki)' /proc/modules 2>/dev/null | sed 's/^/[ksu]   /'
for d in /sys/module/kernelsu /sys/module/ksu; do
	[ -d "$d" ] && say "  sysfs: $d"
done
say "su:"
for s in /data/adb/ksu/bin/su /system/bin/su /system/xbin/su $(command -v su 2>/dev/null); do
	[ -x "$s" ] || continue
	say "  $s -> $(timeout 8 "$s" -c id 2>&1 | head -n 1)"
	break
done
say "diag /data/adb/ksu:"
ls -l /data/adb/ksu /data/adb/ksu/bin 2>&1 | sed 's/^/[ksu]   /' | head -n 25
for f in /data/adb/ksu/log/*; do
	[ -f "$f" ] || continue
	say "log $f:"
	tail -n 10 "$f" 2>/dev/null | strings | head -n 10 | sed 's/^/[ksu]   /'
done
dmesg 2>/dev/null | grep -iE 'module|sig_enforce|signature|kernelsu|reject|denied' | tail -n 20 | sed 's/^/[ksu] dmesg /'
dmesg 2>/dev/null | tail -n 10 | sed 's/^/[ksu] dmesg /'

if su_works; then
	say "handoff OK (${PKG_OK:-${PKG:-default}})"
	# Drop staged copies only after a real ksud exists.
	if [ -x /data/adb/ksu/bin/ksud ] || [ -x /data/adb/ksud ]; then
		rm -f "$BINDIR"/ksud-h* 2>/dev/null
	fi
	exit 0
elif ksu_live; then
	say "handoff PARTIAL: KSU live, su not usable yet"
	say "  (open the manager; its 越狱模式 page installs the userspace)"
	exit 6
else
	say "handoff UNCONFIRMED: no live KernelSU found"
	say "  (if the manager now shows 越狱模式, the load completed after this check)"
	exit 7
fi
