# 一体化模块设计方案

目标：清空数据后，刷**一个**模块即可得到可用的小米云服务 + 相册（含全部 APK）。
日期：2026-11-22

---

## 一、现状调研结论

### 1.1 三个模块分别在做什么

| 模块 | 作者 | 体积 | 实际提供的内容 |
|---|---|---|---|
| **MiuiCore** | Rei Ryuki the Fixer | 26 MB | MIUI 的 23 个 Java 库 jar、`framework-ext-res.apk`、`miui.apk`、`miuisystem.apk`、16 个 native 库、56 个机型配置 xml、权限 xml、`shelld` 守护进程 |
| **MiuiAccount** | wushidi | 25 MB | Account / MiCloud / FindDevice / RtMiCloudSDK 四个 APK + 3 个权限 xml |
| **MiuiGallery** | Rei Ryuki the Fixer | 118 MB | 相册 APK + 19 个 .so（arm64 + arm）+ 3 个权限 xml |

MiuiCore 是底座：它通过 `platform-miui.xml` 用 `<library>` 把 MIUI 的 jar 和 apk 注册成"可链接库"，小米应用才能 `uses-library` 加载它们。
缺了它，MiuiAccount 和 MiuiGallery 都起不来。

### 1.2 发现的问题（合并时要一并修掉）

| # | 问题 | 影响 | 处理 |
|---|---|---|---|
| 1 | `RtMiCloudSDK.apk` 在 MiuiCore 和 MiuiAccount 里各有一份，内容不同（差 5 字节，MD5 不同） | 谁在后面谁覆盖，顺序一变行为就变 | 统一用 MiuiAccount 那份（当前系统实际跑的就是它，已验证） |
| 2 | `micloud-sdk.xml` 两份完全相同 | 冗余 | 去重 |
| 3 | `device_features/` 有 56 个机型配置，**没有 aurora（小米 14 Ultra）** | MIUI 应用读不到本机特性，行为降级 | 补一份 aurora.xml |
| 4 | `platform-miui.xml` 声明了 4 个不存在的 jar（`MiCloudLibShared.jar`、`global-miui11/12-empty.jar`、`global-cleaner-empty.jar`） | 加载时报错/被忽略 | 删掉这些声明 |
| 5 | 三个模块脚本大量重复（`set_perm_recursive`、架构检测各写两遍） | 难维护 | 合并成一份 |
| 6 | 脚本调用 `magisk --denylist`、`magisk --sulist`、`magiskpolicy` | KernelSU 上全部不存在，静默失败 | 判断后再用，缺失就跳过 |
| 7 | MiuiGallery 带 32 位 `lib/arm/*.so`（约 30MB） | 小米 14 Ultra 是纯 64 位，用不上 | 删除 |

### 1.3 性能实测（关键结论）

| 项目 | 实测值 |
|---|---|
| tmpfs 写入速度 | **2.6 GB/s** |
| 复制整个相册模块（116 MB）到 tmpfs | **169 ms** |

> 结论：**"把 180MB 复制到内存再 overlay"不是性能瓶颈**，300ms 级别。
> 常驻内存占用 180MB（16GB 设备可忽略）。
> 真正拖慢开机的是脚本里大量的 `find` + `chcon` 遍历，以及 7 次独立 overlay 挂载。

### 1.4 KernelSU 环境下的命令可用性

| 命令 | 状态 |
|---|---|
| `resetprop` | ✅ 有（`/data/adb/ksu/bin/resetprop`），MiuiCore 改 `ro.miui.ui.version.code` 等属性靠它 |
| `magiskpolicy` | ❌ 没有，但模块自带 `libmagiskpolicy.so` 可替代 |
| `magisk`（denylist/sulist） | ❌ 没有，相关代码静默失效（无害） |
| `ksud` | ✅ 有 |

---

## 二、一体化模块设计

### 2.1 模块结构

```
miui_cloud_suite/
├── module.prop
├── customize.sh              安装：机型/系统校验、冲突清理、完整性自检
├── post-fs-data.sh           开机早期：挂载 + SELinux 策略 + 公开库注册
├── service.sh                开机后：属性、shelld 守护、appops 授权
├── uninstall.sh
├── utils.sh                  共用函数（日志/权限/挂载探测）
├── tools/
│   ├── libmagiskpolicy.so    SELinux 策略注入（KSU 无 magiskpolicy 时用）
│   └── sepolicy.rule
├── system/
│   ├── framework/
│   │   ├── services.jar          ★ 我们的两处补丁
│   │   ├── miui-framework.jar    ← MiuiCore
│   │   ├── ...（共 23 个 jar）
│   │   └── framework-ext-res/framework-ext-res.apk
│   ├── app/miuisystem/miuisystem.apk
│   ├── priv-app/
│   │   ├── Account/Account.apk
│   │   ├── MiCloud/MiCloud.apk
│   │   ├── FindDevice/FindDevice.apk
│   │   ├── RtMiCloudSDK/RtMiCloudSDK.apk
│   │   ├── miui/miui.apk
│   │   └── MiuiGallery/{MiuiGallery.apk, lib/arm64/*.so}
│   ├── lib64/*.so（16 个）
│   ├── bin/shelld
│   └── etc/
│       ├── permissions/*.xml
│       ├── default-permissions/*.xml
│       ├── sysconfig/*.xml
│       └── device_features/aurora.xml
└── vendor/etc/public.libraries.txt
```

