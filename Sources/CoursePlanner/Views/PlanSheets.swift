import SwiftUI

struct ReviewSheet: View {
    let store: Planner
    @State private var tab: Int
    init(store: Planner) {
        self.store = store
        _tab = State(initialValue: store.missing > 0 ? 1 : 0)
    }
    var body: some View {
        let results = store.result
        let state = results.limited ? "搜索受限，尚未证明最优" : "搜索完成"
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                SheetTitle(title: "方案详情", subtitle: "\(state) · \(results.millis) 毫秒")
                Picker("详情内容", selection: $tab) {
                    Text("每周安排").tag(0)
                    Text("选班结果").tag(1)
                    Text("评分明细").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 330)
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if tab == 0, let plan = store.plan {
                        let caps = store.config.rules.weekly
                        Text(caps.active ? "每周上限  ·  " + caps.summary : "每周早八、晚课不限").font(.headline)
                        WeeklyBreakdown(load: plan.stats.weekly, caps: caps)
                        Divider()
                        Text("全学期合计").font(.headline)
                        Text(
                            "早八 \(plan.stats.early) 天  ·  晚课 \(plan.stats.late) 天  ·  到校 \(plan.stats.days) 天  ·  空档 \(plan.stats.gaps) 节"
                        )
                        Text("早八指第 1 节，晚课指第 9–11 节。每天各计一次，整段无课的上午或下午不计空档。")
                            .foregroundStyle(.secondary)
                    } else if tab == 1 {
                        ForEach(
                            store.groups.indices.sorted { store.selected($0) == nil && store.selected($1) != nil },
                            id: \.self
                        ) { i in
                            let g = store.groups[i]
                            let o = store.selected(i)
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: o == nil ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                    .foregroundStyle(o == nil ? Color.orange : .green)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("\(store.db.course(g.code).name)   ·   \(priorityNames[g.priority])").font(
                                        .headline)
                                    if let o {
                                        Text([o.shortTitle, o.teachers, o.timeText].joined(separator: "   ")).font(
                                            .callout)
                                        if let warning = o.warning { Text(warning).foregroundStyle(.orange) }
                                    }
                                    let info = store.preferenceInfo(i)
                                    if !info.isEmpty {
                                        Text(info).font(.callout).foregroundStyle(
                                            o == nil ? Color.orange : Color.accentColor)
                                    }
                                }
                                Spacer()
                                Button("调整") { store.panel = .edit(g.code) }.buttonStyle(.glass)
                            }
                            Divider()
                        }
                    } else if let plan = store.plan {
                        ScoreDetails(plan: plan, store: store)
                        DisclosureGroup("如何排序") {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("此次搜索检查了 \(results.nodes) 个节点。")
                                Text("先遵守时间冲突、禁排、每周上限和学分上限，再按锁定、必选、优先、普通、备选依次尽量多排。")
                                Text(
                                    store.config.rules.isStrict
                                        ? "各档门数相同时，依次比较体育项目、班级、老师、替代课程的顺位，最后按时间代价排序。"
                                        : "各档门数相同时，比较时间代价和选班代价之和。每降一档计 16 周 × 相应权重。不限比该类最后一个已设顺位再低一档。")
                                Text("同分依次优先主课、空档少、到校天数少和负荷均衡。按周统计空档，全天首末课之间整段空出的上午（1–4 节）或下午（5–8 节）不计入。")
                                Text(
                                    store.config.rules.style == .varied
                                        ? "综合推荐把已找到的最佳方案放在首位，后续兼顾分数、作息、每门课的时段与不同首选。方案编号不代表分数排名。"
                                        : "按分数排序时，已找到的方案按总代价从低到高排列。")
                                Text("评估了 \(results.evaluated) 组搭配，提前排除了 \(results.cut) 个无法改进结果的分支。")
                            }.font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }.font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(
                    .horizontal, 3)
            }.id(tab)
            Divider()
            HStack {
                Text("选课前请核实资格和余量").foregroundStyle(.secondary).font(.caption)
                Spacer()
                CancelButton(text: "完成")
            }
        }.padding(22).frame(width: 680, height: 548)
    }
}

