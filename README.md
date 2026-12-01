# HinataBrowser v3.0

> iOS 17+ 原生指纹浏览器。按 Octo Browser 的核心模型做的个人版：
> **一个环境 = 一套指纹 + 完全隔离的 Cookie / 存储。**
> 全本地运行，无服务器、无账号、无环境数量上限、不收费。
>
> **v3.0 是对 Octo Browser iOS 3.2.0 逆向之后重写的版本**，详见文末
> 「v3.0：按 Octo Browser iOS 3.2.0 的实际实现重构」。

---

## ⚠️ 先读这一段：iOS 上做不到什么

这是决定"能不能用"的部分，比功能列表重要。

### 1. 代理在 WKWebView 上不生效——但可以在 URLSession 上生效

iOS 的 `WKWebView` **不支持**按实例配置代理。`WKWebsiteDataStore.proxyConfigurations`
这个 API 在 macOS 上有效，在 iOS 上被系统忽略。

但 `URLSessionConfiguration.proxyConfigurations`（iOS 17+）**是有效的**。
Octo Browser iOS 3.2.0 正是靠这一条做代理：native 层用 URLSession 走代理取页面，
再喂给 WebView 渲染。也就是说，**"环境 A 走日本、环境 B 走美国"在 iOS 上并非不可能**，
只是不能指望 WebView 自己走代理。

**v3.0 的现状**：App 里填的代理仍只作记录用途（导出/交接/团队共享），
**WebView 内实际流量走设备系统网络**。要现在就用上按环境代理，只能：

- 在 iOS 系统设置 → Wi-Fi → 配置代理（全局生效，所有环境共用同一个出口）
- 用系统级 VPN / 分流 App（Shadowrocket、Surge 等）按域名或按环境切换

**v3.0 未接入 URLSession 代理链路**，原因与 MITM 相同：要走通必须同时做自签 CA
和 TLS 改写，见文末「TLS MITM」一节。这是当前版本与 Octo 剩下的主要差距。

### 2. TLS 指纹改不了

Octo 自己编译 Chromium，可以改 JA3/JA4。iOS 只能跑系统 WebKit，改不了。
遇到做 TLS 指纹校验的平台（Cloudflare 企业版、Akamai、支付类风控），本 App 会被识别。

### 3. 出口 IP 定位是近似的

`GeoService` 里发 HTTP 请求的 `URLSession` 目前没有配 `proxyConfigurations`，
所以它查到的是**设备当前出口**，不是某个环境代理的出口。

代码里的补偿做法：
- 环境已保存过出口信息时，直接复用，不再查询（避免用本机出口污染记录）
- 首次使用时查到什么就记什么，之后以环境内 pages（如 ip.sb）为准

---

## 与 Octo 的定位差异

| | Octo Browser | HinataBrowser |
|---|---|---|
| 平台 | Windows / macOS / Linux | 仅 iOS 17+ |
| 内核 | 自编译 Chromium，可改 TLS | 系统 WebKit，不可改 TLS |
| 按环境代理 | 支持（进程级） | **v3.0 未接入**（需 URLSession 代理 + TLS MITM） |
| 商业模式 | 订阅制，按环境数收费 | 免费，无上限 |
| 团队协作 | 有 | 无，只有 iCloud 文件同步 |
| Local API | 有（HTTP + Selenium） | 无，只有 URL Scheme + 快捷指令 |

**结论**：它是"单台 iPhone、想要多套独立 Cookie 空间"的工具，
不是 Octo 的替代品。如果你的核心需求是 IP 隔离 + 抗 TLS 检测，iOS 上没有可行方案。

---

## v2.1 修了什么

这一版主要修的是 v2 里**会导致编译失败或功能不工作**的问题：

