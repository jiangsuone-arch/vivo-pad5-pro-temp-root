#!/system/bin/sh
# 残留进程清理守护（单实例，开机 service.d 启动）
PIDF=/data/local/tmp/leftover_guard.pid
LOG=/data/local/tmp/leftover_guard.log

# 单实例保护：已有存活实例则退出
if [ -f "$PIDF" ]; then
  OLD=$(cat "$PIDF" 2>/dev/null)
  if [ -n "$OLD" ] && [ -d "/proc/$OLD" ]; then
    if grep -qa leftover_guard "/proc/$OLD/cmdline" 2>/dev/null; then
      echo "[$(date '+%F %T')] already running pid=$OLD, skip" >> "$LOG"
      exit 0
    fi
  fi
fi

echo $$ > "$PIDF"
echo "[$(date '+%F %T')] guard start (service.d)" >> "$LOG"
while true; do
  if [ -f /data/local/tmp/root_running ]; then sleep 5; continue; fi
  for d in /proc/[0-9]*; do
    pid=${d#/proc/}
    case "$pid" in ''|*[!0-9]*) continue;; esac
    st="$d/status"
    [ -r "$st" ] || continue
    u=$(awk '/^Uid:/{print $2; exit}' "$st" 2>/dev/null)
    [ -z "$u" ] && continue
    nm=$(cat "$d/comm" 2>/dev/null)
    case "$nm" in exe|own127|t28s|t28p) ;; *) continue;; esac
    case "$u" in 0|1000|2000) continue;; esac
    awk -v u="$u" 'BEGIN{exit !(u>20000)}' || continue
    case "$u" in 9999*|99908*|9990*|666*) continue;; esac
    kill -9 "$pid" 2>/dev/null && echo "[$(date '+%F %T')] kill pid=$pid uid=$u name=$nm" >> "$LOG"
  done
  sleep 15
done
