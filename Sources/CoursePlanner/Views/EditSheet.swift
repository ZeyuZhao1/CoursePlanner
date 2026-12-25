import SwiftUI

enum EditTab: String, Identifiable, CaseIterable {
    case sport = "体育项目"
    case teacher = "老师"
    case section = "教学班"
    case alternative = "替代课程"
    case blocked = "本课禁排"
    var id: Self { self }
    var kind: ChoiceKind? {
        switch self {
        case .teacher: .teacher
        case .section: .section
        case .sport: .sport
        case .alternative: .course
        case .blocked: nil
        }
    }
}

struct EditSheet: View {
    let store: Planner
    @State var group: Group
    @State private var tab: EditTab
    @State private var text = ""
    @State private var confirmMerge = false
    @State private var toLock: Offering?
    @Environment(\.dismiss) private var dismiss
    private var db: Catalog { store.db }
    private var options: [Offering] { db.all(group) }
    private var chosen: Offering? {
        store.groups.firstIndex { $0.code == group.code }.flatMap { store.selected($0) }
    }
    init(store: Planner, group original: Group) {
        self.store = store
        var g = original
        for id in g.omit { g.prefs.classes[id] = -1 }
        g.omit = []
        _group = State(initialValue: g)
        let sports = store.db.all(g).contains { $0.sport != nil }
        _tab = State(initialValue: sports ? .sport : (g.prefs.classes.isEmpty && g.lock == nil ? .teacher : .section))
    }
    var body: some View {
        let course = db.course(group.code)
        let hasSports = options.contains { $0.sport != nil }
        VStack(spacing: 12) {
            HStack(spacing: 22) {
                SheetTitle(
                    title: course.name, subtitle: "\(course.code) · \(numberText(course.credits)) 学分 · \(course.dept)")
                Picker("课程优先级", selection: $group.priority) {
                    ForEach(0..<4, id: \.self) { Text(priorityNames[$0]).tag($0) }
                }.pickerStyle(.segmented).frame(width: 280).labelsHidden().help("必选优先于优先、普通和备选")
            }
            currentChoice
            Picker("设置类型", selection: $tab) {
                ForEach(EditTab.allCases.filter { $0 != .sport || hasSports }) { t in
                    Text(t.rawValue).tag(t)
                }
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: .infinity)
            if let kind = tab.kind, kind != .course || !group.alt.isEmpty {
                CourseWeight(group: $group, kind: kind, rules: store.config.rules).id(kind)
            }
            if tab == .blocked {
                CourseBlocks(group: $group, store: store)
            } else if tab == .alternative {
                AlternativesView(store: store, group: $group, text: $text)
            } else {
                HStack {
                    SearchField(prompt: tab == .sport ? "搜索体育项目、老师或教学班" : "搜索老师或教学班", text: $text)
                    if tab == .sport {
                        Toggle("只接受已排序的项目", isOn: $group.prefs.onlySports)
                            .help("勾选后，未设优先级的体育项目不会排入")
                    } else {
                        Button("清除顺位") { reset() }.buttonStyle(.link)
                            .disabled(tab == .section ? group.prefs.classes.isEmpty : group.prefs.teachers.isEmpty)
                    }
                }
                if tab == .section {
                    SectionPicker(
                        store: store, group: $group, options: options, chosen: chosen?.id, text: text, toLock: $toLock)
                } else {
                    NamesList(options: options, group: $group, tab: tab, text: text, chosen: chosen)
                }
            }
            Divider()
            footer
        }
        .padding(22).frame(width: 790, height: 590)
        .onChange(of: tab) { text = "" }
        .confirmationDialog("合并已选的独立课程？", isPresented: $confirmMerge) {
            Button("合并并重排") { commit() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("合并后同组只排一门，沿用这里的顺位和锁班设置。各课程的禁排与单独权重会保留。")
        }
        .alert(
            "锁定需核对的班级？", isPresented: Binding(get: { toLock != nil }, set: { if !$0 { toLock = nil } }),
            presenting: toLock
        ) { row in
            Button("确认锁定") { group.lock = row.id }
            Button("取消", role: .cancel) {}
        } message: { row in
            Text(row.detailText + "\n锁班会覆盖本课程的项目、老师和班级偏好，仍须满足时间及学分限制。")
        }
    }
    private var currentChoice: some View {
        let locked = group.lock.map { db.sections[$0] }
        let row = locked ?? chosen
        return HStack(spacing: 10) {
            Image(systemName: locked != nil ? "lock.fill" : "calendar.badge.checkmark").foregroundStyle(
                Color.accentColor)
            VStack(alignment: .leading, spacing: 3) {
                Text(
                    row.map { (locked == nil ? "当前方案  ·  " : "已锁定  ·  ") + $0.shortTitle + "  ·  " + $0.teachers }
                        ?? "暂未排入"
                )
                .fontWeight(.medium).lineLimit(1)
                Text(row.map { $0.timeText + ($0.slots.first.map { "  ·  " + $0.room } ?? "") } ?? "可放宽限制或设置替代课程")
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }.help(row?.detailText ?? "")
            Spacer()
            if locked != nil {
                Button("解除锁定") { group.lock = nil }.buttonStyle(.glass)
            } else if let chosen, group.codes.contains(chosen.code) {
                Button("锁定此班", systemImage: "lock") {
                    if chosen.warning != nil { toLock = chosen } else { group.lock = chosen.id }
                }.buttonStyle(.glass)
            }
        }.padding(.horizontal, 12).padding(.vertical, 9)
            .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 12))
    }
    private var footer: some View {
        HStack(spacing: 10) {
            Button(role: .destructive) {
                store.remove(group.code)
                dismiss()
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.glass).controlSize(.large).help("移除此门课程")
            Text(footnote).font(.caption).foregroundStyle(.secondary).lineLimit(2).fixedSize(
                horizontal: false, vertical: true)
            Spacer()
            CancelButton()
            DoneButton(title: "保存并排课") {
                if store.groups.contains(where: { group.alt.contains($0.code) }) {
                    confirmMerge = true
                } else {
                    commit()
                }
            }.disabled(group.lock == nil && group.prefs.onlySports && !group.prefs.sports.values.contains { $0 > 0 })
        }
    }
    private var footnote: String {
        if tab == .blocked { return "本课禁排适用于所有教学周，其他课程仍可使用这些时间。" }
        if group.lock != nil { return "锁班期间只考虑该班，项目、老师、教学班和替代课程的偏好暂不生效。" }
        if group.prefs.onlySports && !group.prefs.sports.values.contains(where: { $0 > 0 }) {
            return "请至少给一个体育项目设置优先级。"
        }
        if tab == .alternative { return "每组只排一门。未排序时视为并列，可为主课和替代课设相同首选。请核实学分互认。" }
        if store.config.rules.isStrict { return "允许并列首选。选“排除”可跳过不接受的选项。" }
        return "先选首选、次选等顺位。权重越高，越倾向保留首选。0 表示不计分。"
    }
    private func reset() {
        switch tab {
        case .section: group.prefs.classes = [:]
        case .teacher: group.prefs.teachers = [:]
        default: break
        }
    }
    private func commit() {
        group.clean(db)
        if group.preferences == Preferences(), store.groups.first(where: { $0.code == group.code })?.preferences == nil
        {
            group.preferences = nil
        }
        store.update(group)
        dismiss()
    }
}

