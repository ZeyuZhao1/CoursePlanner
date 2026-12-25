import SwiftUI

struct PickCoverage: View {
    let store: Planner
    let show: (Int) -> Void

    var body: some View {
        let groups = store.groups
        let count = groups.reduce(0) { $0 + $1.preferred.count }
        let plans = store.result.plans
        let matches = plans.map { Set($0.picks(store.config, store.db)) }
        let found = matches.reduce(into: Set<TopPick>()) { $0.formUnion($1) }
        if count == 0 {
            ContentUnavailableView(
                "暂未设置首选", systemImage: "list.star",
                description: Text("点开左侧课程，设置首选老师、教学班、体育项目或可互换的课程。"))
        } else {
            HStack {
                Label("已覆盖 \(found.count) / \(count) 项", systemImage: "checkmark.circle")
                    .font(.headline).foregroundStyle(Color.accentColor)
                Spacer()
                Text("每行先列出总代价最低的匹配方案").font(.callout).foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(groups.indices, id: \.self) { i in
                        let g = groups[i]
                        let items = g.preferred
                        if !items.isEmpty {
                            HStack {
                                CourseIcon(name: store.db.course(g.code).name, index: i, size: 24)
                                Text(store.db.course(g.code).name + " · " + g.code).font(.headline)
                                Text("\(items.filter { found.contains($0) }.count) / \(items.count)").foregroundStyle(
                                    .secondary)
                            }.padding(.top, 5)
                            ForEach(items, id: \.self) { pick in
                                let indices = plans.indices.filter { matches[$0].contains(pick) }.sorted {
                                    (plans[$0].order, $0) < (plans[$1].order, $1)
                                }
                                row(pick, i, indices)
                            }
                        }
                    }
                }
            }
        }
    }
    private func label(_ i: Int) -> String {
        store.restored && i == store.result.plans.count - 1 ? "上次方案" : "方案 \(i+1)"
    }
    private func row(_ pick: TopPick, _ i: Int, _ indices: [Int]) -> some View {
        let text = pick.kind == .course ? pick.value + " · " + store.db.course(pick.value).name : pick.label(store.db)
        return HStack(spacing: 10) {
            Text(pick.kind.title).font(.callout).foregroundStyle(.secondary).frame(width: 62, alignment: .leading)
            Text(text).fontWeight(.medium).lineLimit(1).frame(width: 240, alignment: .leading).help(text)
            if let k = indices.first {
                Text("最低 \(store.result.plans[k].loss) 分").font(.callout).monospacedDigit().foregroundStyle(.secondary)
                Spacer(minLength: 0)
                ForEach(indices.prefix(3), id: \.self) { j in
                    Button(label(j)) { show(j) }.buttonStyle(.glass).tint(store.active == j ? Color.accentColor : nil)
                        .help(store.result.plans[j].stats.summary(store.config.rules))
                }
                if indices.count > 3 {
                    Menu("另 \(indices.count-3) 套") {
                        ForEach(indices.dropFirst(3), id: \.self) { j in
                            Button("\(label(j)) · \(store.result.plans[j].loss) 分") { show(j) }
                        }
                    }.fixedSize()
                }
            } else {
                Text(store.missingPickReason(pick, index: i)).font(.callout).foregroundStyle(.orange).lineLimit(2)
                Spacer()
            }
        }.frame(minHeight: 32).padding(.horizontal, 10).padding(.vertical, 3)
            .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 9))
    }
}
