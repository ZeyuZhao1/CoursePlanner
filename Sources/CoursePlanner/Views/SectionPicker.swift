import SwiftUI

struct SectionPicker: View {
    let store: Planner
    @Binding var group: Group
    let options: [Offering]
    let chosen: Int?
    let text: String
    @Binding var toLock: Offering?
    @State private var expanded: Set<Int> = []
    private var items: [Offering] {
        let filtered = options.filter {
            text.isEmpty || ($0.title + $0.teachers + $0.code + $0.timeText).localizedCaseInsensitiveContains(text)
        }
        func order(_ o: Offering) -> Int {
            if o.id == group.lock { return -2 }
            if o.id == chosen { return -1 }
            if let n = group.prefs.classes[o.id] { return n > 0 ? n : 9 }
            if o.warning != nil || o.slots.isEmpty { return 8 }
            return 7
        }
        return filtered.sorted { (order($0), $0.id) < (order($1), $1.id) }
    }
    var body: some View {
        let rows = items
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(rows) { o in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 12) {
                            Button {
                                if !expanded.insert(o.id).inserted { expanded.remove(o.id) }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: expanded.contains(o.id) ? "chevron.down" : "chevron.right")
                                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(width: 10)
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text((group.code != o.code ? o.code + " · " : "") + o.shortTitle).font(
                                                .headline
                                            ).lineLimit(1)
                                            Text(o.teachers).lineLimit(1)
                                            if o.id == chosen {
                                                Text("当前方案").font(.caption).foregroundStyle(Color.accentColor)
                                            }
                                        }
                                        Text([o.lang, o.timeText].filter { !$0.isEmpty }.joined(separator: "  ·  "))
                                            .foregroundStyle(.secondary).font(.callout).lineLimit(2)
                                        if let warning = warning(o) {
                                            Text(warning).font(.caption).foregroundStyle(.orange)
                                        }
                                    }
                                    Spacer()
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).help("展开查看周次、教室和选课要求")
                            RankPicker(name: o.shortTitle, rank: rankBinding($group.prefs.classes, o.id))
                                .disabled(o.slots.isEmpty || o.warning != nil)
                            Button {
                                if group.lock == o.id {
                                    group.lock = nil
                                } else if o.warning != nil {
                                    toLock = o
                                } else {
                                    group.lock = o.id
                                }
                            } label: {
                                Image(systemName: group.lock == o.id ? "lock.fill" : "lock.open")
                                    .foregroundStyle(group.lock == o.id ? Color.accentColor : Color.secondary)
                            }.buttonStyle(.glass).disabled(o.slots.isEmpty)
                                .help(group.lock == o.id ? "解锁此班" : "锁定此班，优先于项目和老师")
                        }
                        if expanded.contains(o.id) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(o.detailText).font(.callout).foregroundStyle(.secondary).fixedSize(
                                    horizontal: false, vertical: true)
                                ForEach(o.slots, id: \.self) { slot in
                                    Text(
                                        [slot.weeks, slot.timing, slot.room, slot.task, slot.teacher].filter {
                                            !$0.isEmpty
                                        }.joined(separator: "   "))
                                }
                            }.padding(.leading, 20).padding(.bottom, 5).textSelection(.enabled)
                        }
                    }.padding(.horizontal, 8).padding(.vertical, 10)
                    Divider()
                }
                if rows.isEmpty { ContentUnavailableView.search(text: text) }
            }
        }
    }
    private func warning(_ o: Offering) -> String? {
        if o.slots.isEmpty { return "未公布时间，无法排入" }
        if o.occupancy.contains(where: { store.config.rules.blocked.contains($0.cell) }) { return "与必须无课时段冲突" }
        if group.forbids(o) { return "与本课禁排时段冲突" }
        if let reason = store.config.rules.weekly.violation(WeeklyLoad([o])) { return reason }
        if let warning = o.warning { return warning + " · 仅限核对后手动锁定" }
        if group.prefs.excludes(o) { return "已被课程、项目、老师或班级设置排除" }
        return nil
    }
}

struct AlternativesView: View {
    let store: Planner
    @Binding var group: Group
    @Binding var text: String
    private func available(_ code: String) -> Bool {
        if group.codes.contains(code) { return false }
        if !store.config.codes.contains(code) { return true }
        return store.groups.contains { $0.code == code && $0.alt.isEmpty }
            || store.groups.contains { $0.code == group.code && $0.alt.contains(code) }
    }
    var body: some View {
        SearchField(prompt: "搜索要作为替代项的课程", text: $text)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(group.codes, id: \.self) { code in
                    HStack {
                        Text(store.db.course(code).name + " · " + code).font(.headline)
                        Spacer()
                        if !group.alt.isEmpty {
                            RankPicker(name: code, rank: rankBinding($group.prefs.courses, code))
                        }
                        if code == group.code {
                            Text("主课").foregroundStyle(.secondary).frame(width: 56)
                        } else {
                            Button("移除") {
                                group.alt.removeAll { $0 == code }
                                group.clean(store.db)
                            }
                        }
                    }.padding(10).background(Color.accentColor.opacity(0.1), in: .rect(cornerRadius: 9))
                }
                Text("可用替代课").font(.callout).foregroundStyle(.secondary)
                ForEach(store.db.find(text).filter(available), id: \.self) { code in
                    HStack {
                        CatalogLabel(db: store.db, code: code, text: text)
                        Button(store.config.codes.contains(code) ? "合并" : "添加") {
                            group.alt.append(code)
                            if let old = store.groups.first(where: { $0.code == code }) {
                                group[scope: code] = old[scope: code].union(old[scope: "*"])
                                for kind in ChoiceKind.allCases where kind != .course {
                                    group[weight: kind, scope: code] =
                                        old[weight: kind, scope: code] ?? old[weight: kind, scope: "*"]
                                }
                            }
                        }
                        .buttonStyle(.glass)
                    }.padding(6)
                    Divider()
                }
            }
        }
    }
}
