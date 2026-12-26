import SwiftUI

struct TimetableView: View {
    @Bindable var store: Planner
    @State private var weekend = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if store.groups.isEmpty {
                ContentUnavailableView {
                    Label("还没有选择课程", systemImage: "calendar.badge.plus")
                } description: {
                    Text("点“我的课程”旁的 ＋ 或按 ⌘N，从 \(store.db.codes.count) 门课程中选择。")
                }
            } else if let plan = store.plan {
                topBar(plan)
                if store.missing > 0 || store.result.limited || store.viewingSaved
                    || plan.picked(store.db).contains(where: { $0.warning != nil })
                {
                    status(plan)
                }
                let events = Meeting.placements(plan, store.db, store.week)
                if store.mode == 0 {
                    WeekGrid(
                        events: events, blocked: store.config.rules.blocked, week: store.week, alwaysWeekend: weekend,
                        restDays: plan.stats.restDays(store.config.rules)
                    ) {
                        store.panel = .edit(store.groups[$0].code)
                    }
                } else {
                    MeetingList(store: store, events: events)
                }
                bottomBar(plan)
            } else {
                Spacer()
                VStack(spacing: 15) {
                    ProgressView()
                    Text(store.isDeep ? "正在深入搜索…" : "正在安排课程…").foregroundStyle(.secondary)
                    if store.isDeep { Button("停止并显示当前结果") { store.stopSearch() }.buttonStyle(.glass) }
                }.frame(maxWidth: .infinity)
                Spacer()
            }
        }.padding(.horizontal, 22).padding(.top, 13).padding(.bottom, 17)
    }
    private func topBar(_ plan: Plan) -> some View {
        // NSMenu may request old rows even after a recalculation has cleared the results.
        let choices = store.result.plans
        let restored = store.restored
        let rules = store.config.rules
        let catalog = store.db
        return HStack(spacing: 12) {
            HStack(spacing: 6) {
                Button {
                    store.select(store.active - 1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.glass).disabled(store.active == 0).help("上一套方案")
                Menu {
                    Picker(
                        "与方案 1 相比（全学期）",
                        selection: Binding(get: { store.plan?.key ?? plan.key }, set: { store.select(key: $0) })
                    ) {
                        ForEach(Array(choices.enumerated()), id: \.element.key) { i, p in
                            let title = restored && i == choices.count - 1 ? "上次方案" : "方案 \(i+1)"
                            let change = PlanDifference(p, from: choices.first, catalog: catalog)
                            Text("\(title)  ·  \(p.loss) 分  ·  \(p.stats.summary(rules))  ·  \(change.brief)")
                                .tag(p.key)
                        }
                    }.pickerStyle(.inline)
                } label: {
                    Text(
                        store.viewingSaved
                            ? "上次方案" : "方案 \(store.active+1) / \(store.result.plans.count - (store.restored ? 1 : 0))"
                    ).monospacedDigit().fontWeight(.semibold)
                }.fixedSize().controlSize(.large).help("切换方案，菜单中的差异均与方案 1 比较")
                Button {
                    store.select(store.active + 1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(.glass).disabled(store.active + 1 == store.result.plans.count).help("下一套方案")
            }
            Button("对比方案") { store.panel = .compare }.buttonStyle(.link).help("对比所有方案  ⌘K")
            Button {
                store.toggleStar()
            } label: {
                Image(systemName: store.favorite ? "heart.fill" : "heart").font(.title3)
                    .foregroundStyle(store.favorite ? Color.pink : Color.secondary)
            }.buttonStyle(.plain).help(store.favorite ? "取消收藏" : "收藏本方案").disabled(plan.count == 0)
            Spacer()
            Text("\(plan.count)/\(store.groups.count) 门  ·  \(numberText(plan.credits)) 学分")
                .font(.headline).monospacedDigit()
            Divider().frame(height: 16)
            Menu {
                Picker("教学周", selection: $store.week) {
                    Text("全学期").tag(0)
                    ForEach(1...16, id: \.self) { Text("第 \($0) 周").tag($0) }
                }.pickerStyle(.inline)
                Divider()
                Toggle("始终显示周末", isOn: $weekend)
            } label: {
                Text(store.week == 0 ? "全学期" : "第 \(store.week) 周").frame(minWidth: 66)
            }.fixedSize().controlSize(.large)
        }
    }

    private func status(_ plan: Plan) -> some View {
        let title = [
            plan.incomplete(store.config) ? "必选或锁班未满足" : nil,
            store.missing > 0 ? "\(store.missing) 门未排入" : nil,
            store.result.limited ? "搜索时间已到或已中止，结果可能并非最优" : nil,
            store.viewingSaved ? "已保留上次选中的班级组合" : nil,
            plan.picked(store.db).contains(where: { $0.warning != nil }) ? "需核对资格或余量" : nil,
        ].compactMap { $0 }.joined(separator: " · ")
        return Button {
            if store.viewingSaved { store.select(0) } else { store.panel = .review }
        } label: {
            HStack {
                Label(
                    title, systemImage: store.viewingSaved ? "clock.arrow.circlepath" : "exclamationmark.triangle.fill"
                ).lineLimit(2)
                Spacer()
                Text(store.viewingSaved ? "查看首套推荐" : "查看原因")
                Image(systemName: "chevron.right")
            }.font(.callout).padding(.horizontal, 12).padding(.vertical, 8)
                .background(
                    (store.viewingSaved ? Color.accentColor : Color.orange).opacity(0.13), in: .rect(cornerRadius: 9))
        }.buttonStyle(.plain)
    }

    private func bottomBar(_ p: Plan) -> some View {
        let load = p.stats.weekly
        let isTerm = store.week == 0
        return HStack(spacing: 16) {
            Button {
                store.panel = .review
            } label: {
                Label("详情 · \(p.loss) 分", systemImage: "chart.bar.xaxis")
            }.buttonStyle(.link)
                .help("查看逐周安排、选班依据和代价明细。时间 \(p.timeLoss) 分，选班 \(p.preferenceLoss) 分，越低越好。")
            Divider().frame(height: 16)
            HStack(spacing: 14) {
                Text(isTerm ? "每周最多" : "第 \(store.week) 周")
                Label("早八 \(isTerm ? load.maxEarly : load.early(store.week)) 天", systemImage: "sunrise")
                Label("晚课 \(isTerm ? load.maxLate : load.late(store.week)) 天", systemImage: "moon.stars")
                if isTerm {
                    ViewThatFits(in: .horizontal) {
                        Text("·  " + p.stats.summary(store.config.rules)).lineLimit(1).fixedSize()
                        EmptyView()
                    }
                }
            }.font(.callout).foregroundStyle(.secondary).monospacedDigit()
                .help("全学期早八 \(p.stats.early) 天、晚课 \(p.stats.late) 天、空档 \(p.stats.gaps) 节。点击详情查看每周数据。")
            Spacer(minLength: 4)
            Menu {
                Button("深入搜索（30 秒）") { store.calculate(deep: true) }
                Button("完整搜索（不限时）") { store.calculate(unlimited: true) }
            } label: {
                Label("智能排课", systemImage: "sparkles").font(.headline)
            } primaryAction: {
                store.calculate(deep: store.result.limited)
            }
            .fixedSize().controlSize(.large).buttonStyle(.glassProminent)
            .help("按当前规则重新计算。展开可选择深入或完整搜索。")
        }
    }
}

struct MeetingList: View {
    let store: Planner
    let events: [Meeting]
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(store.groups.indices, id: \.self) { i in
                    let selected = store.selected(i)
                    let meetings = events.filter { $0.index == i }
                    if !meetings.isEmpty || selected == nil {
                        Button {
                            store.panel = .edit(store.groups[i].code)
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                CourseIcon(name: store.db.course(store.groups[i].code).name, index: i)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(selected?.title ?? store.db.course(store.groups[i].code).name).font(.headline)
                                    if let row = selected {
                                        Text(
                                            "\(row.code) · \(numberText(row.credits)) 学分 · \(row.lang) · \(row.teachers) · \(row.availability)"
                                        )
                                        .foregroundStyle(.secondary)
                                        ForEach(meetings) { m in
                                            ForEach(m.slots, id: \.self) { t in
                                                Text(
                                                    [t.timing, t.weeks, t.room, t.task, t.teacher].filter {
                                                        !$0.isEmpty
                                                    }.joined(separator: "   "))
                                            }
                                        }
                                        if !row.note.isEmpty {
                                            Text(row.note).font(.callout).foregroundStyle(.secondary)
                                        }
                                    }
                                    let info = store.preferenceInfo(i)
                                    if !info.isEmpty {
                                        Text(info).font(.callout).foregroundStyle(
                                            selected == nil ? Color.orange : .accentColor)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }.padding(12).background(.quaternary.opacity(0.38), in: .rect(cornerRadius: 12))
                        }.buttonStyle(.plain)
                    }
                }
                if events.isEmpty && store.missing == 0 { Text("本周无课").foregroundStyle(.secondary) }
            }
        }
    }
}