| 问题 | 后果 | 处理 |
|---|---|---|
| `URLSessionConfiguration.proxyConfigurations` | iOS 上不存在，编译报错 | 移除，改为文档说明 |
| `WKWebsiteDataStore.proxyConfigurations` | iOS 上无效 | 移除，改为文档说明 |
| `ProfileStore` 在 `ContentView` 里又 `new` 了一个 | 两份数据互相覆盖，新建环境会丢失 | 提到 `App` 层用 `@EnvironmentObject` 单例 |
| `BrowserSession` 放进 `@State` | 非 `ObservableObject`，状态不刷新 | 改 `@StateObject` |
| `onResolved` 调用传了 3 个参数 | 闭包签名不匹配，编译报错 | 统一为 2 个参数 |
| `@MainActor` 单例被 `await` 取用 | `await` 一个非 async 表达式，编译报错 | 改为 `await MainActor.run { 单例.xxx }` |
| `SyncService` 缺 `cloudAvailable` | `SettingsView` 引用不到，编译报错 | 补上计算属性 |
| `.autocapitalization(.none)` | iOS 15+ 已废弃，仅警告 | 换 `.textInputAutocapitalization(.never)` |
| `pbxproj` 的 Assets 未加入 Resources | 图标不打进包，构建时告警 | 补 `PBXResourcesBuildPhase` |
| `Info.plist` 要求 `armv7` | 现代设备装不上 | 改 `arm64` |
| `UIRequiredDeviceCapabilities` / 部署目标 | 与 iOS 17 矛盾 | 对齐 |

指纹引擎 v2 的能力保持不变（见下节）。

---

## 还能用的部分

### 反检测引擎

- **toString 伪装**：所有覆写函数在 `Function.prototype.toString` 下返回 `[native code]`
- **原型探测封堵**：读 `Navigator.prototype.language` 也拿到假值和原生函数文本
- **属性描述符对齐**：`enumerable` 与原生一致，`name` / `length` 伪造
- **Object.hasOwn / hasOwnProperty 拦截**：探测方认为伪装函数没有自有 `prototype`
- **字体列表伪装**：按语言返回贴近 iOS 18 实际安装的集合
- **matchMedia 一致性**：`(max-width: 393px)`、`(resolution: 3dppx)` 与 `screen` 自洽
- **WebGPU adapter 信息**：改写 vendor / architecture / device
- **时序噪声**：`performance.now()` 微抖动
- **WebRTC 三模式**：`altered`（ICE 候选与 SDP 全部改写为出口 IP）、`disabled`、`real`

已于 jsdom 实测通过的项目：
`navigator.language` / `screen.width` / `getTimezoneOffset` / getter 的 `toString`
/ `hasOwnProperty(fn,'prototype')===false` / 普通函数未被破坏 / 表单快照采集。

### 环境隔离

每个环境使用 `WKWebsiteDataStore(forIdentifier: UUID())`。
Cookie、localStorage、IndexedDB、Cache、Service Worker 全部分开存储，删除环境时一并清理。
这是 iOS 上能做到的最彻底隔离。

### 多标签页

同一环境内多标签共享同一个 dataStore 和同一套指纹，符合真实浏览器行为。

### 自动化

- URL Scheme：`hinatabrowser://open?profile=环境名&url=https://ip.sb`
- App Intents：打开环境 / 查出口 IP / 批量打开，可接快捷指令与 Siri
- 批量任务方案：把「环境 + 网址」编成清单，一键依次执行

### 多设备同步

iCloud Drive 同步环境配置（不含 Cookie 数据）。冲突按 `lastUsedAt` 合并。
需在 Xcode 里开启 iCloud Documents 能力。

### 导入导出

支持自家 JSON 与 Octo Browser 导出格式（宽松解析）。

---

## 目录结构

