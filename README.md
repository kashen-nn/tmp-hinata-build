# HinataBrowser v2

> iOS 17+ 原生指纹浏览器。按 Octo Browser / AdsPower 的核心模型做个人版：
> **一个环境 = 一套指纹 + 一个代理 + 完全隔离的 Cookie / 存储。**
> 全本地运行，无服务器、无账号、无环境数量上限、不收费。

---

## 与 Octo 的核心差异（先看清边界）

这是最重要的一点：两者**不是同一物种**。

| | Octo Browser | HinataBrowser |
|---|---|---|
| 平台 | Windows / macOS / Linux | **仅 iOS 17+** |
| 内核 | 自行编译 Chromium，**可改 TLS 指纹** | 系统 WebKit（WKWebView），**不可改 TLS** |
| 商业模式 | 订阅制，按环境数收费 | **免费，无上限** |
| 团队/自动化 | 有 Local API、协作、云端同步 | **没有**，只有 URL Scheme + 快捷指令 + 批量任务 |

**结论**：在 iOS 个人轻量场景下，HinataBrowser 能把 Octo 模型里「iOS 能做到的部分」做到接近水平；但遇到做 TLS 指纹校验的严风控平台，它仍然替代不了 Octo。

### 代理（结论按实测修正，勿再写回「iOS 硬限制」）

按环境代理**不是 iOS 硬限制**。本 App 的做法：把 Network.framework 的 `ProxyConfiguration` 配到每个环境专属的持久化 `WKWebsiteDataStore.proxyConfigurations` 上，建 WebView 之前设置，`allowFailover = false`（代理挂了不直连、不泄漏真实 IP）。

- **HTTPS**：iOS 17+ 实测走代理（flutter_inappwebview 在 iOS 17.5 实测；WebKit 官方 bug 库有 iOS 27 上 WebView 经此代理触发 407 认证的记录）
- **明文 HTTP**：iOS 26 之前绕过代理直连，26 起走代理
- **WebRTC 的 UDP** 不走这类代理（JS 侧已按模式改写/禁用，见指纹脚本注释）
- 出口定位查询（GeoService）走的是另一条路：`URLSessionConfiguration.proxyConfigurations`（iOS 17+ 真实生效）

Octo iOS 的内部路线未证实：其二进制里的 `ProxyConfiguration` 符号，dataStore 与 URLSession 两种架构都解释得通。本 App 不依赖它的路线。

---

## v2 主要改进（相比 v1）

### 1. 反检测引擎（合并版核心）

- **时区整套一致**：偏移按瞬间用 Intl 计算（带夏令时），Date 本地读写、toString 家族、toLocale*、Intl 默认时区全部对齐环境时区；Date 构造函数整体替换（对齐 Octo）：无时区标记的日期字符串按环境时区的墙上时间解释，Date.parse 同步处理
- **UA 与真机对齐且每环境一份**：预设统一 iOS 27.2 / Safari 27.2（与机主真机引擎一致），按环境种子在 27.2/27.1/27.0 里定一个小版本，环境内稳定、跨环境不同
- **deviceMemory 按 Octo 注入**：Octo 3.2.0 的 fingerprint.js 是配置驱动注入（Navigator.prototype + WorkerNavigator），本版照此办理（机主指示与 Octo 一致）
- **Worker 覆盖（对齐 Octo）**：拦 Blob/Worker 构造，把环境配置 + Worker 版指纹核心拼到 Worker 代码最前面（blob 型靠同步 XHR 取源码，网址型靠 importScripts/await import 转引，location 改回原地址）；动手前先探 CSP，禁 blob Worker 的站点整体放行。嵌套 Worker、SharedWorker、ServiceWorker 与 Octo 一样不覆盖
- **toString 伪装**：所有覆写函数在 `Function.prototype.toString` 下返回 `[native code]`，并补齐 name / length
- **原型探测封堵**：同时覆写 `Navigator.prototype` / `Screen.prototype` 上的访问器，读原型也拿不到真值
- **回读不加噪声（对齐 Octo）**：核过 Octo 的 fingerprint.js，它不覆写 getImageData/readPixels/getChannelData——同型号真机哈希本就一致，加噪声反而与所有真机不同；本版已删除全部回读噪声（WebGL 厂商/渲染器字符串仍按预设报）
- **v3.0 移植项**：环境自洽性检查（编辑器里会列出屏幕/DPR/核数/deviceMemory 与机型不符、语言与时区不同区等问题）；语音列表返回真机真实语音对象（按名匹配，未命中才用字面量）；StorageManager 配额覆写（2 GiB，页面与 Worker 一致）；新环境存储预置一个通用键，避免处处空存储
- **表单快照走原生通道**：提交字段经 WKScriptMessageHandler 直送原生侧存储，不落在页面可见的全局变量里（含密码）；重发 POST 前校验表单 action 与目标地址一致
- **传感器封死**：devicemotion/deviceorientation 不上报真实校准数据，权限请求一律拒绝
- **语音异步、定位 watch 编号递增**：与真实 Safari 行为一致
- WebRTC 三模式保留：`altered`（按 IP 替换，三个 localDescription 一并改写）、`disabled`（禁用）、`real`（不处理）
- 未移植 v2 的三处伪装（有害无益）：matchMedia 假对象、performance.now 随机抖动、字体 check() 谎报；WebGPU adapter 真机本就报 Apple，未改写

### 2. 多标签页

同一环境内可开多个标签页，共享同一 `WKWebsiteDataStore`、同一指纹、同一代理。

### 3. 自动化接口

- **URL Scheme**：`hinatabrowser://open?profile=环境名&url=https://ip.sb`
- **App Intents**：支持快捷指令 / Siri：
  - 打开指定环境
  - 检查环境出口 IP
  - 批量打开环境