struct NamesList: View {
    let options: [Offering]
    @Binding var group: Group
    let tab: EditTab
    let text: String
    let chosen: Offering?
    private var sport: Bool { tab == .sport }
    private var ranks: Binding<[String: Int]> { sport ? $group.prefs.sports : $group.prefs.teachers }
    private func rows() -> [String] {
        let names = Set(sport ? options.compactMap(\.sport) : options.flatMap(\.people))
        func key(_ name: String) -> Int {
            let rank = ranks.wrappedValue[name] ?? 0
            return rank > 0 ? rank : (rank == 0 ? 6 : 7)
        }
        return names.filter { name in
            text.isEmpty || name.localizedCaseInsensitiveContains(text)
                || matches(name).contains { ($0.title + $0.teachers).localizedCaseInsensitiveContains(text) }
        }.sorted { a, b in key(a) == key(b) ? a.localizedStandardCompare(b) == .orderedAscending : key(a) < key(b) }
    }
    private func matches(_ name: String) -> [Offering] {
        options.filter { sport ? $0.sport == name : $0.people.contains(name) }
    }
    var body: some View {
        let names = rows()
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(names, id: \.self) { name in
                    let classes = matches(name)
                    let selected = classes.contains { $0.id == chosen?.id }
                    let rank = ranks.wrappedValue[name] ?? 0
                    HStack(spacing: 12) {
                        Image(
                            systemName: rank < 0
                                ? "minus.circle" : (rank == 0 ? "circle.dashed" : "\(rank).circle.fill")
                        )
                        .font(.title2).foregroundStyle(rank > 0 ? Color.accentColor : Color.secondary)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(name).font(.headline).lineLimit(1)
                                Text("\(classes.count) 个班").font(.callout).foregroundStyle(.secondary)
                                if selected { Text("当前方案").font(.caption).foregroundStyle(Color.accentColor) }
                            }
                            Text(
                                classes.map { (sport ? $0.teachers : $0.shortTitle) + " " + $0.timeText }.joined(
                                    separator: "   ·   ")
                            )
                            .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        RankPicker(name: name, rank: rankBinding(ranks, name))
                    }.padding(.horizontal, 8).padding(.vertical, 10)
                        .help(
                            classes.map { $0.shortTitle + "   " + $0.teachers + "   " + $0.timeText }.joined(
                                separator: "\n"))
                    Divider()
                }
                if names.isEmpty { ContentUnavailableView("没有匹配的\(tab.rawValue)", systemImage: "magnifyingglass") }
            }
        }
    }
}
