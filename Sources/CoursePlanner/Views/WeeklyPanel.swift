import SwiftUI

struct WeeklyPanel: View {
    let store: Planner
    @Binding var rules: Rules
    @Binding var cap: String
    let valid: Bool
    let creditLimit: Double?
    @State private var preview: RuleTrial?
    @State private var pending = true

    private var draft: Config {
        var c = store.config
        c.rules = rules
        c.rules.cap = creditLimit
        return c
    }

    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            VStack(alignment: .leading, spacing: 14) {
                Label("每周上限", systemImage: "calendar.badge.clock").font(.headline)
                capPicker("早八", "第 1 节", value: $rules.weekly.early)
                capPicker("晚课", "第 9–11 节", value: $rules.weekly.late)
                Text("每个教学周分别限制，同一天只计一次。选 0 天可完全禁排。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Divider()
                HStack {
                    Text("学分上限")
                    Spacer()
                    TextField("不限", text: $cap).textFieldStyle(.roundedBorder).frame(width: 83)
                        .multilineTextAlignment(.trailing).accessibilityLabel("学分上限")
                }
                Divider()
                Text("推荐方案").font(.headline)
                HStack {
                    Picker("推荐方式", selection: Binding(get: { rules.style }, set: { rules.ordering = $0 })) {
                        ForEach(Recommendation.allCases) { style in Text(style.rawValue).tag(style) }
                    }.labelsHidden()
                    Picker("方案数量", selection: Binding(get: { rules.maxPlans }, set: { rules.limit = $0 })) {
                        ForEach(Rules.limits, id: \.self) { Text("最多 \($0) 套").tag($0) }
                    }.labelsHidden().frame(width: 115)
                }
                Text(
                    rules.style == .varied
                        ? "首套优先选总代价最低的方案，后续兼顾不同作息、课程时段和并列首选。"
                        : "按总代价从低到高排列，部分首选可能不会出现在前列。"
                )
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }.frame(width: 334, alignment: .leading)
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("试排结果", systemImage: "calendar.badge.checkmark").font(.headline)
                    Spacer()
                    Text("保存后应用").foregroundStyle(.secondary).font(.callout)
                }
                if !valid {
                    Text("学分上限应为正数，留空表示不限。").foregroundStyle(.orange)
                } else if store.groups.isEmpty {
                    ContentUnavailableView("还没有课程", systemImage: "books.vertical", description: Text("添加课程后即可试排。"))
                } else if pending {
                    Spacer()
                    ProgressView("正在试排…").frame(maxWidth: .infinity)
                } else if let preview {
                    let plan = preview.plan
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(plan.count) / \(store.groups.count) 门")
                            .font(.title2.bold()).foregroundStyle(
                                plan.count < store.groups.count ? Color.orange : .primary)
                        Text("\(numberText(plan.credits)) 学分").foregroundStyle(.secondary)
                        Spacer()
                        if preview.limited {
                            Text("限时试排").foregroundStyle(.orange)
                        } else if !rules.preferredDays.isEmpty {
                            Text(plan.stats.summary(rules)).foregroundStyle(Color.accentColor)
                        }
                    }
                    WeeklyBreakdown(load: plan.stats.weekly, caps: rules.weekly)
                    if plan.count < store.groups.count {
                        let missing = store.groups.indices.filter { plan.ids[$0] == nil }.map {
                            store.db.course(store.groups[$0].code).name
                        }.joined(separator: "、")
                        Text("未排入 · " + missing).foregroundStyle(.orange).font(.callout).lineLimit(2).help(missing)
                        if !preview.suggestions.isEmpty {
                            HStack(spacing: 10) {
                                ForEach(preview.suggestions) { option in
                                    Button(option.label) { option.apply(to: &rules) }
                                        .buttonStyle(.glass).controlSize(.small)
                                        .help("试排这个上限，保存后才会应用")
                                }
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: valid ? draft : nil) {
            let config = draft
            let db = store.db
            pending = true
            guard valid, !config.groups.isEmpty else { return }
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            let task = Task.detached(priority: .userInitiated) { RuleTrial.run(config, db: db) }
            let result = await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() })
            guard !Task.isCancelled else { return }
            preview = result
            pending = false
        }
    }
    private func capPicker(_ title: String, _ detail: String, value: Binding<Int?>) -> some View {
        HStack(spacing: 8) {
            Text(title)
            Text(detail).font(.callout).foregroundStyle(.secondary)
            Spacer()
            Picker(
                "每周\(title)上限",
                selection: Binding(get: { value.wrappedValue ?? 7 }, set: { value.wrappedValue = $0 == 7 ? nil : $0 })
            ) {
                Text("不限").tag(7)
                Divider()
                ForEach(0...6, id: \.self) { n in Text("最多 \(n) 天").tag(n) }
            }.labelsHidden().frame(width: 122).accessibilityLabel("每周\(title)上限")
        }
    }
}

struct WeeklyBreakdown: View {
    let load: WeeklyLoad
    let caps: WeeklyCaps
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 20) {
                Label("早八最多 \(load.maxEarly) 天", systemImage: "sunrise")
                Label("晚课最多 \(load.maxLate) 天", systemImage: "moon.stars")
            }.foregroundStyle(.secondary)
            ForEach([1, 9], id: \.self) { start in
                Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                    GridRow {
                        Text("周次").frame(width: 36)
                        ForEach(start..<(start + 8), id: \.self) { w in Text("\(w)").frame(maxWidth: .infinity) }
                    }.font(.caption).foregroundStyle(.secondary)
                    GridRow {
                        Text("早八")
                        ForEach(start..<(start + 8), id: \.self) { w in
                            value(load.early(w), limit: caps.early, week: w, label: "早八")
                        }
                    }
                    GridRow {
                        Text("晚课")
                        ForEach(start..<(start + 8), id: \.self) { w in
                            value(load.late(w), limit: caps.late, week: w, label: "晚课")
                        }
                    }
                }
            }
        }.font(.callout).monospacedDigit()
    }
    private func value(_ n: Int, limit: Int?, week: Int, label: String) -> some View {
        Text(n == 0 ? "–" : "\(n)").fontWeight(n > 0 && n == limit ? .semibold : .regular)
            .foregroundStyle(n > 0 ? Color.primary : .secondary)
            .frame(maxWidth: .infinity, minHeight: 25)
            .background(
                Color.accentColor.opacity(n == 0 ? 0.035 : (0.075 + Double(n) * 0.05)), in: .rect(cornerRadius: 5)
            )
            .accessibilityLabel("第 \(week) 周\(label) \(n) 天")
    }
}
