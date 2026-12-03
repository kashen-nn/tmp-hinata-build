import SwiftUI

/// 环境编辑器。比 v1 多：
///  - 指纹检测按钮（在环境内直接跑检测页）
///  - 随机化按钮（一键生成一套自洽的指纹）
///  - 属性硬化开关（默认开）
///  - 标签
struct ProfileEditorView: View {
    @State var profile: BrowserProfile
    var onSave: (BrowserProfile) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var proxyLine = ""
    @State private var proxyTesting = false
    @State private var proxyTestResult: String? = nil
    @State private var tagInput = ""
    @State private var showAdvanced = false

    /// 手动语言列表的文本绑定：逗号分隔 <-> [String]?（空 = 跟随 IP）
    private var manualLanguagesText: Binding<String> {
        Binding(
            get: { (profile.languagesManual ?? []).joined(separator: ", ") },
            set: { v in
                let parts = v.split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                profile.languagesManual = parts.isEmpty ? nil : parts
            })
    }

    private var localeText: Binding<String> {
        Binding(
            get: { profile.locale ?? "" },
            set: { profile.locale = $0.isEmpty ? nil : $0 })
    }

    /// 手动坐标的文本绑定：数字文本 <-> Double?（空/非法 = 不填）
    private var geoLatText: Binding<String> {
        Binding(
            get: { profile.geoLatitude.map { String($0) } ?? "" },
            set: { profile.geoLatitude = Double($0.trimmingCharacters(in: .whitespaces)) })
    }

    private var geoLonText: Binding<String> {
        Binding(
            get: { profile.geoLongitude.map { String($0) } ?? "" },
            set: { profile.geoLongitude = Double($0.trimmingCharacters(in: .whitespaces)) })
    }

    /// 完整语言列表：由系统 Locale 数据库生成全部「语言-地区」组合
    /// （两百余条，含 es-MX 等小众地区），不再用手挑的子集——手挑列表
    /// 曾漏掉 America/Mazatlan 对应的时区与多种语言（Mitchell 2026-12-03）。
    private var languages: [String] {
        var set = Set<String>()
        for id in Locale.availableIdentifiers {
            let parts = id.split(separator: "_")
            guard parts.count == 2 else { continue }
            let lang = parts[0], region = parts[1]
            guard (lang.count == 2 || lang.count == 3), region.count == 2,
                  lang.allSatisfy({ $0.isLetter && $0.isLowercase }),
                  region.allSatisfy({ $0.isLetter && $0.isUppercase }) else { continue }
            set.insert("\(lang)-\(region)")
        }
        var list = set.sorted()
        if !list.contains(profile.language) { list.insert(profile.language, at: 0) }
        return list
    }

    private func languageLabel(_ code: String) -> String {
        let name = Locale(identifier: "zh-Hans")
            .localizedString(forIdentifier: code.replacingOccurrences(of: "-", with: "_")) ?? ""
        return name.isEmpty ? code : "\(name)（\(code)）"
    }

    /// 完整时区列表：系统 IANA 数据库全部标识符（四百余条）。
    private var timezones: [String] {
        var list = TimeZone.knownTimeZoneIdentifiers.sorted()
        if !list.contains(profile.timezoneID) { list.insert(profile.timezoneID, at: 0) }
        return list
    }

    private var cameraURLText: Binding<String> {
        Binding(
            get: { profile.cameraVideoURL ?? "" },
            set: { profile.cameraVideoURL = $0.isEmpty ? nil : $0 })
    }

    /// 额外启动标签页的文本绑定：一行一个网址 <-> [String]
    private var startURLsText: Binding<String> {
        Binding(
            get: { profile.extraStartURLs.joined(separator: "\n") },
            set: { v in
                profile.extraStartURLs = v.split(separator: "\n")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
            })
    }

