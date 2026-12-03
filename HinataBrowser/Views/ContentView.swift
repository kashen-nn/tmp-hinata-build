import SwiftUI
import UniformTypeIdentifiers

/// 主界面：环境列表（对标 AdsPower 的控制台）
struct ContentView: View {
    @StateObject private var store = ProfileStore()
    @StateObject private var sync = SyncService.shared
    @StateObject private var automation = AutomationRouter.shared
    @EnvironmentObject private var appRouter: AppRouter
    @Environment(\.colorScheme) private var colorScheme

    @State private var search = ""
    @State private var selectedIDs: Set<UUID> = []
    @State private var editMode: EditMode = .inactive
    @State private var editing: BrowserProfile? = nil
    @State private var creating = false
    @State private var showImporter = false
    @State private var showSettings = false
    @State private var showBatch = false
    @State private var toast: String? = nil
    @State private var filter: ListFilter = .active

    enum ListFilter: String, CaseIterable, Identifiable {
        case active = "在用"
        case favorite = "收藏"
        case archived = "归档"
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                // 每个弹出层挂在各自的锚点视图上：多个 sheet/cover/fileImporter
                // 叠在同一个视图上时，SwiftUI 会静默吞掉其中几个（点新建没
                // 反应的根源）。一锚一层，互不干扰。
                Color.clear.frame(width: 0, height: 0)
                    .sheet(isPresented: $creating) {
                        ProfileEditorView(profile: BrowserProfile()) { store.add($0) }
                            .tint(AdsTheme.brand)
                    }
                Color.clear.frame(width: 0, height: 0)
                    .sheet(item: $editing) { p in
                        ProfileEditorView(profile: p) { store.update($0) }
                            .tint(AdsTheme.brand)
                    }
                Color.clear.frame(width: 0, height: 0)
                    .sheet(isPresented: $showSettings) {
                        SettingsView(store: store, sync: sync)
                            .tint(AdsTheme.brand)
                    }
                Color.clear.frame(width: 0, height: 0)
                    .sheet(isPresented: $showBatch) {
                        BatchPlansView(store: store)
                            .tint(AdsTheme.brand)
                    }
                Color.clear.frame(width: 0, height: 0)
                    .fullScreenCover(item: $appRouter.openedProfile) { p in
                        BrowserView(profile: p,
                                    onClose: { appRouter.openedProfile = nil },
                                    onResolved: { effective, geo in
                                        if let geo { store.applyExitInfo(geo, to: p.id) }
                                        store.touch(effective)
                                    })
                    }
                Color.clear.frame(width: 0, height: 0)
                    .fileImporter(isPresented: $showImporter,
                                  allowedContentTypes: [.json],
                                  allowsMultipleSelection: false) { result in
                        handleImport(result)
                    }
                // AdsPower 式氛围底色：浅蓝白渐变，卡片是实面白卡
                AdsTheme.ambientBackground(colorScheme)
                    .ignoresSafeArea()

                listBody

