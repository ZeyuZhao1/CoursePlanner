import SwiftUI

private enum PlanSorting: Hashable {
    case recommended, total, time, choice, peakEarly, peakLate
    case metric(Metric)
    func value(_ p: Plan) -> Int {
        switch self {
        case .recommended: 0
        case .total: p.loss
        case .peakEarly: p.stats.weekly.maxEarly
        case .peakLate: p.stats.weekly.maxLate
        case .time: p.timeLoss
        case .choice: p.preferenceLoss
        case .metric(let metric): metric.value(p.stats)
        }
    }
}

struct CompareSheet: View {
    let store: Planner
    @Environment(\.dismiss) private var dismiss
    @State private var sort = PlanSorting.recommended
    @State private var extra: [Int] = []
    @State private var tab = 0
    @State private var highlights = false
    private var peaks: Bool { sort == .peakEarly || sort == .peakLate }
    private var diversitySummary: String {
        let result = store.result
        let count = result.plans.dropLast(store.restored ? 1 : 0).count
        return "\(count) 套推荐  ·  \(result.rhythmCount) 种作息  ·  \(result.timePatterns) 种时段分布"
            + "  ·  \(result.layoutCount) 种课程安排  ·  \(result.optionCount) 种选课组合"
    }
    private var diversityHelp: String {
        """
        统计本轮推荐的不同安排，不含额外保留的上次方案。
        作息按每天的上午、下午、早八和晚课区分。
        时段分布看每周具体哪些节次有课。
        课程安排还区分每门课放在哪些时段。
        选课组合看课程代码、老师和体育项目。
        """
    }
    private var featured: [Int] {
        let solved = store.result.plans.dropLast(store.restored ? 1 : 0)
        var keep = Set(Tradeoffs.frontier(Array(solved), rules: store.config.rules))
        var seen = Set<TopPick>()
        for (i, p) in solved.enumerated() {
            let picks = p.picks(store.config, store.db)
            if !seen.isSuperset(of: picks) { keep.insert(i) }
            seen.formUnion(picks)
        }
        return keep.sorted()
    }

    private var sortedPlans: [Int] {
        let all = store.result.plans
        let front = highlights ? Set(featured) : []
        let shown = all.indices.filter { !highlights || front.contains($0) || store.active == $0 }
        guard sort != .recommended else { return shown }
        return shown.sorted { a, b in
            let x = all[a]
            let y = all[b]
            return (sort.value(x), x.loss, a) < (sort.value(y), y.loss, b)
        }
    }
    private var compared: [Int] {
        var indices = [store.active] + extra
        if extra.isEmpty {
            indices += sortedPlans.filter { $0 != store.active }.prefix(4)
        }
        return indices.filter { store.result.plans.indices.contains($0) }
    }
    private func show(_ k: Int) {
        store.select(k)
        dismiss()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                SheetTitle(title: "对比方案", subtitle: diversitySummary)
                    .help(diversityHelp).accessibilityHint(diversityHelp)
                Picker("查看方式", selection: $tab) {
                    Text("全部方案").tag(0)
                    Text(extra.isEmpty ? "并排对比" : "并排对比（\(extra.count+1)）").tag(1)
                    Text("首选覆盖").tag(2)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            if tab == 1 { comparison } else if tab == 2 { PickCoverage(store: store, show: show) } else { overview }
            Divider()
            HStack(spacing: 12) {
                if store.result.limited { Label("搜索受限", systemImage: "clock").foregroundStyle(.orange) }
                Text(
                    tab == 2
                        ? "点击方案编号即可采用。未排序的同组课程按并列首选展示。"
                        : tab == 1
                            ? "蓝色为有变化的班级。点列标题即可采用该方案。"
                            : (highlights ? "保留各项有优势的方案、不同首选的代表和当前方案。" : "可再勾选 4 套，切换到“并排对比”查看班级和每周最多天数。")
                )
                .font(.callout).foregroundStyle(.secondary)
                Spacer()
                if !extra.isEmpty { Button("清除勾选") { extra = [] }.buttonStyle(.link) }
                CancelButton(text: "完成")
            }
        }.padding(22).frame(width: 896, height: 574)
    }

