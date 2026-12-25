import SwiftUI

struct RulesSheet: View {
    let store: Planner
    @State private var rules: Rules
    @State private var cap: String
    @State private var tab = 0
    @Environment(\.dismiss) private var dismiss
    init(store: Planner) {
        self.store = store
        let r = store.config.rules
        _rules = State(initialValue: r)
        _cap = State(initialValue: r.cap.map { numberText($0) } ?? "")
    }
    private var creditLimit: Double? { Double(cap.replacingOccurrences(of: ",", with: ".")) }
    private var valid: Bool { cap.isEmpty || ((creditLimit ?? 0) > 0 && creditLimit?.isFinite == true) }
    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("排课规则").font(.title2.bold())
                Spacer()
                Picker("规则类型", selection: $tab) {
                    Text("每周上限").tag(0)
                    Text("时间偏好").tag(1)
                    Text("选班权重").tag(2)
                    Text("全局禁排").tag(3)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            Divider()
            SwiftUI.Group {
                switch tab {
                case 0: WeeklyPanel(store: store, rules: $rules, cap: $cap, valid: valid, creditLimit: creditLimit)
                case 1: weights
                case 2: choices
                default: blocks
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.vertical, 4)
            Divider()
            HStack(spacing: 12) {
                if valid {
                    Text(rules.weekly.active ? "每周  " + rules.weekly.summary : "每周早八、晚课不限")
                    Text("·")
                    Text("全局禁排 \(rules.blocked.count) 节")
                } else {
                    Text("请在每周上限页修正学分上限").foregroundStyle(.orange)
                }
                Spacer()
                CancelButton()
                DoneButton(title: "保存并排课") {
                    var c = store.config
                    rules.cap = creditLimit
                    c.rules = rules
                    store.apply(c)
                    dismiss()
                }.disabled(!valid)
            }.font(.callout).foregroundStyle(.secondary)
        }.padding(24).frame(width: 842, height: 574)
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Picker("选班方式", selection: Binding(get: { rules.isStrict }, set: { rules.strict = $0 })) {
                    Text("联合加权").tag(false)
                    Text("先选班再看时间").tag(true)
                }.pickerStyle(.segmented).fixedSize()
                Spacer()
                Button("恢复默认") {
                    rules.choiceWeights = nil
                    rules.strict = false
                }.buttonStyle(.link)
            }
            Text(
                rules.isStrict
                    ? "按课程优先级，先比较体育项目、教学班、老师、替代课程的顺位，再优化时间。"
                    : "在这里设置全局默认值。点开课程，在老师、教学班等页面可单独调整，已自定义的权重不受影响。"
            )
            .foregroundStyle(.secondary)
            Divider()
            HStack(alignment: .top, spacing: 26) {
                VStack(alignment: .leading, spacing: 14) {
                    Label("全局默认权重", systemImage: "list.number").font(.headline)
                    ForEach(ChoiceKind.allCases) { kind in
                        WeightRow(
                            name: kind.title, tip: nil,
                            value: Binding(get: { rules[choice: kind] }, set: { rules[choice: kind] = $0 }),
                            defaultValue: kind.defaultWeight)
                    }
                    Text("首选计 0 分，次选计 1 档，第 3 选择计 2 档。每档按 16 周折算。").font(.callout).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity).disabled(rules.isStrict)
                Divider()
                VStack(alignment: .leading, spacing: 13) {
                    Label("按默认权重举例", systemImage: "scale.3d").font(.headline)
                    let t = 16 * rules[choice: .teacher]
                    let early = 16 * rules[.early]
                    let friday = 16 * rules[day: 4]
                    HStack {
                        Text("选次选老师")
                        Spacer()
                        Text("\(t) 分")
                    }
                    HStack {
                        Text("每周多一次早八")
                        Spacer()
                        Text("\(early) 分")
                    }
                    HStack {
                        Text("每个周五都有课")
                        Spacer()
                        Text("\(friday) 分")
                    }
                    Divider()
                    Text(
                        rules.isStrict
                            ? "严格选班时，以老师等顺位为先。"
                            : "如果首选老师每周五早八上课，次选老师可避开这两项，其他条件相同，"
                                + (t < early + friday ? "推荐次选老师。" : (t > early + friday ? "推荐首选老师。" : "两者代价相同。"))
                    )
                    .foregroundStyle(Color.accentColor).fixedSize(horizontal: false, vertical: true)
                }.monospacedDigit().frame(width: 293)
            }
            Text("同类偏好未设置时不计分。设过顺位后，“不限”比已设的最后一档低一档。权重为 0 时不计分，禁排和排除仍有效。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private var weights: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("优化策略", systemImage: "slider.horizontal.3").font(.headline)
                    Spacer()
                    Menu("套用预设") {
                        Button("周五留空 · 少早八") {
                            preset([.early: 80, .late: 20])
                            rules[day: 4] = 100
                        }
                        Button("早八优先") { preset([.early: 80, .late: 20, .gaps: 4]) }
                        Button("晚课优先") { preset([.early: 20, .late: 80, .gaps: 4]) }
                        Button("集中到校") { preset([.days: 80, .gaps: 10, .weekend: 60]) }
                        Button("课间紧凑") { preset([.early: 20, .late: 20, .gaps: 40]) }
                        Button("均衡分布") { preset([.early: 24, .late: 20, .balance: 4, .weekend: 24]) }
                        Divider()
                        Button("恢复默认权重") {
                            rules.weights = nil
                            rules.goals = Rules().goals
                        }
                        Button("关闭六项策略") { rules.goals.removeAll() }
                    }.fixedSize()
                }
                Text("每项按实际次数乘权重。0 表示关闭，最高 100。")
                    .font(.callout).foregroundStyle(.secondary)
                ForEach(Goal.allCases) { g in
                    WeightRow(
                        name: g.rawValue, tip: g.tip, value: Binding(get: { rules[g] }, set: { rules[g] = $0 }),
                        defaultValue: rules.weights?[g.rawValue] ?? g.originalWeight)
                }
                Spacer(minLength: 0)
                let a = rules[.early]
                let b = rules[.late]
                Text(a > 0 && b > 0 ? "一次早八的代价相当于 \(numberText(Double(a)/Double(b))) 次晚课。" : "策略可自由组合，按全学期 16 周汇总。")
                    .font(.callout).foregroundStyle(Color.accentColor)
            }.frame(maxWidth: .infinity)
            Divider()
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Label("尽量全天无课", systemImage: "calendar.badge.minus").font(.headline)
                    Spacer()
                    Button("清除") {
                        rules.daysOff = nil
                        rules.freeWeekday = nil
                    }
                    .disabled(rules.preferredDays.isEmpty && (rules.freeWeekday ?? 0) == 0).buttonStyle(.link)
                }.frame(minHeight: 22)
                Text("每周当天有课就计一次。仍允许排课，可选多天。")
                    .font(.callout).foregroundStyle(.secondary)
                ForEach(0..<7, id: \.self) { d in
                    WeightRow(
                        name: weekNames[d], tip: nil,
                        value: Binding(get: { rules[day: d] }, set: { rules[day: d] = $0 }), defaultValue: 60)
                }
                Divider()
                WeightRow(
                    name: "任一工作日", tip: "自动选择固定的一天",
                    value: Binding(get: { rules.freeWeekday ?? 0 }, set: { rules.freeWeekday = $0 > 0 ? $0 : nil }),
                    defaultValue: 60)
                Spacer(minLength: 0)
                Text("绝对不能上课的时段，请在“全局禁排”中设置。").font(.caption).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity)
        }
    }
    private func preset(_ values: [Goal: Int]) {
        rules.goals.removeAll()
        for (g, w) in values { rules[g] = w }
    }
    private var blocks: some View {
        HStack(alignment: .top, spacing: 26) {
            BlockedGrid(blocked: $rules.blocked)
            Divider()
            VStack(alignment: .leading, spacing: 13) {
                Label("全局禁排", systemImage: "calendar.badge.exclamationmark").font(.headline)
                Text("点击或拖过格子来禁排。点击星期选择全天，点击左侧节次选择整行。").foregroundStyle(.secondary)
                Text("即使排不齐所有课程，这些时段也会保持空白。").foregroundStyle(.secondary)
                Button("禁排周末") { rules.blocked.formUnion(55..<77) }.buttonStyle(.glass)
                Text("单门课程不能上的时间，请在这门课的“本课禁排”中设置。").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("清除全部禁排") { rules.blocked = [] }.buttonStyle(.link).disabled(rules.blocked.isEmpty)
            }.frame(width: 211, alignment: .leading)
        }
    }
}