                if let toast {
                    Text(toast)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(AdsTheme.navy, in: Capsule())
                        .shadow(color: Color.black.opacity(0.18), radius: 10, y: 3)
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle("环境")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 8) {
                        AdsPowerMark(size: 24)
                        Text("环境")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(colorScheme == .dark ? Color.primary : AdsTheme.navy)
                    }
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "搜索名称 / 分组 / 标签")
            .environment(\.editMode, $editMode)
            .toolbar { toolbarContent }
            .safeAreaInset(edge: .top) {
                // AdsPower 式筛选 chips（取代系统分段控件）
                HStack(spacing: 8) {
                    ForEach(ListFilter.allCases) { f in
                        FilterChip(title: f.rawValue, isSelected: filter == f) {
                            filter = f
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
            }
            .onChange(of: automation.pendingOpen) { _, req in
                guard let req else { return }
                consume(req)
            }
            .onChange(of: appRouter.openedProfile) { _, p in
                // 批量打开：当前环境关掉后，自动接着开队列里的下一个，
                // 不再只开第一个、其余静默丢失。
                if p == nil, let next = automation.popNext() {
                    consume(next)
                }
            }
        }
    }

    // MARK: - 列表

    @ViewBuilder
    private var listBody: some View {
        let items = filteredProfiles
        if items.isEmpty {
            emptyState
        } else {
            // 不用 List(selection:)：选择态绑定 + 滑动删除同在时，
            // 删行会触发 SwiftUI 内部选择追踪崩溃。批量选择改成
            // 编辑模式下点行切换（见 profileRow）。
            List {
                ForEach(groups(of: items), id: \.self) { group in
                    Section(group) {
                        ForEach(items.filter { ($0.group.isEmpty ? "默认" : $0.group) == group }) { p in
                            profileRow(p)
                                .listRowBackground(AdsTheme.card)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
    }

    /// 删行时同步改数据会和滑动动画/列表内部状态打架导致闪退：
    /// 所有删除都延迟到动画结束后再真正执行。
    private func requestDelete(_ p: BrowserProfile) {
        selectedIDs.remove(p.id)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            store.delete(p)
        }
    }

    private func requestDeleteAll(_ ids: Set<UUID>) {
        selectedIDs.removeAll()
        editMode = .inactive
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            store.deleteAll(ids)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.crop.rectangle.stack")
                .font(.system(size: 54)).foregroundStyle(.secondary)
            Text(store.profiles.isEmpty ? "还没有环境" : "没有符合筛选的环境")
                .font(.headline)
            Text(store.profiles.isEmpty
                 ? "每个环境 = 独立指纹 + 独立代理 + 独立 Cookie。\n点右上角 + 新建。"
                 : "换个筛选条件或清空搜索试试。")
                .font(.subheadline).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if store.profiles.isEmpty {
                Button("新建第一个环境") { creating = true }
                    .buttonStyle(AdsPrimaryButtonStyle())
                    .frame(maxWidth: 260)
            }
        }
        .padding()
        .frame(maxHeight: .infinity)
    }

    private func profileRow(_ p: BrowserProfile) -> some View {
        Button {
            if editMode == .active {
                if selectedIDs.contains(p.id) { selectedIDs.remove(p.id) } else { selectedIDs.insert(p.id) }
            } else {
                appRouter.open(p)
            }
        } label: {
            HStack(spacing: 12) {
                if editMode == .active {
                    Image(systemName: selectedIDs.contains(p.id) ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(selectedIDs.contains(p.id) ? AdsTheme.brand : Color.secondary)
                }
                // AdsPower 卡片头像：每环境一个固定强调色
                ProfileAvatar(profile: p)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(p.name).font(.headline).foregroundStyle(.primary)
                        if p.isFavorite {
                            Image(systemName: "star.fill")
                                .font(.caption2).foregroundStyle(.orange)
                        }
                    }
                    Text(subtitle(p))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if !p.exitSummary.isEmpty {
                        Text(p.exitSummary)
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                if editMode == .inactive {
                    // 右侧盾牌徽章：出口已知 = 绿色盾勾（AdsPower 卡片的标志元素）
                    Image(systemName: p.lastExitIP.isEmpty ? "shield" : "shield.checkered")
                        .font(.body)
                        .foregroundStyle(p.lastExitIP.isEmpty ? Color.secondary.opacity(0.5) : Color.green)
                    Image(systemName: "chevron.right")
                        .font(.caption).foregroundStyle(.tertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) { requestDelete(p) } label: {
                Label("删除", systemImage: "trash")
            }
            Button { editing = p } label: {
                Label("编辑", systemImage: "pencil")
            }.tint(.blue)
            Button { _ = store.duplicate(p) } label: {
                Label("复制", systemImage: "doc.on.doc")
            }.tint(.indigo)
        }
        .swipeActions(edge: .leading) {
            Button {
                var copy = p; copy.isFavorite.toggle()
                store.update(copy)
            } label: {
                Label(p.isFavorite ? "取消收藏" : "收藏",
                      systemImage: p.isFavorite ? "star.slash" : "star")
            }.tint(.orange)
        }
        .contextMenu {
            Button { appRouter.open(p) } label: { Label("打开", systemImage: "play.fill") }
            Button { editing = p } label: { Label("编辑", systemImage: "pencil") }
            Button { _ = store.duplicate(p) } label: {
                Label("复制环境（新指纹空间）", systemImage: "doc.on.doc")
            }
            Divider()
            Button {
                var copy = p; copy.isFavorite.toggle(); store.update(copy)
            } label: {
                Label(p.isFavorite ? "取消收藏" : "收藏", systemImage: "star")
            }
            Button {
                var copy = p; copy.archived.toggle(); store.update(copy)
            } label: {
                Label(p.archived ? "取消归档" : "归档", systemImage: "archivebox")
            }
            Divider()
            Button(role: .destructive) { requestDelete(p) } label: {
                Label("删除（含数据）", systemImage: "trash")
            }
        }
    }

    private func subtitle(_ p: BrowserProfile) -> String {
        let preset = DevicePreset.named(p.presetID).name
        return "\(preset) · \(p.language) · \(p.proxySummary)"
    }

    // MARK: - 工具栏

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if editMode == .active {
                Button("完成") { editMode = .inactive; selectedIDs.removeAll() }
            } else {
                Menu {
                    Button { showSettings = true } label: {
                        Label("设置与同步", systemImage: "gearshape")
                    }
                    Button { showBatch = true } label: {
                        Label("批量任务", systemImage: "square.stack.3d.up")
                    }
                    Divider()
                    Button { showImporter = true } label: {
                        Label("导入（含 AdsPower 格式）", systemImage: "square.and.arrow.down")
                    }
                    if let data = store.exportData() {
                        ShareLink(item: ExportFile(data: data),
                                  preview: SharePreview("profiles.json")) {
                            Label("导出全部环境", systemImage: "square.and.arrow.up")
                        }
                    }
                    Divider()
                    Button {
                        editMode = editMode == .active ? .inactive : .active
                    } label: {
                        Label("批量选择", systemImage: "checkmark.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button { creating = true } label: {
                Image(systemName: "plus")
            }
        }
        if editMode == .active && !selectedIDs.isEmpty {
            ToolbarItem(placement: .bottomBar) {
                HStack {
                    Button(role: .destructive) {
                        requestDeleteAll(selectedIDs)
                    } label: {
                        Label("删除 \(selectedIDs.count)", systemImage: "trash")
                    }
                    Spacer()
                    Button {
                        store.setArchived(selectedIDs, archived: true)
                        selectedIDs.removeAll()
                        editMode = .inactive
                    } label: {
                        Label("归档", systemImage: "archivebox")
                    }
                    Spacer()
                    Menu {
                        Button("移到默认分组") { move(group: "默认") }
                        Button("移到 小号A") { move(group: "小号A") }
                        Button("移到 小号B") { move(group: "小号B") }
                    } label: {
                        Label("分组", systemImage: "folder")
                    }
                }
            }
        }
    }

    private func move(group: String) {
        store.moveToGroup(selectedIDs, group: group)
        selectedIDs.removeAll()
        editMode = .inactive
    }

    // MARK: - 数据

    private var filteredProfiles: [BrowserProfile] {
        var items = store.profiles
        switch filter {
        case .active: items = items.filter { !$0.archived }
        case .favorite: items = items.filter { $0.isFavorite && !$0.archived }
        case .archived: items = items.filter { $0.archived }
        }
        if !search.isEmpty {
            items = items.filter {
                $0.name.localizedCaseInsensitiveContains(search) ||
                $0.group.localizedCaseInsensitiveContains(search) ||
                $0.notes.localizedCaseInsensitiveContains(search) ||
                $0.tags.contains { t in t.localizedCaseInsensitiveContains(search) }
            }
        }
        return items
    }

    private func groups(of items: [BrowserProfile]) -> [String] {
        Array(Set(items.map { $0.group.isEmpty ? "默认" : $0.group })).sorted()
    }

    // MARK: - 导入

    private func handleImport(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            showToast("读取文件失败")
            return
        }
        let r = store.importData(data)
        if r.count > 0 {
            showToast("已从 \(r.source) 导入 \(r.count) 个环境")
        } else {
            showToast("导入失败：无法识别文件格式")
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation { toast = nil }
        }
    }

    // MARK: - 自动化唤醒

    private func consume(_ req: AutomationRouter.PendingOpen) {
        automation.pendingOpen = nil
        let target: BrowserProfile?
        if let id = req.profileID, let uuid = UUID(uuidString: id) {
            target = store.profiles.first { $0.id == uuid }
        } else if let name = req.profileName, !name.isEmpty {
            target = store.profiles.first { $0.name == name }
                ?? store.profiles.first { $0.name.localizedCaseInsensitiveContains(name) }
        } else {
            target = nil
        }
        guard var p = target else {
            showToast("找不到该环境")
            return
        }
        if let url = req.url, !url.isEmpty { p.startURL = url }
        appRouter.open(p)
    }
}

/// 跨视图打开环境的协调器
@MainActor
final class AppRouter: ObservableObject {
    @Published var openedProfile: BrowserProfile? = nil
    func open(_ p: BrowserProfile) { openedProfile = p }
}

/// 导出用的 Transferable 包装
struct ExportFile: Transferable {
    let data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { $0.data }
    }
}
