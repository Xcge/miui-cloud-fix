#!/system/bin/sh
# ============================================================
# 小米云服务/相册补丁 · 一键恢复
# 用于：重刷 ROM、OTA 更新、误删补丁后快速还原
# 用法：su -c sh /data/adb/backup/restore-miui-cloud.sh
#       su -c sh /data/adb/backup/restore-miui-cloud.sh --with-db
# ============================================================
B=/data/adb/backup
M=/data/adb/modules/MiuiAccount

echo "[1/3] 恢复 services.jar 补丁"
mkdir -p "$M/system/framework"
cp "$B/services.jar.patched" "$M/system/framework/services.jar"
chmod 644 "$M/system/framework/services.jar"
echo -n "      MD5: "; md5sum "$M/system/framework/services.jar" | cut -d' ' -f1

echo "[2/3] 恢复启动保护脚本"
cp "$B/00-a-svc-guard.sh" /data/adb/post-fs-data.d/ 2>/dev/null
cp "$B/zz-svc-ok.sh" /data/adb/service.d/ 2>/dev/null
chmod 755 /data/adb/post-fs-data.d/00-a-svc-guard.sh /data/adb/service.d/zz-svc-ok.sh 2>/dev/null
rm -f /data/adb/svc_patch.fails

echo "[3/3] 账号可见性白名单"
if [ "$1" = "--with-db" ]; then
    echo "      停止框架并写入账号库..."
    stop
    sleep 3
    cp "$B/accounts_de.db.working" /data/system_de/0/accounts_de.db
    rm -f /data/system_de/0/accounts_de.db-wal /data/system_de/0/accounts_de.db-shm
    chown system:system /data/system_de/0/accounts_de.db
    chmod 660 /data/system_de/0/accounts_de.db
    sync
    echo "      完成，即将重启"
    reboot
else
    echo "      已跳过（重刷 ROM 后通常无需恢复，会覆盖为你自己的账号数据）"
    echo "      如需一并恢复：加 --with-db 参数"
fi

echo ""
echo "完成。请重启生效：su -c reboot"