    @ViewBuilder private var overview: some View {
        HStack(spacing: 10) {
            Picker("按以下指标排序", selection: $sort) {
                Text("推荐顺序").tag(PlanSorting.recommended)
                Text("总代价最低").tag(PlanSorting.total)
                Text("时间代价最低").tag(PlanSorting.time)
                Text("选班代价最低").tag(PlanSorting.choice)
                Text("每周早八峰值最低").tag(PlanSorting.peakEarly)
                Text("每周晚课峰值最低").tag(PlanSorting.peakLate)
                Divider()
                ForEach(Goal.allCases) { goal in Text(goal.rawValue).tag(PlanSorting.metric(.goal(goal))) }
                Divider()
                ForEach(0..<7, id: \.self) { d in Text(weekNames[d] + "最空").tag(PlanSorting.metric(.day(d))) }
            }.frame(width: 253)
            Toggle("只看精选（\(featured.count)）", isOn: $highlights)
                .onChange(of: highlights) { extra = [] }
                .help("保留不同首选，综合比较总代价、替代次数、早晚课、空档、到校天数、周末、均衡度和休息日，排除各项都没有优势的方案。")
            Spacer()
            Text(peaks ? "早晚课按单周峰值显示，差异按全学期统计" : "全学期 16 周  ·  总代价越低越好")
                .font(.caption).foregroundStyle(.secondary)
        }
        HStack(spacing: 6) {
            Text("方案").frame(width: 85)
            ForEach(["门数", "学分", peaks ? "早八峰值" : "早八", peaks ? "晚课峰值" : "晚课", "空档", "到校", "周末"], id: \.self) {
                Text($0).frame(width: 52)
            }
            Text("总代价").frame(width: 66)
            Text("留空情况 / 相比方案 1").frame(maxWidth: .infinity)
            Color.clear.frame(width: 56, height: 1)
        }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, 9)
        ScrollView {
            LazyVStack(spacing: 3) {
                let plans = store.result.plans
                ForEach(sortedPlans, id: \.self) { k in
                    let p = plans[k]
                    HStack(spacing: 6) {
                        HStack(spacing: 9) {
                            Toggle(
                                "比较方案 \(k+1)",
                                isOn: Binding(
                                    get: { k == store.active || extra.contains(k) },
                                    set: { add in
                                        if add && extra.count < 4 {
                                            extra.append(k)
                                        } else {
                                            extra.removeAll { $0 == k }
                                        }
                                    })
                            ).labelsHidden().disabled(k == store.active || (!extra.contains(k) && extra.count == 4))
                            Text(isSaved(k) ? "上次方案" : "方案 \(k+1)").lineLimit(1)
                        }.frame(width: 85, alignment: .leading)
                        Text("\(p.count)").frame(width: 52)
                        Text(numberText(p.credits)).frame(width: 52)
                        Text("\(peaks ? p.stats.weekly.maxEarly : p.stats.early) 天").frame(width: 52)
                        Text("\(peaks ? p.stats.weekly.maxLate : p.stats.late) 天").frame(width: 52)
                        Text("\(p.stats.gaps) 节").frame(width: 52)
                        Text("\(p.stats.days) 天").frame(width: 52)
                        Text("\(p.stats.weekend) 天").frame(width: 52)
                        Text("\(p.loss)").fontWeight(.semibold).frame(width: 66)
                            .help("时间 \(p.timeLoss) 分 + 选班 \(p.preferenceLoss) 分")
                        overviewNote(p, first: plans.first)
                        if k == store.active {
                            Text("当前").font(.callout).foregroundStyle(Color.accentColor).frame(width: 56)
                        } else {
                            Button("采用") { show(k) }.buttonStyle(.glass).frame(width: 56)
                        }
                    }.monospacedDigit().padding(.horizontal, 9).frame(height: 42)
                        .background(
                            k == store.active ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.055),
                            in: .rect(cornerRadius: 9))
                }
            }
        }.id("\(String(describing:sort))-\(highlights)")
    }
    private func overviewNote(_ plan: Plan, first: Plan?) -> some View {
        let change = PlanDifference(plan, from: first, catalog: store.db)
        let days = (0..<7).map { plan.stats.freeSummary($0) }.joined(separator: "\n")
        return VStack(spacing: 2) {
            Text(summary(plan.stats)).font(.callout)
            Text(change.brief).font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1).frame(maxWidth: .infinity)
        .help(change.details + "\n\n" + days)
        .accessibilityElement(children: .combine).accessibilityHint(change.details)
    }
    private func summary(_ stats: Stats) -> String {
        if case .metric(.day(let d)) = sort { return stats.freeSummary(d) }
        if !store.config.rules.preferredDays.isEmpty || !stats.freeDays.isEmpty {
            return stats.summary(store.config.rules)
        }
        if stats.dayHits[stats.lightest] == 16 { return "工作日均有课" }
        return stats.freeSummary(stats.lightest)
    }

    @ViewBuilder private var comparison: some View {
        HStack(spacing: 5) {
            Text("全学期").frame(width: 122, alignment: .leading).foregroundStyle(.secondary)
            ForEach(compared, id: \.self) { k in
                Button {
                    show(k)
                } label: {
                    HStack(spacing: 4) {
                        if store.active == k { Image(systemName: "checkmark.circle.fill") }
                        Text(isSaved(k) ? "上次方案" : "方案 \(k+1)")
                    }.frame(maxWidth: .infinity)
                }.buttonStyle(.glass).controlSize(.large)
            }
        }
        ScrollView {
            VStack(spacing: 9) {
                metric("课程 / 学分") { "\($0.count) 门 · \(numberText($0.credits))" }
                metric("每周最多早八 / 晚课") { "\($0.stats.weekly.maxEarly) / \($0.stats.weekly.maxLate) 天" }
                metric("全学期早八 / 晚课") { "\($0.stats.early) / \($0.stats.late) 天" }
                metric("上课 / 周末") { "\($0.stats.days) / \($0.stats.weekend) 天" }
                metric("课间空档") { "\($0.stats.gaps) 节" }
                metric("时间 / 选班") { "\($0.timeLoss) + \($0.preferenceLoss)" }
                metric("总代价 ↓") { "\($0.loss)" }
                ForEach(store.config.rules.preferredDays, id: \.self) { d in
                    metric(weekNames[d] + "全天无课") { "\(16-$0.stats.dayHits[d]) / 16 周" }
                }
                if (store.config.rules.freeWeekday ?? 0) > 0 {
                    metric("最空的工作日") { $0.stats.freeSummary($0.stats.lightest) }
                }
                Divider()
                ForEach(store.groups.indices, id: \.self) { i in
                    HStack(spacing: 5) {
                        Text(store.db.course(store.groups[i].code).name).lineLimit(2).frame(
                            width: 122, alignment: .leading)
                        ForEach(compared, id: \.self) { k in choice(i, k) }
                    }.frame(minHeight: 42)
                    Divider()
                }
            }.font(.callout)
        }
    }
    private func isSaved(_ k: Int) -> Bool { store.restored && k == store.result.plans.count - 1 }
    private func metric(_ name: String, _ format: @escaping (Plan) -> String) -> some View {
        HStack(spacing: 5) {
            Text(name).frame(width: 122, alignment: .leading).foregroundStyle(.secondary)
            ForEach(compared, id: \.self) { k in
                Text(format(store.result.plans[k])).monospacedDigit().frame(maxWidth: .infinity)
            }
        }
    }
    private func choice(_ i: Int, _ k: Int) -> some View {
        let id = store.result.plans[k].ids[i]
        let row = id.map { store.db.sections[$0] }
        let changed = id != store.plan?.ids[i]
        return Button {
            show(k)
        } label: {
            VStack(spacing: 4) {
                Text(row.map { $0.code == store.groups[i].code ? $0.shortTitle : $0.name } ?? "未排入")
                    .fontWeight(.medium).foregroundStyle(changed ? Color.accentColor : .primary).lineLimit(1)
                Text(row?.teachers ?? "—").foregroundStyle(.secondary).font(.caption).lineLimit(1)
                Text(row?.timeText ?? "").foregroundStyle(.secondary).font(.caption).lineLimit(2)
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(.plain).help(row.map { $0.title + "\n" + $0.teachers + "\n" + $0.timeText } ?? "未排入")
    }
}
