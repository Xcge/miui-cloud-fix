#!/system/bin/sh
# 开机成功后清零计数
i=0
while [ $i -lt 80 ]; do
    [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] && break
    sleep 3
    i=$((i + 1))
done
sleep 45
if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ]; then
    rm -f /data/adb/svc_patch.fails
    echo "$(date) 启动成功，计数清零" >> /data/adb/svc_patch.log
fi
exit 0