```
HinataBrowser/
├── HinataBrowser/
│   ├── Core/            # 模型、仓库、浏览器会话、地理服务
│   ├── Fingerprint/     # 指纹注入脚本
│   ├── Services/        # 自动化、iCloud 同步、App Intents
│   ├── Views/           # SwiftUI 界面
│   ├── Assets.xcassets/
│   ├── Info.plist
│   └── HinataBrowserApp.swift
├── HinataBrowser.xcodeproj/
├── .github/workflows/   # 云构建
├── build-ipa.sh
└── README.md
```

---

## 构建

### 路线 A：GitHub Actions（无需 Mac）

1. 推到自己的 GitHub 仓库
2. Actions → Build unsigned IPA → Run workflow
3. 下载 Artifact 里的 `HinataBrowser-unsigned-ipa`
4. 用 AltStore / SideStore / 自己的证书签名安装

### 路线 B：Mac 本地

```bash
./build-ipa.sh
```

产出 `build/HinataBrowser-unsigned.ipa`。

> 交付物是未签名源码。签名必须用你自己的 Apple ID 或证书完成。

### Xcode 里需要手动开的

Target → Signing & Capabilities：
1. 改 Bundle Identifier 为你自己的
2. 加 **iCloud** → 勾 `iCloud Documents`（不开也行，只是不能同步）

---

## 怎么用

1. **新建环境** → 选机型预设
2. **打开环境** → 首次会定位出口（近似值，见上文限制）
3. **进环境后先开 ip.sb** → 确认真实出口 IP
4. **固定账号固定环境** → 不要频繁换环境，Cookie 隔离是这里唯一稳定的隔离手段
5. **要多 IP** → 只能靠系统级 VPN 或 Wi-Fi 代理切换，App 内做不到

---

## 已知限制汇总

| 项 | 状态 |
|---|---|
| TLS 指纹（JA3/JA4） | 改不了 |
| 按环境独立代理 | 改不了（iOS 限制） |
| IMEI / MAC / 真实 GPS | 改不了 |
| 字体文件本体差异 | 只能伪装 JS 可见列表，文件本身不变 |
| Selenium / Puppeteer 接入 | 无 |
| CreepJS 满分 | 不可能，只能尽量减少破绽 |

建议先用小号在目标平台实测。

---

## 风险提示

反检测浏览器常被用于规避平台风控。请遵守你所在地区的法律和平台服务条款。
作者不对任何滥用行为负责。

---

## v2.2 变更：向 Octo 的产品模型靠拢

> 说明：Octo 与 AdsPower **都没有 iOS 版指纹浏览器**，其移动 App 只是账号管理端。
> 因此这里复刻的是它们的**产品模型**（环境 = 自洽指纹 + 独立存储），不是某个具体客户端。

### 1. 真机参数修正（原来错的地方）

| 项 | v2.0 | v2.2 | 原因 |
|---|---|---|---|
| `deviceMemory` | 6 / 8 | **4** | iOS WebKit 恒返回 4，写 8 是最明显的伪造 |
| UA 版本 | iOS 18.0 | iOS 18.6 | 与系统实际 WebKit 对齐 |
| `availHeight` | = height | height - 62/59/20 | 真机状态栏占位，相等即破绽 |
| 机型表 | 9 款（含错配） | 12 款，逐个核对分辨率/DPR 核数 | — |

### 2. 「生成新设备」取代「随机化」

`BrowserProfile.regenerateAsNewDevice(existing:)`：
- 机型 × 地区**成对生成**，不会出现「日语 + 纽约时区」
- 自动避开已有环境的「机型+语言」组合（10 机型 × 10 地区 = 100 个槽位）
- 复制环境时**同时重生成机型组合**，不再只是换 UUID

工具栏 `+` 现在有两个入口：**生成新设备**（一键自洽）/ **手动配置**。

### 3. 自洽性检查

`profile.consistencyIssues` 会报出：屏幕/DPR/核数与机型不符、deviceMemory 非 4、
语言时区错配、iPad 用 iPhone UA。

### 4. 新增 JS 一致性补丁