体积估算：

| 部分 | 现状 | 精简后 |
|---|---|---|
| MiuiCore | 26 MB | 22 MB（去掉其他架构的 libmagiskpolicy） |
| MiuiAccount | 25 MB | 25 MB（去重 RtMiCloudSDK） |
| MiuiGallery | 118 MB | 88 MB（删 32 位 so） |
| services.jar 补丁 | 25 MB | 25 MB |
| **合计** | 194 MB | **约 160 MB**（zip 压缩后约 120 MB） |

### 2.2 开机流程（优化后）

```
post-fs-data（约 1 秒内完成）
  1. 版本校验（display.id 与安装时不一致 → 跳过挂载，不动系统）
  2. 失败计数（连续 2 次未开机 → 自动停用）
  3. 一次性 overlay 挂载 6 个目录：
     /system/framework  /system/app  /system/priv-app
     /system/lib64      /system/etc  /system/bin
     （文件从 /data 复制到 tmpfs，约 300ms）
  4. 应用 sepolicy.rule（一次 magiskpolicy，不做逐文件 chcon）
  5. 注册 public.libraries.txt

service（boot_completed 后）
  1. resetprop 设置 MIUI 版本属性
  2. 拉起 shelld 守护
  3. 给小米应用授予存储/媒体 appops
  4. 60 秒后清零失败计数
```

### 2.3 相比现在的改进

| 维度 | 现在（三模块 + 外部脚本） | 一体化后 |
|---|---|---|
| 安装 | 装 3 个模块 + 手动配 overlay 脚本 | 刷 1 个 zip |
| 性能 | 7 次 overlay、逐文件 chcon、重复 find | 6 次 overlay、策略一次注入 |
| 重复文件 | RtMiCloudSDK ×2、xml ×2 | 已去重 |
| 机型适配 | 无 aurora 配置 | 内置 aurora.xml |
| 失效代码 | `magisk` 命令静默失败 | 显式判断并跳过 |
| 可维护 | 三份脚本各改一遍 | 一份脚本 + 共用函数库 |
| 体积 | 194 MB | 约 160 MB |

---

## 三、清空数据后的完整流程（务必按顺序）

> ⚠️ **factory reset 会清空 `/data/adb`**，也就是所有 KSU 模块和 root 授权记录。
> 但 **boot 分区不受影响，KernelSU 本身还在**，重新授权即可，不用重刷 boot。

```
1. 备份：导出当前可用的模块 zip、/data/adb/backup（可选）
2. 恢复出厂设置
3. 开机 → 打开 KernelSU 管理器 → 重新授权 root（首次会提示）
4. 刷入 miui_cloud_suite.zip
5. 重启（首次开机较慢，系统要扫描 6 个新系统应用，约 2-5 分钟）
6. 打开小米相册 → 会提示登录 → 登录小米账号
7. 相册自动开始同步云照片
```

第 6 步必须手工：模块能让应用"看得见"账号，但登录本身要你的账号密码/验证码。

---

## 四、需要你拍板的三件事

### ① aurora.xml 要不要做

补上小米 14 Ultra 的机型特性配置，理论上让 MIUI 应用行为更正确（相机联动、特性开关等）。

- **做法**：从 HyperOS 固件里提取 `/system/etc/device_features/aurora.xml`
- **代价**：要下载 HyperOS 线刷包（约 6 GB）解包提取
- **建议**：**先不做**。现在没有它相册和云服务都能正常工作，属于锦上添花

### ② 32 位 so 要不要删

MiuiGallery 带 `lib/arm/*.so`（32 位），小米 14 Ultra 是纯 64 位设备用不到。

- **删掉**：省 30MB，风险低
- **建议**：删

### ③ 要不要保留「只换相册新版」的能力

一体化之后，换相册版本就得重打整个包。

- **方案 A（纯粹）**：一个大包，简单直接
- **方案 B（分层）**：base 包（Core + Account + 补丁）+ gallery 包（相册），换相册只刷后者
- **建议**：方案 A。你要的是"刷一个搞定"，分层反而增加复杂度

---

## 五、实施顺序（避免把手机刷死）

1. **先在现有环境做"无损验证"**：不删现有模块，把一体化模块装成独立模块，验证共存不冲突
2. **再验证"干净环境"**：手动禁用三个老模块（改名 `disable`），重启，只留一体化模块，确认一切正常
3. **最后才建议清空数据**：确认前两步都通过
4. 全程保留 `uninstall.sh` 和备份包，出问题能退回

---

## 六、已知无法解决的部分

| 问题 | 原因 |
|---|---|
| 云服务设置页勾选"云同步"崩溃 | `NoSuchMethodError: setMiSyncStrategy` —— MIUI 私有接口，需改 `framework.jar` |
| 云服务主界面偶发 `Resources$NotFoundException` | MIUI 私有资源 ID 在 AOSP 上不存在 |
| 账号登录需手动 | 无解，属于账号安全设计 |
| 挂载痕迹可被检测 | 内核无 SusFS，overlay 必然可见 |
