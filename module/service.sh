#!/system/bin/sh
# ============================================================
# 小米云服务 PixelOS 适配补丁 · 开机后确认
# 系统真正起来并稳定运行后，清零失败计数，
# 让下次开机重新拥有完整的 2 次回滚额度。
# ============================================================

MODDIR=${0%/*}
GUARD=/data/adb/miui_cloud_fix.fails
LOG=/data/adb/miui_cloud_fix.log

log() { echo "$(date +'%m-%d %H:%M:%S') $*" >> "$LOG"; }

i=0
while [ $i -lt 100 ]; do
    [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] && break
    sleep 3
    i=$((i + 1))
done

# 再等一会儿，确认 system_server 没有在启动后期崩掉
sleep 60

if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ]; then
    rm -f "$GUARD"
    log "开机成功，失败计数已清零"
else
    log "开机未完成，保留失败计数"
fi

exit 0