`screen.availTop/availLeft/availHeight`、`screen.orientation.type/angle`、
`visualViewport.width/height/scale` 全部跟随 screen 同一数据源。

### 仍然做不到

TLS 指纹（JA3/JA4）、真实字体差异、按环境分流代理。
> **批量注册时，代理不生效比指纹不完美致命得多**：同一 IP 下 10 台"新设备"，
> 比 1 台老设备更可疑。请在系统 Wi-Fi / VPN 层按环境切换出口。
> 按环境代理本身在 iOS 上并非不可实现（见上文「代理在 WKWebView 上不生效」），
> 但它依赖 URLSession 代理 + TLS 改写，v3.0 未接入。

---

## v3.0：按 Octo Browser iOS 3.2.0 的实际实现重构

> 依据：对 `net.octobrowser.mobile` 3.2.0 IPA 的逆向分析（`fingerprint.js` 84KB + 二进制符号表）。

### 一、最重要的策略纠正：噪声是反效果

Octo 的 `fingerprint.js` 里**完全没有** Canvas / WebGL Image / Audio 的噪声代码。
理由：真机同型号的 Canvas 哈希高度一致，逐环境注入噪声会造出
「100 台 iPhone 15 的 Canvas 全都不一样」这种真实世界不存在的分布。

**v3.0 已将 `canvasNoise` / `audioNoise` 默认关闭**；开启时也只按**机型**
播种（`modelSeed`），同机型所有环境共享同一份扰动。

### 二、注入技巧全面换血

| 手法 | 说明 |
|---|---|
| `new Function` + 计算属性名 | `holder[gname] = ({ [gname]() {...} })[gname]` —— 函数名由引擎原生赋予（`get userAgent`），无需 defineProperty 伪造 |
| brand check | 访问器内先调原生 getter，`navigator.language.call({})` 像真机一样抛 TypeError |
| 堆栈清理 | 抛错时用正则删掉注入脚本那一帧，`e.stack` 不留 `user-script` 路径 |
| Symbol 配置总线 | `Symbol.for('hb-fp')` 挂 registry，`Object.keys(window)` 看不到任何痕迹 |
| iframe 递归注入 | 劫持 `contentWindow` / `contentDocument` getter，拿到的每个子 frame 立刻再注一遍 |
| Worker 注入 | `blob:` 源同步 XHR 取出后前置引导代码；同源脚本走 `importScripts` 包装 |
| Storage 预加载 | 按 origin 预置 localStorage / sessionStorage，让环境不像全新空白 |
| ServiceWorker 处理 | `getRegistrations` 返回空，避免暴露跨环境缓存 |
| Storage 配额 | `navigator.storage.estimate()` 返回合理 quota |

实测：属性伪造 17/17 项通过，`toString` 输出 `function get userAgent() { [native code] }`
与真机完全一致。

### 三、正确性修正

- `deviceMemory` 在 iOS WebKit 上**根本不存在**（Safari 从未实现）。
  v2 主动创建这个属性，等于凭空多出真机没有的字段 —— v3 改为不创建。
- 常量（`UA` / `PLATFORM` / `HC` 等）提到外层，否则 iframe 闭包引用会变成 undefined。
- `toStringImpl` 一律返回预设的 native 文本，不回退到原函数（原函数可能是 polyfill，会泄露源码）。

### 四、Octo 做到而我们没做的：TLS MITM

逆向发现它带了 `octo-internal-ca.pem`（OpenSSL 默认参数生成的自签 CA，2033 年到期），
并用 `URLSessionConfiguration.network.proxyConfigurations`（iOS 17+，在 URLSession 上生效），
说明它的代理链路是：**native 层用 URLSession 走代理拉页面 → 自签 CA 解开 TLS 改写 → 喂给 WebView**。

这条路我们可以走，但代价是：需要用户手动安装并信任 CA、会破坏证书固定（pinning）站点、
审核风险高。**暂未实现**，需要时再评估。
