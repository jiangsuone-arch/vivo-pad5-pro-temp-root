#!/usr/bin/env python3
"""macOS-side helper for the 17.2.14.1 (g817ec2b044e8) temporary-root flow.

Usage:
  python3 mac_17214.py exploit <path-to-adb>
  python3 mac_17214.py handoff <path-to-adb>

exploit: waits for uptime >= 60 s, runs CVE-2026-143466 (uar143466) and waits
         for PWN_SUCCESS.  The root payload then serves a root shell on
         127.0.0.1:14444 (a localhost socket inside the tablet).
handoff: adb-forwards tcp:14444, executes the gate loader (exploit-vivo301)
         through that root shell, and waits for KernelSU (su -c id == 0).
"""
import socket
import subprocess
import sys
import time


def adb_run(adb, args, timeout=30):
    return subprocess.run(
        [adb] + args,
        capture_output=True,
        text=True,
        errors="replace",
        timeout=timeout,
    )


def shell(adb, cmd, timeout=30):
    return adb_run(adb, ["shell", cmd], timeout=timeout)


def wait_uptime(adb, need=60):
    last = -1
    while True:
        out = shell(adb, "cut -d. -f1 /proc/uptime").stdout.strip()
        try:
            up = int(out.split()[0])
        except Exception:
            up = 0
        if up >= need:
            print("uptime=%ds" % up, flush=True)
            return
        if up >= last + 10:
            print("等待开机满 %d 秒（当前 %ds）…" % (need, up), flush=True)
            last = up
        time.sleep(2)


def exploit(adb):
    print("== CVE-2026-143466 exploit start ==", flush=True)
    wait_uptime(adb)
    # Run the device-side wrapper script.  (The inline "a && b & echo" form
    # keeps the adb shell pipe open and makes subprocess.run block until the
    # long-running exploit exits; the wrapper file returns immediately.)
    try:
        r = shell(adb, "sh /data/local/tmp/start_uar.sh", timeout=15)
        print(r.stdout.strip(), flush=True)
        if r.stderr.strip():
            print(r.stderr.strip(), flush=True)
    except subprocess.TimeoutExpired:
        # Even if the adb client is still waiting for the pty, the exploit is
        # already running now; just continue and poll the log.
        print("start_uar.sh: adb shell 未立刻返回，继续轮询日志…", flush=True)

    t0 = time.time()
    last_size = 0
    while time.time() - t0 < 300:
        p = shell(adb, "tail -c 8000 /data/local/tmp/uar_app.log 2>/dev/null")
        out = p.stdout
        if len(out) > last_size:
            print(out[last_size:].strip()[-1200:], flush=True)
            last_size = len(out)
        if "PWN_SUCCESS" in out:
            print("PWN_SUCCESS (%.1fs) — root payload 127.0.0.1:14444 就绪" % (time.time() - t0), flush=True)
            return 0
        if "cap write missed" in out:
            print("exploit failed: cap write missed", flush=True)
            return 1
        time.sleep(2)
    print("exploit TIMEOUT (5 min)", flush=True)
    return 1


def connect_root(adb):
    """Connect to the root payload shell and prove it is alive.

    NOTE: adb forward listens locally immediately even if the device port is
    not up yet; a bare connect() can succeed and then be closed.  Send a
    harmless command and wait for its response before using the shell.
    """
    adb_run(adb, ["forward", "tcp:14444", "tcp:14444"])
    for i in range(120):
        s = None
        try:
            s = socket.create_connection(("127.0.0.1", 14444), timeout=3)
            s.settimeout(2)
            s.sendall(b"id; echo __PORT_READY__" + bytes([10]))
            data = b""
            for _ in range(5):
                try:
                    chunk = s.recv(4096)
                except socket.timeout:
                    break
                if not chunk:
                    break
                data += chunk
                if b"__PORT_READY__" in data:
                    print(data.decode("utf-8", "replace").splitlines()[0], flush=True)
                    return s
            s.close()
        except OSError:
            if s is not None:
                try: s.close()
                except OSError: pass
        time.sleep(1)
    return None


def handoff(adb):
    print("== gate loader / KernelSU handoff ==", flush=True)
    s = connect_root(adb)
    if s is None:
        print("CONNECT_FAIL: 127.0.0.1:14444 not reachable — 上一步没成功，请重启再试", flush=True)
        return 1
    msg = (
        'cd /data/local/tmp; setsid sh -c "./exploit-vivo301 fake '
        '> ev.log 2>&1" < /dev/null > /dev/null 2>&1 & echo LOADER_STARTED'
    )
    s.sendall((msg + chr(10)).encode())
    s.settimeout(2)
    data = b""
    deadline = time.time() + 15
    while time.time() < deadline and b"LOADER_STARTED" not in data:
        try:
            chunk = s.recv(4096)
        except socket.timeout:
            continue
        if not chunk:
            break
        data += chunk
    print(data.decode("utf-8", "replace").strip(), flush=True)
    if b"LOADER_STARTED" not in data:
        print("gate loader 命令未得到确认；请重启后再试", flush=True)
        s.close()
        return 1
    s.close()

    t0 = time.time()
    while time.time() - t0 < 180:
        out = shell(adb, 'grep -q "^kernelsu " /proc/modules && echo KERNELSU_LIVE || echo no').stdout
        if "KERNELSU_LIVE" in out:
            print("KERNELSU_LIVE (%.1fs)" % (time.time() - t0), flush=True)
            break
        time.sleep(2)
    else:
        print("loader TIMEOUT — see /data/local/tmp/ev.log", flush=True)
        return 1

    for i in range(40):
        out = shell(adb, "su -c id").stdout
        if "uid=0" in out:
            print(out.strip(), flush=True)
            print("ROOT_OK", flush=True)
            return 0
        time.sleep(1)
    print("KernelSU loaded but su not usable yet", flush=True)
    return 1


def main():
    if len(sys.argv) < 3 or sys.argv[1] not in ("exploit", "handoff"):
        print("usage: mac_17214.py exploit|handoff <adb>", file=sys.stderr)
        return 2
    return exploit(sys.argv[2]) if sys.argv[1] == "exploit" else handoff(sys.argv[2])


if __name__ == "__main__":
    sys.exit(main())
