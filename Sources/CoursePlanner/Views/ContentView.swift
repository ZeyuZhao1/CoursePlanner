import SwiftUI

struct ContentView: View {
    @Bindable var store: Planner
    @State private var showClear = false
    var body: some View {
        NavigationSplitView {
            SidebarView(store: store, showClear: $showClear)
                .navigationSplitViewColumnWidth(min: 235, ideal: 270, max: 370)
        } detail: {
            TimetableView(store: store)
                .navigationTitle("我的课表")
                .navigationSubtitle("本地课程库 · \(store.db.codes.count) 门课程")
                .toolbar { actions }
        }
        .frame(minWidth: 980, minHeight: 630)
        .sheet(item: $store.panel) { panel in
            switch panel {
            case .add: CatalogSheet(store: store)
            case .edit(let code):
                if let g = store.groups.first(where: { $0.code == code }) {
                    EditSheet(store: store, group: g)
                }
            case .rules: RulesSheet(store: store)
            case .saved: FavoritesSheet(store: store)
            case .compare: CompareSheet(store: store)
            case .review: ReviewSheet(store: store)
            }
        }
        .confirmationDialog("清空课程清单？", isPresented: $showClear) {
            Button("清空课程", role: .destructive) {
                var c = store.config
                c.groups = []
                store.apply(c)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("保留排课规则和收藏的方案。")
        }
        .alert(
            "排课助手",
            isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })
        ) {
            Button("好") { store.message = nil }
        } message: {
            Text(store.message ?? "")
        }
    }

    @ToolbarContentBuilder private var actions: some ToolbarContent {
        ToolbarItem(placement: .automatic) {
            Picker("查看方式", selection: $store.mode) {
                Label("周课表", systemImage: "calendar").tag(0)
                Label("班级明细", systemImage: "list.bullet").tag(1)
            }.pickerStyle(.segmented).labelsHidden().help("周课表或班级明细")
        }
        ToolbarSpacer(.fixed)
        ToolbarItemGroup {
            Button {
                store.panel = .saved
            } label: {
                Label("收藏夹", systemImage: "heart.text.square")
            }
            .help("打开收藏夹")
            Menu("导出", systemImage: "square.and.arrow.up") {
                Button("导出课表图片…", systemImage: "photo") { store.export(.png) }.disabled(
                    (store.plan?.count ?? 0) == 0)
                Button("导出课程明细…", systemImage: "tablecells") { store.export(.csv) }.disabled(
                    (store.plan?.count ?? 0) == 0)
                Divider()
                Button("备份设置与收藏…", systemImage: "externaldrive") { store.export(.backup) }
                Button("导入备份…", systemImage: "square.and.arrow.down") { store.importFile() }
            }.help("导出图片、CSV 或备份")
        }
    }
}

struct SidebarView: View {
    let store: Planner
    @Binding var showClear: Bool
    @State private var hovered: String?
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("我的课程").font(.title3.bold())
                Text("\(store.groups.count)").font(.headline).foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Button("撤销上次修改", systemImage: "arrow.uturn.backward") { store.undo() }.disabled(
                        store.history.isEmpty)
                    Divider()
                    Button("清空课程…", role: .destructive) { showClear = true }.disabled(store.groups.isEmpty)
                } label: {
                    Label("管理课程", systemImage: "ellipsis.circle")
                }.labelStyle(.iconOnly).menuIndicator(.hidden).menuStyle(.borderlessButton).fixedSize()
                Button {
                    store.panel = .add
                } label: {
                    Label("添加课程", systemImage: "plus")
                }.labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).help("添加课程  ⌘N")
            }.padding(.horizontal, 17).padding(.top, 10).padding(.bottom, 12)
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(Array(store.groups.enumerated()), id: \.element.code) { i, g in courseRow(i, g) }
                }.padding(.horizontal, 8)
            }
            Divider().padding(.horizontal, 12)
            Button {
                store.panel = .rules
            } label: {
                HStack(spacing: 11) {
                    Image(systemName: "slider.horizontal.3").font(.title3).frame(width: 30)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("排课规则").font(.headline)
                        let rules = store.config.rules
                        Text(rules.weekly.active ? rules.weekly.summary : "全局禁排 \(rules.blocked.count) 节")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                }.padding(.vertical, 11).padding(.horizontal, 11).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.horizontal, 9).padding(.vertical, 6)
                .help("每周上限、时间偏好、选班权重和全局禁排  ⌘,")
            if store.saveFailed {
                Label("未能保存，请导出备份", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    .padding(
                        .bottom, 9)
            }
        }
    }
    private func courseRow(_ i: Int, _ g: Group) -> some View {
        let course = store.db.course(g.code)
        let chosen = store.selected(i)
        let details = subtitle(g, chosen)
        return Button {
            store.panel = .edit(g.code)
        } label: {
            HStack(spacing: 10) {
                CourseIcon(name: course.name, index: i, size: 31)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Text(course.name).fontWeight(.medium).lineLimit(1)
                        Spacer(minLength: 1)
                        if g.lock != nil { Image(systemName: "lock.fill").font(.caption2) }
                        Text(priorityNames[g.priority]).font(.caption)
                            .foregroundStyle(g.priority == 0 ? Color.accentColor : .secondary)
                    }
                    HStack(spacing: 5) {
                        if g.localWeights != nil {
                            Image(systemName: "slider.horizontal.3").foregroundStyle(Color.accentColor)
                                .help("已单独设置权重")
                        }
                        if g.forbidden != nil { Image(systemName: "calendar.badge.minus").help("已设置本课禁排") }
                        Text(details).lineLimit(1)
                    }.font(.caption).foregroundStyle(
                        chosen == nil && !store.busy ? Color.orange : Color.secondary)
                }
            }.padding(.horizontal, 10).padding(.vertical, 9)
                .background(
                    Color.primary.opacity(hovered == g.code ? 0.065 : 0), in: .rect(cornerRadius: 9)
                )
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { on in
            if on { hovered = g.code } else if hovered == g.code { hovered = nil }
        }.help(course.name + " · " + details + "\n编辑顺位、权重、替代课程和禁排时段")
    }
    private func subtitle(_ g: Group, _ chosen: Offering?) -> String {
        guard let chosen else { return store.busy ? g.code : g.code + " · 未排入" }
        let label = g.lock != nil ? "锁定 · " : (g.code != chosen.code ? "替代 · " : "")
        if let sport = chosen.sport, let r = g.prefs.sports[sport], r > 0 {
            return label + rankName(r) + " · " + chosen.shortTitle
        }
        let ranks = g.prefs.rank(chosen)
        if ranks.section > 0 { return label + rankName(ranks.section) + " · " + chosen.shortTitle }
        if ranks.teacher > 0 { return label + rankName(ranks.teacher) + " · " + chosen.teachers }
        return label + chosen.code + " · " + chosen.shortTitle
    }
}
