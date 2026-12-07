# 小米云服务 PixelOS 适配补丁

在 AOSP 系 ROM（PixelOS / LineageOS 等）上运行 MIUI 小米云服务与相册，会撞三道墙。
这个模块一次性解决前两道，让**云服务正常登录、相册正常同步照片**。

## 它解决什么问题

| 障碍 | 现象 | 本模块的做法 |
|---|---|---|
| 账号对应用不可见 | `com.miui.cloudservice` / `com.miui.gallery` 读不到小米账号，日志刷 `account is null` | 改 `AccountManagerService.resolveAccountVisibility()`，对 `com.xiaomi` 类型恒返回「可见」 |
| 账号数据权限墙 | `SecurityException: uid 10263 cannot get user data`，云服务一进主界面就闪退 | 改 `AccountManagerService.isAccountManagedByCaller()`，放行账号数据读写 |
| f2fs 下模块挂不上 | KernelSU 标准挂载静默失败，改了文件也不生效 | 开机早期用 tmpfs + overlayfs 手动挂载 `/system/framework` |

三个障碍都在同一个文件里：`/system/framework/services.jar`。

## 适用环境

- 机型：小米 14 Ultra（`aurora` / `24031PN0DC`）—— 其他小米机型理论上可行，但 `services.jar` 与系统版本强绑定，必须重新制作
- 系统：PixelOS `CP2A.260605.016`（Android 17 / SDK 37）
- Root：KernelSU / SukiSU（Magisk 也可）
- 前置模块：`MIUI-Core`、`MiuiAccount`、`MiuiGallery`（本模块只解锁权限，不提供小米应用本体）

> `services.jar` 与具体系统版本一一对应。**换 ROM 版本必须重新制作本模块**，
> 否则开机脚本会检测到版本不符并自动跳过挂载（不会把手机搞挂）。

## 安装

1. 确认三个前置模块已安装并生效
2. 在 KernelSU / SukiSU 管理器里选择「安装模块」，刷入本 zip
3. 重启，等待 1~2 分钟

安装脚本会自动处理与 `MiuiAccount` 模块的冲突（该模块如果也放了 `services.jar`，
会被移到 `/data/adb/backup/` 并改由本模块统一提供，避免双重挂载）。

## 验证是否生效

```sh
su -c 'md5sum /system/framework/services.jar'
# 应输出模块内的 MD5，见 module.prop 同目录 config.env

su -c 'cat /data/adb/miui_cloud_fix.log'
```

日志里出现 `手动 overlay 挂载成功` 或 `标准模块挂载已生效` 即为正常。

打开小米相册，能看到云相册照片并自动下载，就说明整条链路通了。

## 安全边界说明

第二处补丁（`isAccountManagedByCaller`）会让**所有**应用都能读写账号数据，
包括 Google 账号的 token。这是为了打通小米账号而付出的代价。

对已经 BL 解锁 + Root 的设备，安全基线本就不在「防恶意应用」这一档，
但请避免安装来源不明的普通 APK。

## 出问题怎么办

| 情况 | 处理 |
|---|---|
| 开机卡住 / 循环重启 | 什么都不用做，连续 2 次未正常开机后补丁自动停用 |
| 想手动停用 | `su -c 'touch /data/adb/miui_cloud_fix.fails && echo 2 > /data/adb/miui_cloud_fix.fails'` 后重启 |
| 想彻底卸载 | 管理器里卸载模块并重启，`uninstall.sh` 会还原被移走的文件 |
| 系统升级后失效 | 正常现象，重新制作对应版本的 `services.jar` 并重装 |

## 已知未修复

云服务设置页里勾选「云同步」开关会崩：

```
NoSuchMethodError: No interface method setMiSyncStrategy(...) in IContentService
```

这是 MIUI 往 AOSP 的 `IContentService` 里加的私有接口，需要同时改 `framework.jar`
的接口声明和 `ContentService` 实现，工作量远大于本模块的范围。不影响相册同步本身。

## 文件构成

```
module.prop             模块信息
customize.sh            安装阶段：版本指纹、依赖检查、冲突处理、备份
post-fs-data.sh         开机早期：版本校验、失败计数、挂载补丁
service.sh              开机完成 60 秒后清零失败计数
uninstall.sh            卸载时还原
config.env              安装时生成的系统指纹（用于开机校验）
system/framework/services.jar   打过补丁的框架包
```
