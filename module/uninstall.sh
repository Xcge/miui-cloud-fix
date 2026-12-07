#!/system/bin/sh
# ============================================================
# 卸载时执行：把安装阶段挪走的文件还回去
# ============================================================

BAK=/data/adb/backup
LOG=/data/adb/miui_cloud_fix.log

log() { echo "$(date +'%m-%d %H:%M:%S') [uninstall] $*" >> "$LOG"; }

# 还原 MiuiAccount 模块原来的 jar（如果安装时被移走）
OLD=$BAK/MiuiAccount-services.jar.bak
DEST=/data/adb/modules/MiuiAccount/system/framework
if [ -f "$OLD" ]; then
    mkdir -p "$DEST" 2>/dev/null
    cp -f "$OLD" "$DEST/services.jar" 2>/dev/null
    chmod 644 "$DEST/services.jar" 2>/dev/null
    log "已还原 MiuiAccount/services.jar"
fi

# 清理运行痕迹
rm -f /data/adb/miui_cloud_fix.fails
rm -rf /dev/.mcf_ovl 2>/dev/null
log "卸载完成，重启后小米云服务将回到未打补丁状态"
