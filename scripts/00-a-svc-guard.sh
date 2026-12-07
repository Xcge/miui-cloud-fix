#!/system/bin/sh
# services.jar 补丁启动保护：连续2次未正常启动则自动回滚
# 字母序必须早于 00-ksu-overlay.sh，保证在 overlay 挂载前执行
P=/data/adb/modules/MiuiAccount/system/framework/services.jar
G=/data/adb/svc_patch.fails
L=/data/adb/svc_patch.log

n=0
[ -f "$G" ] && n=$(cat "$G" 2>/dev/null)
case "$n" in ''|*[!0-9]*) n=0 ;; esac

if [ "$n" -ge 2 ]; then
    echo "$(date) 连续启动失败2次，自动回滚 services.jar" >> "$L"
    rm -f "$P"
    echo 0 > "$G"
    exit 0
fi

echo $((n + 1)) > "$G"
echo "$(date) 计数=$((n+1)) 补丁生效中" >> "$L"
exit 0