private struct ScoreDetails: View {
    let plan: Plan, store: Planner
    private var rules: Rules { store.config.rules }
    private var breakdown: [(String, ChoiceCost)] {
        var items: [(String, ChoiceCost)] = []
        for (g, id) in zip(store.groups, plan.ids) {
            guard let id else { continue }
            let row = store.db.sections[id]
            for fee in g.charges(row, rules: rules) { items.append((row.code, fee)) }
        }
        return items
    }
    var body: some View {
        let entries = TimeWeights(rules).entries
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("总代价 · 越低越好").font(.headline)
                Spacer()
                Text("\(plan.loss) 分").font(.headline).foregroundStyle(Color.accentColor)
            }
            Text("时间代价  \(plan.timeLoss) 分").fontWeight(.medium)
            if entries.isEmpty { Text("当前没有启用时间优化策略。") }
            ForEach(entries.indices, id: \.self) { i in
                let (metric, weight) = entries[i]
                let count = metric.value(plan.stats)
                HStack {
                    Text(metric.label)
                    Spacer()
                    Text(explanation(metric)).foregroundStyle(.secondary)
                    Text("\(count) × \(weight)").frame(width: 95, alignment: .trailing)
                    Text("\(count*weight) 分").frame(width: 72, alignment: .trailing)
                }.monospacedDigit()
            }
            if !rules.isStrict {
                let choices = breakdown
                Divider()
                Text("选班代价  \(plan.preferenceLoss) 分").fontWeight(.medium)
                if choices.isEmpty { Text("没有需要计分的选班偏好。").foregroundStyle(.secondary) }
                ForEach(choices.indices, id: \.self) { i in
                    let (code, fee) = choices[i]
                    HStack {
                        Text("\(code) · \(fee.kind.title)")
                        if let g = store.groups.first(where: { $0.codes.contains(code) }),
                            g[weight: fee.kind, scope: code] != nil || g[weight: fee.kind, scope: "*"] != nil
                        {
                            Text("单独设置").font(.caption).foregroundStyle(Color.accentColor)
                        }
                        Spacer()
                        Text(rankName(fee.rank)).foregroundStyle(.secondary)
                        Text("\(fee.steps) 档 × 16 × \(fee.weight)").frame(width: 125, alignment: .trailing)
                        Text("\(fee.total) 分").frame(width: 72, alignment: .trailing)
                    }.monospacedDigit()
                }
            }
        }.padding(12).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 10))
    }
    private func explanation(_ m: Metric) -> String {
        switch m {
        case .goal(let goal): return goal.tip
        case .day(let d): return plan.stats.freeSummary(d)
        case .anyWeekday: return plan.stats.freeSummary(plan.stats.lightest)
        }
    }
}

struct FavoritesSheet: View {
    let store: Planner
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 16) {
            SheetTitle(title: "收藏夹", subtitle: "恢复时会一并恢复当时的课程清单、班级和排课规则。")
            if store.archive.stars.isEmpty {
                ContentUnavailableView("还没有收藏", systemImage: "heart", description: Text("点方案旁的爱心，保存一份课表。"))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(store.archive.stars) { star in
                            HStack(alignment: .center) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(
                                        "\(star.titles.count) 门  ·  \(numberText(star.credits)) 学分 · 禁排 \(star.config.rules.blocked.count) 节"
                                    ).font(.headline)
                                    Text(star.titles.joined(separator: "、")).lineLimit(3).font(.callout)
                                        .foregroundStyle(.secondary)
                                }.help(star.titles.joined(separator: "\n"))
                                Spacer()
                                Button("恢复") {
                                    store.restore(star)
                                    dismiss()
                                }.buttonStyle(.glass)
                                Button {
                                    store.deleteStar(star)
                                } label: {
                                    Image(systemName: "trash")
                                }.buttonStyle(.borderless).help("从收藏夹移除")
                            }
                            Divider()
                        }
                    }
                }
            }
            HStack {
                Spacer()
                CancelButton(text: "完成")
            }
        }.padding(22).frame(width: 665, height: 495)
    }
}
