import SwiftUI

/// 批量任务：把一串「环境 + 网址」编成方案，一键跑。
/// 这是 iOS 上最接近 Octo 批量操作的形态（无 Local API 的替代）。
struct BatchPlansView: View {
    @ObservedObject var store: ProfileStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var router = AutomationRouter.shared

    @State private var editingPlan: AutomationRouter.BatchPlan? = nil
    @State private var showEditor = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(router.plans) { plan in
                        Button {
                            editingPlan = plan
                            showEditor = true
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(plan.name).font(.headline).foregroundStyle(.primary)
                                Text("\(plan.steps.count) 个步骤")
                                    .font(.caption).foregroundStyle(.secondary)
                                ForEach(plan.steps.prefix(3)) { step in
                                    Text("· \(step.profileName.isEmpty ? "（任一环境）" : step.profileName) → \(step.url)")
                                        .font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                                }
                            }
                        }
                    }
                    .onDelete { idx in
                        router.plans.remove(atOffsets: idx)
                    }
                } header: {
                    Text("我的方案")
                }

                Section {
                    ForEach(AutomationRouter.templatePlans) { tpl in
                        Button {
                            var copy = tpl
                            copy.id = UUID()
                            copy.name = tpl.name + " 副本"
                            router.plans.append(copy)
                        } label: {
                            Label(tpl.name, systemImage: "doc.badge.plus")
                        }
                    }
                } header: {
                    Text("模板")
                } footer: {
                    Text("开号前体检：先查出 IP、再看指纹评分、最后确认 WebRTC 没泄漏。养号固定动作建议编成方案，减少手滑。")
                        .font(.caption2)
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("在快捷指令里使用").font(.subheadline.weight(.semibold))
                        Text("打开「快捷指令」App → 新建 → 搜索本 App，可用动作：")
                            .font(.caption).foregroundStyle(.secondary)
                        ForEach(["打开指纹浏览器环境", "检查环境出口 IP", "批量打开环境"], id: \.self) { a in
                            Text("· \(a)").font(.caption).foregroundStyle(.secondary)
                        }
                        Text("也可以用 URL Scheme 从别的 App 唤起：")
                            .font(.caption).foregroundStyle(.secondary)
                            .padding(.top, 4)
                        Text("hinatabrowser://open?profile=环境名&url=https://ip.sb")
                            .font(.caption2.monospaced())
                            .textSelection(.enabled)
                            .padding(8)
                            .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("自动化")
                }
            }
            .navigationTitle("批量任务")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        editingPlan = AutomationRouter.BatchPlan()
                        showEditor = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(item: $editingPlan) { plan in
                BatchPlanEditor(plan: plan, profiles: store.profiles) { saved in
                    if let idx = router.plans.firstIndex(where: { $0.id == saved.id }) {
                        router.plans[idx] = saved
                    } else {
                        router.plans.append(saved)
                    }
                }
            }
        }
    }
}

struct BatchPlanEditor: View {
    @State var plan: AutomationRouter.BatchPlan
    let profiles: [BrowserProfile]
    var onSave: (AutomationRouter.BatchPlan) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("方案名") {
                    TextField("名称", text: $plan.name)
                }
                Section {
                    ForEach($plan.steps) { $step in
                        VStack(alignment: .leading, spacing: 6) {
                            Picker("环境", selection: $step.profileName) {
                                Text("（任一环境）").tag("")
                                ForEach(profiles) { p in
                                    Text(p.name).tag(p.name)
                                }
                            }
                            TextField("网址", text: $step.url)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .font(.caption.monospaced())
                            TextField("备注", text: $step.note)
                                .font(.caption)
                        }
                        .padding(.vertical, 2)
                    }
                    .onDelete { plan.steps.remove(atOffsets: $0) }
                    .onMove { plan.steps.move(fromOffsets: $0, toOffset: $1) }

                    Button {
                        plan.steps.append(AutomationRouter.BatchStep())
                    } label: {
                        Label("添加步骤", systemImage: "plus.circle")
                    }
                } header: {
                    Text("步骤（按顺序执行）")
                }
            }
            .navigationTitle(plan.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(plan)
                        dismiss()
                    }.fontWeight(.semibold)
                }
            }
        }
    }
}
