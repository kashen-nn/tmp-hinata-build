import SwiftUI

/// 设置与同步（对标 AdsPower 的团队/同步入口）
struct SettingsView: View {
    @ObservedObject var store: ProfileStore
    @ObservedObject var sync: SyncService
    @Environment(\.dismiss) private var dismiss

    @State private var toast: String? = nil
    @AppStorage("hinata.appearance") private var appearance = "system"
    @State private var proxyLibrary: [SavedProxy] = ProxyLibrary.load()
    @State private var newProxyName = ""
    @State private var newProxyLine = ""

    /// 提示胶囊 2.2 秒后自动消失（此前赋值后从不清除，会一直挂在底部）。
    private func showToast(_ text: String) {
        toast = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if toast == text { toast = nil }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("iCloud 同步", isOn: Binding(
                        get: { sync.isEnabled },
                        set: { sync.setEnabled($0, store: store) }
                    ))
                    .disabled(!sync.cloudAvailable)

                    LabeledContent("状态", value: sync.statusText)

                    if let at = sync.lastSyncAt {
                        LabeledContent("上次同步",
                                       value: at.formatted(date: .abbreviated, time: .shortened))
                    }
                    if let cloudAt = sync.cloudModifiedAt {
                        LabeledContent("云端变更",
                                       value: cloudAt.formatted(date: .abbreviated, time: .shortened))
                    }

                    Button {
                        sync.syncNow(store: store)
                        showToast("已从 iCloud 合并最新配置")
                    } label: {
                        Label("立即同步", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(!sync.isEnabled)
                } header: {
                    Text("多设备同步")
                } footer: {
                    Text("通过 iCloud Drive 同步环境配置（不含 Cookie 与页面数据）。不经过任何第三方服务器。冲突按最近使用时间合并。")
                        .font(.caption2)
                }

                Section {
                    Picker("外观", selection: $appearance) {
                        Text("跟随系统").tag("system")
                        Text("浅色").tag("light")
                        Text("深色").tag("dark")
                    }
                } header: {
                    Text("外观")
                }

                Section {
                    LabeledContent("环境总数", value: "\(store.profiles.count)")
                    LabeledContent("已归档",
                                   value: "\(store.profiles.filter(\.archived).count)")
                    LabeledContent("已配代理",
                                   value: "\(store.profiles.filter { $0.proxyType != .none }.count)")
                    LabeledContent("有出口记录",
                                   value: "\(store.profiles.filter { !$0.lastExitIP.isEmpty }.count)")
                } header: {
                    Text("统计")
                }

                Section {
                    ForEach(proxyLibrary) { sp in
                        HStack {
                            Text(sp.summary)
                            Spacer()
                            Text("\(sp.type.rawValue) · \(sp.host):\(sp.port)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { idx in
                        proxyLibrary.remove(atOffsets: idx)
                        ProxyLibrary.save(proxyLibrary)
                    }
                    TextField("名称（可空）", text: $newProxyName)
                        .autocapitalization(.none)
                    HStack {
                        TextField("粘贴一行代理，如 socks5://账号:密码@主机:端口", text: $newProxyLine)
                            .autocapitalization(.none)
                        Button("添加") {
                            var scratch = BrowserProfile()
                            if scratch.parseProxyLine(newProxyLine),
                               scratch.proxyType != .none {
                                proxyLibrary.append(SavedProxy(
                                    name: newProxyName, type: scratch.proxyType,
                                    host: scratch.proxyHost, port: scratch.proxyPort,
                                    user: scratch.proxyUser, pass: scratch.proxyPass))
                                ProxyLibrary.save(proxyLibrary)
                                newProxyName = ""
                                newProxyLine = ""
                                showToast("已加入代理库")
                            } else {
                                showToast("代理格式没认出来")
                            }
                        }
                    }
                } header: {
                    Text("代理库")
                } footer: {
                    Text("收藏常用代理，编辑环境时在代理区「从代理库选择」一键填入（AdsPower 的代理列表对应物）。")
                        .font(.caption2)
                }

                Section {
                    Button {
                        if let data = store.exportData() {
                            let url = FileManager.default.temporaryDirectory
                                .appendingPathComponent("hinata-profiles-\(Int(Date().timeIntervalSince1970)).json")
                            try? data.write(to: url)
                            let av = UIActivityViewController(
                                activityItems: [url], applicationActivities: nil)
                            // 必须从最上层已呈现的控制器上弹：直接挂在
                            // rootViewController 上会被正在显示的设置页
                            // sheet 拒绝（点了没反应）。scene 也要挑前台的。
                            let scenes = UIApplication.shared.connectedScenes
                                .compactMap { $0 as? UIWindowScene }
                            let scene = scenes.first { $0.activationState == .foregroundActive }
                                ?? scenes.first
                            if let root = scene?.keyWindow?.rootViewController {
                                var top = root
                                while let presented = top.presentedViewController { top = presented }
                                top.present(av, animated: true)
                            }
                        }
                    } label: {
                        Label("导出全部环境（JSON）", systemImage: "square.and.arrow.up")
                    }
                } header: {
                    Text("数据")
                }

                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("能力边界").font(.subheadline.weight(.semibold))
                        Text("""
                        本 App 跑在系统 WebKit 上，能改的是 JS 可见面（navigator / screen / 时区 / WebGL / Canvas / Audio / 字体 / 媒体设备）加原生 UA、独立代理与独立存储。

                        改不了 TLS 指纹与 IMEI/MAC——iOS 上任何浏览器都改不了。遇到做 TLS 校验的平台（部分云防护、支付类）仍可能被识别，建议先用小号验证。
                        """)
                        .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("关于")
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .overlay(alignment: .bottom) {
                if let toast {
                    Text(toast)
                        .font(.footnote).padding(.horizontal, 14).padding(.vertical, 9)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.bottom, 20)
                }
            }
        }
    }
}

extension UIWindowScene {
    var keyWindow: UIWindow? {
        windows.first { $0.isKeyWindow } ?? windows.first
    }
}
