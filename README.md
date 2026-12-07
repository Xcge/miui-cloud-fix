# 小米云服务 / 相册 · PixelOS 适配方案

小米 14 Ultra（aurora）+ PixelOS `CP2A.260605.016`（Android 17）
状态：**已打包成可刷入模块，实测通过** —— 云服务登录态正常、相册自动同步照片。

---

## 一、最终方案：一个模块解决

**产物：`miui_cloud_fix-v1.0.zip`（10 MB）**

刷入后自动完成全部工作，不需要再手动改数据库、不需要手敲任何命令。

### 相比早期手工方案的变化

| 项目 | 早期手工做法 | 现在 |
|---|---|---|
| 账号可见性 | 手改 `accounts_de.db` 的 visibility 表补两行 | **已废除**，改由框架补丁实现，换机/重装自动生效 |
| 权限放行 | 手改 `services.jar` 放进 MiuiAccount 模块 | 模块自带，安装时自动处理冲突 |
| 开机保护 | 手动放两个脚本到 `post-fs-data.d` / `service.d` | 模块内置 |
| 部署方式 | 一条条 adb 命令 | 管理器里刷 zip |

### 为什么能去掉数据库改动

`AccountManagerService.resolveAccountVisibility()` 是「某个应用能不能看见某个账号」的判定入口。
给它加一条规则：**账号类型是 `com.xiaomi` 就直接返回可见**。
于是数据库里有没有那两行都不影响，新机器、新账号 ID 全都自适应。

### 两处框架补丁

| 方法 | 改动 | 作用 |
|---|---|---|
| `isAccountManagedByCaller(String,int,int)Z` | 恒返回 `true` | 解除 `getUserData` 的 `SecurityException`，云服务不再闪退 |
| `resolveAccountVisibility(Account,String,UserAccounts)Integer` | `type == "com.xiaomi"` 时返回 `1`（可见） | 让云服务/相册能读到小米账号 |

⚠️ 第一处是全局放行，会让所有应用可读写账号数据（含 Google token）。
设备已 BL 解锁 + Root，安全基线本就不高，但请勿安装来源不明的普通 APK。

---

## 二、模块工作方式

```
模块目录 /data/adb/modules/miui_cloud_fix/
├── config.env          安装时记录的系统指纹（display.id / 机型 / jar MD5）
├── customize.sh        安装阶段：校验环境、处理与 MiuiAccount 的冲突、备份
├── post-fs-data.sh     开机早期：版本校验 → 失败计数 → 挂载 jar
├── service.sh          开机完成 60 秒后清零失败计数
├── uninstall.sh        卸载时还原被移走的文件
└── system/framework/services.jar
```

### 挂载策略（三级降级）

1. **标准魔法挂载**（KernelSU/Magisk 正常工作时）：检测 MD5 一致就收工
2. **注入已有 overlay**：若别的脚本已挂 `/system/framework`，把 jar 塞进它的 upper
3. **tmpfs + overlayfs 手动挂载**：应对本机 `/data` 为 f2fs + casefold、内核拒绝 overlay 的情况
   （文件先复制到 `/dev` 的 tmpfs 再挂，绕开限制）

本机走的是第 3 条，日志可见 `手动 overlay 挂载成功`。

### 两道安全阀

| 机制 | 触发 | 效果 |
|---|---|---|
| 版本校验 | `ro.build.display.id` 与安装时不一致 | 不挂载，避免刷了新版 ROM 后 system_server 反复崩溃 |
| 失败回滚 | 连续 2 次未正常开机 | 自动停用，第三次数直接跳过挂载 |

两者都已实测验证。

---

## 三、换系统版本后怎么重做

`services.jar` 与该系统的 framework 一一对应，**ROM 换版本必须重做**。

```sh
# 1. 取出新系统的框架
adb shell su -c 'cp /system/framework/services.jar /data/local/tmp/x.jar; chmod 666 /data/local/tmp/x.jar'
adb pull /data/local/tmp/x.jar ./

# 2. 用壳 APK 包住 classes.dex，让 apktool 能反编译
#    （apktool2.jar 在本目录，apktool.jar 那个 4.3MB 版本是损坏的）
java -jar apktool2.jar d -r -f svc_shell.apk -o svc_src

# 3. 改 AccountManagerService.smali 两个方法（见项目记忆里的完整 smali 片段）

# 4. 重新编译
java -jar apktool2.jar b -r svc_src -o svc_new.apk

# 5. 重建 jar：只替换 classes.dex，其余条目原样保留
#    必须保持 STORED + 4 字节对齐，否则 ART 读不了
```

重建脚本的关键约束：
- `classes.dex` 用 `zipfile.ZIP_STORED`（不压缩）
- 数据偏移必须 4 字节对齐（用 extra field 填充）
- 其余条目（classes2.dex、classes3.dex、META-INF…）原样拷贝

---

## 四、目录内容

| 文件 | 说明 |
|---|---|
| `miui_cloud_fix-v1.0.zip` | **可刷入模块（最终产物）** |
| `module/` | 模块源码，改完重新打包即可 |
| `services.jar.patched` | 早期手工版（`f521215e`，仅恒返回 true，无可见性补丁） |
| `accounts_de.db.working` | 早期手工方案的数据库快照，**现已不需要** |
| `scripts/` | 早期手工脚本，现已并入模块，仅作历史参考 |
| `apktool2.jar` | 反编译工具（可用） |

---

## 五、已知未修

云服务设置页勾选「云同步」会崩：

```
NoSuchMethodError: No interface method setMiSyncStrategy(...) in IContentService
```

MIUI 往 AOSP 的 `IContentService` 加了私有接口。要修得同时改 `framework.jar` 的接口声明
与 `services.jar` 里 `ContentService` 的实现，工作量远超本次范围。不影响相册同步本身。

`MiCloudMainActivity` 偶发 `Resources$NotFoundException: Resource ID #0x10e0104` 也是同类问题
（MIUI 私有资源在 AOSP 上不存在），只在手动点进云服务主界面时出现。
