# 三角洲 iOS 导入器 v2

一键把 pak 替换进游戏 paks 目录的 iOS App（侧载安装，不越狱）。

---

## 一、这版修了什么

| # | 原版问题 | v2 修法 |
|---|---|---|
| 1 | `md5()` 用 `contents(atPath:)` 把整个文件读进内存 | 改 4MB 分块流式 hash，1.8GB 也不爆内存 |
| 2 | `copyItem` 复制大文件无进度 | 改分块复制 + 实时进度条 |
| 3 | App Group ID 靠 `group.<bundleid>` 猜 | 运行时用 `SecTaskCopyValueForEntitlement` 读真实 entitlements，三级兜底 |
| 4 | 符号名写死，失败只报"符号缺失" | 多库 × 多候选名逐个 `dlsym`，打出具体缺哪个 |
| 5 | 无法排查 | 加「诊断」按钮：打印 entitlements、符号加载结果、Bundle 列表 |
| 6 | 目标 pak 文件名写死 | 实时列出 paks 目录，点选要替换的，默认选中 chunk31 |
| 7 | 没有回滚 | 加「回滚到最近一次备份」按钮 + 导入前强制备份（备份失败则中止） |
| 8 | 覆盖失败会留半截文件 | 复制失败自动恢复备份；md5 不一致自动回滚 |

---

## 二、目录结构

```
ios_importer_v2/
├─ project.yml                 XcodeGen 配置
├─ codemagic.yaml              云端编译（无需 Mac）
└─ DeltaForceImporter/
   ├─ ContentView.swift        UI + 导入逻辑
   ├─ SandboxEscape.h/.m       worse_query 沙盒逃逸封装
   ├─ DeltaForceImporter-Bridging-Header.h
   ├─ Info.plist
   └─ DeltaForceImporter.entitlements
```

---

## 三、编译（不用 Mac）

### 方式 A：Codemagic（推荐，免费）

1. 把整个 `ios_importer_v2` 目录推到 GitHub 仓库（分支 `main`）
2. 打开 https://codemagic.io → 用 GitHub 登录（不需要绑卡）
3. Add application → 选你的仓库
4. 它会自动识别 `codemagic.yaml` → 点 **Start new build**
5. 约 5~8 分钟，产物在 Artifacts 里下载：`DeltaForceImporter.ipa`

免费额度：每月 500 分钟，这个项目一次约 6 分钟，够用几十次。

### 方式 B：有 Mac

```bash
brew install xcodegen
xcodegen generate --spec project.yml
open DeltaForceImporter.xcodeproj
# Xcode 里选真机 → 改签名团队 → Run
```

### 方式 C：Theos（Linux，难）

需要 `cctools-port` + `ldid` + iPhoneOS SDK，坑多，不推荐。

---

## 四、签名安装（关键）

编译出来的 IPA 是**未签名**的，必须用带 App Group 的方式签名：

| 工具 | 免费 Apple ID | App Group |
|---|---|---|
| **AltStore** | ✓ | 自动创建 ✓ |
| **SideStore** | ✓ | 自动创建 ✓ |
| **Sideloadly** | ✓ | 自动创建 ✓ |
| Esign / GBox（共享证书） | — | ❌ 会报 "No App Group" |

**必须用 AltStore / SideStore / Sideloadly + 自己的 Apple ID。**

装完后先点「① 诊断」，看输出里有没有：

```
com.apple.security.application-groups = (
    "group.<你的TeamID>.com.yg.dfimporter"
)
```

有 → 继续。没有 → 签名工具没给 App Group，换工具重签。

---

## 五、使用流程

```
① 诊断        → 确认 entitlements 里有 application-groups，符号全部加载成功
② 检测游戏目录 → 输出 paks 目录路径 + 目录里的 pak 列表
③ 选择 pak    → 从「文件」App 里选你要导入的 pak
④ 一键导入    → 自动备份 → 替换 → 权限对齐 → md5 校验
↩︎ 回滚       → 出问题一键还原
```

导入完成后**必须杀掉游戏进程再启动**（App 里没做自动杀，因为需要额外权限）。
可以在导入前手动从上滑多任务里划掉游戏。

---

## 六、原理备忘

```
worse_query / bad_query 沙盒逃逸：
① 删掉自己 App Group 的 Library/Caches
② 换成指向目标路径的符号链接
③ 调 container_query_* 私有 API 查询 class=7(应用组) part=3(Library/Caches)
④ container_copy_sandbox_token 拿令牌
⑤ sandbox_extension_consume 消费 → 目标路径获得读写权限
⑥ 恢复 Caches 目录（句柄必须活到进程结束）

私有库：/usr/lib/system/libsystem_containermanager.dylib
受影响：iOS 26.0~26.7.2、27.2（Apple 截至 2026-11 未修复）
```

---

## 七、已知限制

1. **iOS 版本**：只在这几个版本区间可用，Apple 修了就失效
2. **必须 App Group**：签名方式不对直接报错
3. **Bundle 权限**：如果游戏 .app 目录属主是 root，普通用户写入会失败 —— 诊断页面会把这个错误明确打出来
4. **游戏更新**：游戏更新后 paks 目录里的 pak 名字可能变，重新点「检测游戏目录」即可

---

## 八、排查表

| 现象 | 原因 | 处理 |
|---|---|---|
| 诊断里 entitlements 没有 application-groups | 签名工具没给 App Group | 换 AltStore/SideStore/Sideloadly 重签 |
| `App Group 容器不存在` | group id 和设备上签的不一致 | 看诊断页打印的真实 group id，改 Info.plist 的 AppGroups |
| `查询无结果（容器管理器没跟随符号链接）` | iOS 版本已修补 | 换低版本设备 |
| `sandbox_extension_consume 失败` | token 无效 / 目标路径不存在 | 确认目标路径拼写 |
| 写入失败 权限不足 | Bundle 目录属主是 root | 只能越狱设备做，或改用 Data 容器方案 |
| 游戏没变化 | 没杀进程 / pak 名字不对 | 杀进程重启；确认替换的是游戏实际加载的那个 pak |