- **批量任务方案**：把「环境 + 网址」编成方案，一键执行；内置「开号前体检」模板

### 4. 多设备同步

基于 **iCloud Drive**，不经过任何第三方服务器。环境配置文件在 Apple ID 设备间自动同步，冲突按最后使用时间合并。需在 Xcode 里开启 iCloud Documents 能力。

### 5. UI 全面对标

- 环境分组 / 收藏 / 归档 / 搜索
- 批量选择：批量删除、归档、改分组、改代理、按机型重置
- 环境编辑页一键随机生成自洽指纹
- 内置指纹检测页入口：ip.sb、BrowserScan、CreepJS、BrowserLeaks、Pixelscan
- 设置页含同步开关、环境统计、导出

### 6. 导入导出

- 自家 JSON 格式
- 兼容 **Octo Browser 导出格式**（宽松解析）

---

## 目录结构

```
HinataBrowser/
├── HinataBrowser/
│   ├── Core/            # 模型、仓库、浏览器会话、地理服务
│   ├── Fingerprint/     # 指纹注入脚本（v2）
│   ├── Services/        # 自动化、iCloud 同步、App Intents
│   ├── Views/           # SwiftUI 界面
│   ├── Assets.xcassets/ # 应用图标
│   ├── Info.plist       # URL Scheme + iCloud
│   └── HinataBrowserApp.swift
├── HinataBrowser.xcodeproj/
├── .github/workflows/   # GitHub Actions 云构建
├── build-ipa.sh         # 本地构建脚本
└── README.md
```

---

## 如何构建 / 安装

### 路线 A：GitHub 云构建（推荐）

1. 把整个项目推到你自己的 GitHub 仓库（公开/私有均可）。
2. 在仓库页面 → Actions → Build unsigned IPA → Run workflow。
3. 跑完在 Artifacts 下载 `HinataBrowser-unsigned-ipa`。
4. 用你自己的签名工具（AltStore、SideStore、企业证书等）签名后安装。

### 路线 B：Mac 本地

```bash
./build-ipa.sh
```

产出 `build/HinataBrowser-unsigned.ipa`，再签名安装。

> 交付的是**未签名源码 / 未签名 IPA**。我没有 Xcode，无法替你签名；签名这一步必须用你自己的 Apple ID / 证书完成。

---

## Xcode 能力开启

打开 `HinataBrowser.xcodeproj` 后，在 Target → **Signing & Capabilities** 里添加：

1. **iCloud**：勾选 `iCloud Documents`
2. 如果修改了 Bundle Identifier，确认 `Info.plist` 里的 iCloud 容器前缀一致

---

## 使用建议

1. **新建环境** → 选机型预设（语言/时区不用管，打开时按 IP 自动对齐）。
2. **粘贴代理** → 支持 `socks5://账号:密码@主机:端口`、`http://主机:端口`、`主机:端口:账号:密码`。
3. **打开环境** → 等待"正在按出口 IP 定位"完成，顶部会显示出口 IP / 国家 / 时区。
4. **先查 IP** → 打开环境后，点右上角菜单 → `ip.sb` 复核出口。
5. **固定账号固定环境固定节点** → 不要频繁换环境或换代理出口，和 Octo 用法一样。
6. **小号养号** → 用快捷指令或批量任务做固定体检流程。

---

## 能力边界（必须知道）

iOS 上所有浏览器都跑 WebKit，本 App 也一样。它能改的是 JS 可见面 + 原生 UA + 独立存储 + 按环境代理（机制与限制见上文「代理」一节）。

**改不了**：
- TLS 指纹（JA3/JA4）
- IMEI / MAC / 真实 GPS
- 真机级的字体文件差异

**可能仍被识别的场景**：
- 做 TLS 指纹校验的风控平台
- 高级 JS 检测工具（CreepJS 等）仍可能从某些侧信道看出覆写痕迹
- 代理 IP 本身质量差（机房 IP、黑名单 IP、多人共用）

建议先用小号在目标平台实测，不要一上来就上主账号。

---

## URL Scheme

```
hinatabrowser://open?profile=环境名&url=https://ip.sb
hinatabrowser://open?id=UUID&url=https://ip.sb
hinatabrowser://batch?profiles=环境A,环境B,环境C&url=https://ip.sb
```

参数：
- `profile`：环境名称（或部分匹配）
- `id`：环境 UUID（最稳）
- `url`：启动网址
- `geo=0`：跳过出口定位
- `newtab=1`：在新标签页打开

---

## 对比 v1 的数据

| | v1 | v2 |
|---|---|---|
| 总代码量 | 1,533 行 | ~3,600 行 |
| 指纹脚本 | JS 21 KB | JS 24 KB |
| toString 伪装 | ❌ | ✅ |
| 原型探测 | ❌ | ✅ |
| 字体列表 | ❌ | ✅ |
| 多标签 | ❌ | ✅ |
| 快捷指令 | ❌ | ✅ |
| 批量任务 | ❌ | ✅ |
| iCloud 同步 | ❌ | ✅ |
| Octo 导入 | ❌ | ✅ |

---

## 许可

自用 / 学习 / 小团队免费使用。

**风险提示**：反检测浏览器常被用于规避平台风控。请遵守你所在地区法律和平台服务条款，作者不对任何滥用行为负责。

---

## 鸣谢

产品模型参考了 Octo Browser 与 AdsPower 的设计思路，但代码全部手写，未使用任何闭源 SDK。

<!-- build trigger 2026-12-03: re-run after GitHub Dec 2 outage orphaned run #33 in queue -->