private struct WeightRow: View {
    let name: String
    let tip: String?
    @Binding var value: Int
    let defaultValue: Int
    var body: some View {
        HStack(spacing: 9) {
            Toggle(isOn: Binding(get: { value > 0 }, set: { value = $0 ? defaultValue : 0 })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).fontWeight(.medium)
                    if let tip { Text(tip).font(.caption).foregroundStyle(.secondary) }
                }
            }.toggleStyle(.checkbox).frame(width: tip == nil ? 85 : 145, alignment: .leading)
            WeightControl(name: name, value: $value)
        }.frame(minHeight: tip == nil ? 26 : 40)
    }
}

struct BlockedGrid: View {
    @Binding var blocked: Set<Int>
    var inherited: Set<Int> = []
    @State private var dragging: Bool?
    private let numbers: CGFloat = 32
    private func toggle(_ cells: [Int]) {
        if blocked.isSuperset(of: cells) { blocked.subtract(cells) } else { blocked.formUnion(cells) }
    }
    var body: some View {
        GeometryReader { reader in
            let w = max(1, (reader.size.width - numbers) / 7)
            let h = max(1, (reader.size.height - 24) / 11)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    Color.clear.frame(width: numbers)
                    ForEach(0..<7, id: \.self) { d in
                        Button {
                            toggle((0..<11).map { d * 11 + $0 })
                        } label: {
                            Text(weekNames[d]).frame(width: w, height: 24).contentShape(Rectangle())
                        }.buttonStyle(.plain).help("切换\(weekNames[d])全天")
                    }
                }.frame(height: 24)
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        ForEach(0..<11, id: \.self) { r in
                            Button {
                                toggle((0..<7).map { $0 * 11 + r })
                            } label: {
                                Text(String(format: "%02d", r + 1)).frame(width: numbers, height: h).contentShape(
                                    Rectangle())
                            }.buttonStyle(.plain).help("切换每天第 \(r+1) 节")
                        }
                    }
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { d in
                            VStack(spacing: 0) {
                                ForEach(0..<11, id: \.self) { r in
                                    cell(d * 11 + r).frame(width: w, height: h)
                                }
                            }
                        }
                    }.contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0).onChanged { v in
                                guard v.location.x >= 0, v.location.y >= 0 else { return }
                                let x = Int(v.location.x / w)
                                let y = Int(v.location.y / h)
                                guard x < 7, y < 11 else { return }
                                let i = x * 11 + y
                                if dragging == nil { dragging = !blocked.contains(i) }
                                if dragging == true { blocked.insert(i) } else { blocked.remove(i) }
                            }.onEnded { _ in dragging = nil })
                }
            }.font(.callout).monospacedDigit()
        }
    }
    private func cell(_ i: Int) -> some View {
        let on = blocked.contains(i)
        let other = inherited.contains(i)
        return RoundedRectangle(cornerRadius: 4).fill(on ? Color.orange.opacity(0.24) : Color.secondary.opacity(0.09))
            .padding(1.5).overlay {
                if on {
                    Image(systemName: other ? "lock.fill" : "minus").font(.caption.bold()).foregroundStyle(.orange)
                } else if other {
                    Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement().accessibilityLabel("\(weekNames[i/11]) 第 \(i%11+1) 节")
            .accessibilityValue(on ? (other ? "本课和其他规则同时禁排" : "禁排") : (other ? "已由其他规则禁排" : "可排"))
            .accessibilityAddTraits(.isButton).accessibilityAction { toggle([i]) }
    }
}