    var body: some View {
        // 必须自己包 NavigationStack：本视图是从 sheet 弹出的，
        // 外层没有导航栏时 .toolbar 的「取消/保存」根本不会渲染，
        // 之前用户新建环境时找不到保存按钮就是这个原因。
        NavigationStack {
        Form {
            Section("基本") {
                TextField("环境名称", text: $profile.name)
                TextField("分组", text: $profile.group)
                TextField("启动页", text: $profile.startURL)
                    .keyboardType(.URL)
                    .autocapitalization(.none)
                TextField("备注", text: $profile.notes, axis: .vertical)
                    .lineLimit(2...4)
            }

            Section {
                Picker("机型", selection: $profile.presetID) {
                    ForEach(DevicePreset.all) { p in
                        Text(p.name).tag(p.id)
                    }
                }
                .onChange(of: profile.presetID) { _, newID in
                    profile.applyPreset(DevicePreset.named(newID))
                }
                TextField("User-Agent", text: $profile.userAgent, axis: .vertical)
                    .font(.caption.monospaced())
                    .lineLimit(2...4)
                Button {
                    randomize()
                } label: {
                    Label("随机生成一套自洽指纹", systemImage: "dice")
                }
            } header: {
                Text("机型与 UA")
            } footer: {
                Text("所有预设统一 iOS 18 / Safari 18 的 UA。UA 里的系统版本必须与真实 WebKit 引擎一致——写 iOS 16 而引擎是 18 本身就是破绽。")
                    .font(.caption2)
            }

            Section {
                Picker("语言", selection: $profile.language) {
                    ForEach(languages, id: \.self) { Text(languageLabel($0)).tag($0) }
                }
                Picker("时区", selection: $profile.timezoneID) {
                    ForEach(timezones, id: \.self) { Text($0).tag($0) }
                }
                Toggle("语言跟随出口 IP", isOn: $profile.langAuto)
                Toggle("时区跟随出口 IP", isOn: $profile.tzAuto)
                Toggle("请勿跟踪（DNT）", isOn: $profile.doNotTrack)
                TextField("摄像头视频源 URL（留空=真实摄像头）", text: cameraURLText)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                if profile.lastDetectedLanguage != nil || profile.lastDetectedTimezone != nil {
                    Text("检测值（出口）：\(profile.lastDetectedLanguage ?? "—") · \(profile.lastDetectedTimezone ?? "—") · \(profile.lastDetectedCity ?? "") \(profile.lastDetectedCountry ?? "")")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                TextField("手动语言列表（逗号分隔，留空=跟随 IP）", text: manualLanguagesText)
                    .autocorrectionDisabled()
                TextField("地区 locale（可留空）", text: localeText)
                    .autocorrectionDisabled()
                TextField("纬度（留空=用出口定位）", text: geoLatText)
                    .autocorrectionDisabled()
                    .keyboardType(.numbersAndPunctuation)
                TextField("经度（留空=用出口定位）", text: geoLonText)
                    .autocorrectionDisabled()
                    .keyboardType(.numbersAndPunctuation)
                Picker("定位模式", selection: $profile.geoMode) {
                    Text("跟随出口").tag("follow")
                    Text("手动坐标").tag("manual")
                    Text("关闭定位").tag("off")
                }
                if let la = profile.lastDetectedLatitude, let lo = profile.lastDetectedLongitude {
                    Text("检测坐标（出口）：\(String(format: "%.5f", la)), \(String(format: "%.5f", lo))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("语言 / 时区")
            } footer: {
                Text("默认跟随出口 IP 自动对齐（AdsPower 的 detected 规则）；关掉「跟随出口 IP」开关后，以这里手动设的为准（manual）。定位模式：跟随出口 = 手动坐标优先、否则用出口定位；手动坐标 = 只用上面填的坐标；关闭定位 = 网站请求定位一律拒绝。")
                    .font(.caption2)
            }

            Section {
                Toggle("每次打开自动换指纹", isOn: $profile.autoRotateFingerprint)
                Toggle("Canvas 噪声", isOn: $profile.canvasNoise)
                Toggle("音频噪声", isOn: $profile.audioNoise)
                Toggle("语音伪装", isOn: $profile.speechEnabled)
                Toggle("媒体设备伪装", isOn: $profile.mediaDevicesSpoof)
                Toggle("WebGL 伪装", isOn: $profile.webGLSpoof)
                Toggle("自动分辨率（用真机屏幕）", isOn: $profile.screenAuto)
                Toggle("硬化属性描述符", isOn: $profile.hardenDescriptors)
                Picker("WebRTC", selection: $profile.webrtcMode) {
                    Text("按 IP 替换").tag("altered")
                    Text("彻底禁用").tag("disabled")
                    Text("不处理").tag("real")
                }
            } header: {
                Text("指纹")
            } footer: {
                Text("硬化描述符：让被覆写的属性在 Object.getOwnPropertyDescriptor 与 Function.prototype.toString 下与原生一致，降低被识别概率。WebRTC「按 IP 替换」保持功能可用但地址全部改写为出口 IP，拿不到出口时自动降级为禁用。")
                    .font(.caption2)
            }

            if !profile.consistencyIssues.isEmpty {
                Section("自洽性检查") {
                    ForEach(profile.consistencyIssues, id: \.self) { issue in
                        Label(issue, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }

            Section {
                if !ProxyLibrary.load().isEmpty {
                    Menu("从代理库选择") {
                        ForEach(ProxyLibrary.load()) { sp in
                            Button(sp.summary) {
                                profile.proxyType = sp.type
                                profile.proxyHost = sp.host
                                profile.proxyPort = sp.port
                                profile.proxyUser = sp.user
                                profile.proxyPass = sp.pass
                            }
                        }
                    }
                }
                Picker("类型", selection: $profile.proxyType) {
                    ForEach(ProxyType.allCases) { Text($0.rawValue).tag($0) }
                }
                if profile.proxyType != .none {
                    TextField("主机", text: $profile.proxyHost)
                        .autocapitalization(.none)
                    TextField("端口", value: $profile.proxyPort, format: .number)
                        .keyboardType(.numberPad)
                    TextField("账号（可空）", text: $profile.proxyUser)
                        .autocapitalization(.none)
                    SecureField("密码（可空）", text: $profile.proxyPass)
                }
                HStack {
                    TextField("粘贴一行代理快速填入", text: $proxyLine)
                        .autocapitalization(.none)
                    Button("填入") {
                        if profile.parseProxyLine(proxyLine) {
                            proxyLine = ""
                            proxyTestResult = nil
                        } else {
                            // 此前失败时什么都不发生，用户分不清是没点上还是格式错
                            proxyTestResult = "没识别出来：检查一下代理行的格式再试"
                        }
                    }
                    .disabled(proxyLine.isEmpty)
                }
                if profile.proxyType != .none {
                    Button {
                        proxyTesting = true
                        proxyTestResult = nil
                        let p = profile
                        Task {
                            proxyTestResult = await GeoService.testProxy(
                                type: p.proxyType, host: p.proxyHost, port: p.proxyPort,
                                user: p.proxyUser, pass: p.proxyPass)
                            proxyTesting = false
                        }
                    } label: {
                        HStack {
                            Text("测试代理")
                            if proxyTesting { ProgressView() }
                        }
                    }
                    .disabled(proxyTesting || profile.proxyHost.isEmpty)
                    if let proxyTestResult {
                        Text(proxyTestResult)
                            .font(.caption)
                            .foregroundStyle(proxyTestResult.hasPrefix("通") ? .green : .red)
                    }
                }
            } header: {
                Text("代理")
            } footer: {
                Text("支持 socks5://账号:密码@主机:端口、http://主机:端口、主机:端口、主机:端口:账号:密码。代理失效时页面直接打不开，不会偷偷直连。")
                    .font(.caption2)
            }

            Section {
                Text("Cookies（JSON 数组）")
                TextEditor(text: $profile.cookiesText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 90)
                    .autocorrectionDisabled()
                TextField("额外启动标签页（一行一个网址）", text: startURLsText, axis: .vertical)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
            } header: {
                Text("环境数据")
            } footer: {
                Text("Cookies 粘贴 Cookie-Editor 导出的 JSON 数组，打开环境时注入该环境。额外启动标签页只在该环境没有保存的标签时生效。")
                    .font(.caption2)
            }

            Section("标签") {
                ForEach(profile.tags, id: \.self) { tag in
                    Text(tag)
                }
                .onDelete { idx in
                    profile.tags.remove(atOffsets: idx)
                }
                HStack {
                    TextField("添加标签", text: $tagInput)
                    Button("添加") {
                        let t = tagInput.trimmingCharacters(in: .whitespaces)
                        if !t.isEmpty && !profile.tags.contains(t) {
                            profile.tags.append(t)
                        }
                        tagInput = ""
                    }
                    .disabled(tagInput.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }

            Section {
                if !profile.lastExitIP.isEmpty {
                    LabeledContent("上次出口", value: profile.exitSummary)
                }
                Toggle("收藏", isOn: $profile.isFavorite)
                Toggle("归档", isOn: $profile.archived)
            } header: {
                Text("状态")
            }
        }
        .navigationTitle(profile.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    onSave(profile)
                    dismiss()
                }
                .fontWeight(.semibold)
            }
        }
        }
    }

    /// 一键生成一套自洽指纹：
    /// 机型随机、语言与时区配对、屏幕参数跟随机型。
    private func randomize() {
        let preset = DevicePreset.all.randomElement()!
        profile.applyPreset(preset)
        let pairs: [(String, String)] = [
            ("ja-JP", "Asia/Tokyo"), ("en-US", "America/New_York"),
            ("en-GB", "Europe/London"), ("ko-KR", "Asia/Seoul"),
            ("de-DE", "Europe/Berlin"), ("fr-FR", "Europe/Paris"),
            ("es-ES", "Europe/Madrid"), ("th-TH", "Asia/Bangkok"),
            ("vi-VN", "Asia/Ho_Chi_Minh"), ("id-ID", "Asia/Jakarta")
        ]
        let pick = pairs.randomElement()!
        profile.language = pick.0
        profile.timezoneID = pick.1
    }
}
