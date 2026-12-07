#!/system/bin/sh
# ============================================================
# 小米云服务 PixelOS 适配补丁 · 安装阶段脚本
# 兼容 KernelSU / Magisk / Recovery
# ============================================================

MODID=miui_cloud_fix
MODPATH=${MODPATH:-$(CDPATH= cd -- "${0%/*}/.." && pwd)}
CFG=$MODPATH/config.env
BAK=/data/adb/backup
LOG=/data/adb/miui_cloud_fix.log

ui_print() { echo "$1"; }
log() { echo "$(date) [install] $*" >> "$LOG"; }

# 兼容：不同管理器提供的辅助函数名可能不同，缺失时兜底
command -v abort >/dev/null 2>&1 || abort() { echo "$1"; exit 1; }
command -v set_perm_recursive >/dev/null 2>&1 || set_perm_recursive() { chmod -R 0755 "$1" 2>/dev/null; }

ui_print " "
ui_print "======================================"
ui_print "  小米云服务 PixelOS 适配补丁 v1.0"
ui_print "======================================"
ui_print " "

# ---------- 1. 基础检查 ----------
if [ ! -d /system/framework ]; then
    ui_print "! 找不到 /system/framework，安装中止"
    abort "安装中止"
fi

if [ ! -f /system/framework/services.jar ]; then
    ui_print "! 系统缺少 services.jar，这不是受支持的 Android 系统"
    abort "安装中止"
fi

SYS_ID=$(getprop ro.build.display.id)
DEVICE=$(getprop ro.product.device)
MODEL=$(getprop ro.product.model)
SDK=$(getprop ro.build.version.sdk)

ui_print "- 机型      : $MODEL ($DEVICE)"
ui_print "- 系统版本  : $SYS_ID (SDK $SDK)"
ui_print " "

# ---------- 2. 记录环境指纹（供开机时校验） ----------
cat > "$CFG" <<EOF
# 由安装脚本自动生成，用于开机时判断系统是否已变化
PIN_SYS_ID=$SYS_ID
PIN_DEVICE=$DEVICE
PIN_SDK=$SDK
PIN_JAR_MD5=$(md5sum "$MODPATH/system/framework/services.jar" 2>/dev/null | cut -d' ' -f1)
INSTALL_TIME=$(date +%s)
EOF

# ---------- 3. 依赖模块检查 ----------
missing=""
for m in MiuiCore MiuiAccount MiuiGallery; do
    [ -d "/data/adb/modules/$m" ] || missing="$missing $m"
done
if [ -n "$missing" ]; then
    ui_print "- 提示：未检测到模块$missing"
    ui_print "  本补丁只解锁账号访问权限，小米应用需由上述模块提供"
else
    ui_print "- 依赖模块均已安装"
fi
ui_print " "

# ---------- 4. 处理与 MiuiAccount 模块的冲突 ----------
# 该模块曾把补丁 jar 放在自己的 system/framework 下，会导致重复挂载
OLD=$BAK/MiuiAccount-services.jar.bak
mkdir -p "$BAK" 2>/dev/null
if [ -f /data/adb/modules/MiuiAccount/system/framework/services.jar ]; then
    ui_print "- 检测到 MiuiAccount 模块内已有 services.jar"
    ui_print "  正在移出，改由本模块统一提供（避免双重挂载）"
    cp -f /data/adb/modules/MiuiAccount/system/framework/services.jar "$OLD" 2>/dev/null
    rm -f /data/adb/modules/MiuiAccount/system/framework/services.jar
    log "moved MiuiAccount services.jar -> $OLD"
fi

# 旧的独立守卫脚本由模块内的 post-fs-data.sh 取代
for f in /data/adb/post-fs-data.d/00-a-svc-guard.sh; do
    if [ -f "$f" ]; then
        mv -f "$f" "$BAK/00-a-svc-guard.sh.old" 2>/dev/null
        ui_print "- 已停用旧的守卫脚本，改用模块内置保护"
    fi
done

# ---------- 4.5 让通用 overlay 脚本交出 /system/framework ----------
# 某些设备因 f2fs+casefold 需要 00-ksu-overlay.sh 做手动挂载。
# 它也会去挂 framework，与本模块重复叠加，这里把该子目录让出来。
OVL=/data/adb/post-fs-data.d/00-ksu-overlay.sh
if [ -f "$OVL" ] && grep -q "etc framework" "$OVL" 2>/dev/null; then
    cp -f "$OVL" "$BAK/00-ksu-overlay.sh.bak" 2>/dev/null
    sed -i 's/for sub in app priv-app etc framework/for sub in app priv-app etc/' "$OVL" 2>/dev/null
    if grep -q "etc framework" "$OVL" 2>/dev/null; then
        ui_print "- 提示：未能自动调整 overlay 脚本，将改为开机时自动接管"
    else
        ui_print "- 已让通用 overlay 脚本交出 framework（由本模块接管）"
        log "patched 00-ksu-overlay.sh: handover framework"
    fi
fi

# ---------- 5. 备份原厂框架 ----------
if [ ! -f "$BAK/services.jar.stock" ]; then
    # 此时可能已被 overlay 覆盖，只有 MD5 与系统原始一致才值得存
    if ! grep -q "overlay" /proc/mounts 2>/dev/null; then
        cp -f /system/framework/services.jar "$BAK/services.jar.stock" 2>/dev/null
        ui_print "- 已备份原厂 services.jar"
    fi
fi

# ---------- 6. 权限 ----------
set_perm_recursive "$MODPATH" 0 0 0755 0644 2>/dev/null
chmod 755 "$MODPATH/post-fs-data.sh" "$MODPATH/service.sh" 2>/dev/null
chmod 644 "$MODPATH/system/framework/services.jar" 2>/dev/null

rm -f /data/adb/miui_cloud_fix.fails

ui_print " "
ui_print "======================================"
ui_print "  安装完成，重启后生效"
ui_print "======================================"
ui_print " 提示：首次重启请耐心等待 1-2 分钟"
ui_print " 若补丁导致无法开机，连续两次后会自动回滚"
ui_print " 日志：/data/adb/miui_cloud_fix.log"
ui_print " "
log "installed, sys=$SYS_ID device=$DEVICE jar_md5=$(md5sum "$MODPATH/system/framework/services.jar" | cut -d' ' -f1)"
