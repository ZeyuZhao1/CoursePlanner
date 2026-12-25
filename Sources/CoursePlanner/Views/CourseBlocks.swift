import SwiftUI

struct CourseBlocks: View {
    @Binding var group: Group
    let store: Planner
    @State private var scope: String
    init(group: Binding<Group>, store: Planner) {
        _group = group
        self.store = store
        _scope = State(initialValue: group.wrappedValue.code)
    }
    private var blocked: Binding<Set<Int>> {
        Binding(get: { group[scope: scope] }, set: { group[scope: scope] = $0 })
    }
    private var inherited: Set<Int> {
        store.config.rules.blocked.union(scope == "*" ? [] : group[scope: "*"])
    }
    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            BlockedGrid(blocked: blocked, inherited: inherited)
            Divider()
            VStack(alignment: .leading, spacing: 11) {
                Label("每周禁排", systemImage: "calendar.badge.minus").font(.headline)
                if group.alt.isEmpty {
                    Text("仅限 " + group.code).fontWeight(.medium)
                } else {
                    Picker("范围", selection: $scope) {
                        ForEach(group.codes, id: \.self) { code in
                            Text("仅 " + code + " · \(group[scope: code].count) 节").tag(code)
                        }
                        Divider()
                        Text("整组 · \(group[scope: "*"].count) 节").tag("*")
                    }
                    Text(scope == "*" ? "适用于主课及所有替代课。" : store.db.course(scope).name)
                        .font(.callout).lineLimit(2)
                }
                Text("点击或拖选格子。点星期禁排全天，点节次禁排整行。").foregroundStyle(.secondary)
                Label("此处禁排 \(blocked.wrappedValue.count) 节", systemImage: "minus").foregroundStyle(.orange)
                Label("全局或整组禁排，可叠加", systemImage: "lock.fill").foregroundStyle(.secondary)
                Divider()
                let rows = store.db.all(group).filter { scope == "*" || $0.code == scope }
                let n = rows.filter {
                    group.unavailable($0, rules: store.config.rules) == nil
                        && store.config.rules.weekly.allows(WeeklyLoad([$0]))
                }.count
                Text("可参与排课的班级  \(n) / \(rows.count)").fontWeight(.medium)
                if let id = group.lock, group.forbids(store.db.sections[id]) {
                    Text("已锁定的班级与本课禁排冲突，该组无法排入。").foregroundStyle(.orange).font(.callout)
                }
                Spacer(minLength: 0)
                Button("清除此范围的禁排") { blocked.wrappedValue = [] }
                    .disabled(blocked.wrappedValue.isEmpty).buttonStyle(.link)
            }.frame(width: 205, alignment: .leading)
        }
    }
}
