#!/system/bin/sh
# ============================================================
# 小米云服务 PixelOS 适配补丁 · 开机早期挂载
#
# 做三件事：
#   1) 系统版本校验 —— 版本变了就不挂（services.jar 与系统强绑定，
#      硬挂会让 system_server 反复崩溃）
#   2) 失败计数保护 —— 连续 2 次没正常开机就自动停用，不变砖
#   3) 把补丁 jar 挂到 /system/framework：
#      优先用 KernelSU/Magisk 的标准挂载；若因 f2fs + casefold
#      导致标准挂载失效，则退化为 tmpfs + overlayfs 手动挂载
# ============================================================

MODDIR=${0%/*}
CFG=$MODDIR/config.env
JAR=$MODDIR/system/framework/services.jar
TARGET=/system/framework/services.jar
GUARD=/data/adb/miui_cloud_fix.fails
LOG=/data/adb/miui_cloud_fix.log
BASE=/dev/.mcf_ovl

log() { echo "$(date +'%m-%d %H:%M:%S') $*" >> "$LOG"; }
md5of() { md5sum "$1" 2>/dev/null | cut -d' ' -f1; }

log "===== 启动处理开始 ====="

# ---------- 1. 崩溃回滚保护 ----------
n=0
[ -f "$GUARD" ] && n=$(cat "$GUARD" 2>/dev/null)
case "$n" in ''|*[!0-9]*) n=0 ;; esac
if [ "$n" -ge 2 ]; then
    log "连续 2 次未正常开机，本次跳过挂载（补丁已自动停用）"
    log "如需重新启用：删除 $GUARD 后重启"
    exit 0
fi
echo $((n + 1)) > "$GUARD"

if [ ! -f "$JAR" ]; then
    log "补丁 jar 不存在，退出"
    exit 0
fi

# ---------- 2. 系统版本校验 ----------
[ -f "$CFG" ] && . "$CFG" 2>/dev/null
CUR_ID=$(getprop ro.build.display.id)
if [ -n "$PIN_SYS_ID" ] && [ "$CUR_ID" != "$PIN_SYS_ID" ]; then
    log "系统版本已变化（安装时 $PIN_SYS_ID → 当前 $CUR_ID），跳过挂载"
    log "原因：services.jar 与具体系统版本强绑定，硬挂会导致 system_server 崩溃"
    log "处理：确认系统可正常使用后，重新安装本模块即可适配新版"
    exit 0
fi

WANT=$(md5of "$JAR")

# ---------- 3. 标准挂载是否已生效 ----------
if [ "$(md5of "$TARGET")" = "$WANT" ]; then
    log "标准模块挂载已生效，无需额外处理"
    exit 0
fi

# ---------- 4. 已有 overlay 挂在 /system/framework 上？先尝试注入 ----------
upper=$(mount 2>/dev/null | grep " on /system/framework " | sed -n 's/.*upperdir=\([^,]*\).*/\1/p' | head -1)
if [ -n "$upper" ] && [ -d "$upper" ]; then
    cp -f "$JAR" "$upper/services.jar" 2>>"$LOG"
    chcon u:object_r:system_file:s0 "$upper/services.jar" 2>/dev/null
    if [ "$(md5of "$TARGET")" = "$WANT" ]; then
        log "已注入现有 overlay：$upper"
        exit 0
    fi
    # 注入不生效（overlay 目录缓存），干脆卸掉重挂，避免两层叠加
    log "注入 $upper 后校验不一致，卸载原有 overlay 后重新挂载"
    umount /system/framework 2>>"$LOG" && log "已卸载原有 overlay"
fi

# ---------- 5. tmpfs + overlayfs 手动挂载 ----------
# 背景：/data 为 f2fs 且开启 casefold 时，内核拒绝将其作为 overlay 的
#       lower/upper，KernelSU 的标准挂载会静默失败。这里把文件放到
#       tmpfs(/dev) 上做 upper，绕过该限制。
up=$BASE/u_fw
wk=$BASE/w_fw
rm -rf "$up" "$wk" 2>/dev/null
mkdir -p "$up" "$wk" || { log "创建 tmpfs 目录失败"; exit 0; }

cp -f "$JAR" "$up/services.jar" 2>>"$LOG"
chmod 644 "$up/services.jar"
chcon u:object_r:system_file:s0 "$up/services.jar" 2>/dev/null

mount -t overlay overlay -o "lowerdir=/system/framework,upperdir=$up,workdir=$wk" /system/framework 2>>"$LOG"
rc=$?
if [ "$rc" = "0" ] && [ "$(md5of "$TARGET")" = "$WANT" ]; then
    log "手动 overlay 挂载成功"
else
    log "手动 overlay 挂载失败 rc=$rc"
fi

log "===== 启动处理结束 ====="
exit 0
