# 三角洲 iOS 自动导入器（极简版）

只做一件事：**选 pak → 一键导入**。用 `bad_query` / `worse_query` 沙箱逃逸（不需要越狱）。

## 界面（就 3 个按钮）

```
┌─────────────────────────────────┐
│  三角洲 iOS 导入器                │
├─────────────────────────────────┤
│  状态                            │
│  游戏目录：未检测                 │
│  pak：未选择                     │
├─────────────────────────────────┤
│  ① 获取沙盒权限 + 检测游戏        │
│  ② 选择 pak                      │
│  ③ 一键导入（备份+替换+权限+验证） │
├─────────────────────────────────┤
│  日志                            │
│  > exploit 符号已加载             │
│  > 已获得 /private/var/... 访问权 │
│  > 找到 paks 目录                │
│  > 已备份 / 已写入 / md5 ✓        │
└─────────────────────────────────┘
```

## 技术原理

参考 `forcequitOS/worse_query` 公开 PoC（GPL-3.0 上游）：

```
1. 删掉 App Group 的 Library/Caches
2. 把它改成指向目标路径的符号链接
3. 调用 container_query_* 私有 API：
     container_query_set_class(q, 7)              // APP_GROUP
     container_query_set_group_identifiers(q, ids)
     container_query_set_part(q, 3)               // LIBRARY_CACHES
     r = container_query_get_single_result(q)
     token = container_copy_sandbox_token(r)
     handle = sandbox_extension_consume(token)
4. 容器管理器跟随符号链接，为目标路径签发沙盒扩展（不校验目标是否在容器内）
5. 恢复 Caches 目录，保留 handle 活到进程结束
```

实现文件：`DeltaForceImporter/SandboxEscape.m`（ObjC，用 dlsym 动态取符号，不依赖私有头文件）

## ⚠️ 签名要求（关键，不满足会失败）

**必须用带 App Groups 的显式 App ID 签名**：

| 签名工具 | 是否支持 | 说明 |
|---|---|---|
| **AltStore / SideStore** | ✅ | 自动创建 App Group，推荐 |
| **Sideloadly + 免费 Apple ID** | ✅ | 自动创建 |
| **自有开发者账号** | ✅ | 手动在开发者后台建 App ID + 勾 App Groups |
| **证书 .p12 + 通配符 profile** | ❌ | `worse_query` 会报 "No App Group" |

`entitlements` 里的 `group.com.yg.dfimporter` 必须和签名时实际授权的 App Group 一致。如果签名工具生成了别的 Group ID（如 `group.<teamid>.com.yg.dfimporter`），改 `Info.plist` 里的 `AppGroups` 数组即可。

## 编译（GitHub Actions，无需 Mac）

```
1. 新建 GitHub 私有仓库
2. 网页手动创建 .github/workflows/build.yml（内容见包内文件）
3. 上传其余文件：project.yml / README.md / DeltaForceImporter/ 整个目录
4. push → Actions 自动编译 3~5 分钟
5. Actions → 那次运行 → Artifacts → DeltaForceImporter-ipa → 下载
6. 解压得 DeltaForceImporter.ipa
```

## 安装

```
AltStore / SideStore / Sideloadly 签名安装（必须带 App Groups）
```

## 使用

```
1. 打开 app
2. 点 ① → 日志出现「✓ 已获得 paks 目录访问权」+「✓ 找到」
3. 点 ② → 从「文件」App 选 pak
4. 点 ③ → 自动备份 + 替换 + chmod 644 + md5 验证
5. 杀掉游戏重开
```

## 支持系统

| 系统 | 后端 | 状态 |
|---|---|---|
| iOS 26.0 – 26.7.2 | bad_query / worse_query | ✅ |
| iOS 27.0 – 27.2 | worse_query | ✅ |
| iOS 17/18 | 需内核链路（本 app 未实现） | ⚠️ |

## 已知限制

1. **iOS 26.7+ / 27.x 必须有 App Group**，否则查询会返回空
2. **只替换 chunk31**（`pak-0-1-pakchunk31-iosclient.pak`）；要替换别的 pak，改 `ContentView.swift` 的 `target()`
3. **没有杀进程权限**，导入后需要手动关闭游戏再开
4. 如果 Bundle 目录扩展失败，先点 ① 获取 `Bundle/Application` 权限再操作

## 文件说明

```
project.yml                              XcodeGen 配置（含 bridging header）
.github/workflows/build.yml              GitHub Actions
DeltaForceImporter/
  DFImporterApp.swift                    SwiftUI 入口
  ContentView.swift                      UI + 导入逻辑
  SandboxEscape.h / .m                   ★ exploit 实现
  DeltaForceImporter-Bridging-Header.h   Swift ↔ ObjC 桥接
  Info.plist                             含 AppGroups
  DeltaForceImporter.entitlements        no-sandbox + App Group
```

## 上游致谢

- [forcequitOS/worse_query](https://github.com/forcequitOS/worse_query) — 沙箱逃逸 PoC
- [forcequitOS/bad_query](https://github.com/forcequitOS/bad_query)
- [QuinnTang74/3106](https://github.com/QuinnTang74/3106) — 参考实现
- [kolbicz/WQFiles](https://github.com/kolbicz/WQFiles)
