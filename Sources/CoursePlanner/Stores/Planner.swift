import Foundation
import Observation

enum Panel: Identifiable {
    case add
    case edit(String)
    case rules, compare, saved, review
    var id: String {
        switch self {
        case .add: "add"
        case .edit(let code): "edit" + code
        case .rules: "rules"
        case .compare: "compare"
        case .saved: "saved"
        case .review: "review"
        }
    }
}

@MainActor @Observable
final class Planner {
    let db: Catalog
    private(set) var archive: Archive
    private(set) var result = Solutions()
    private(set) var busy = false
    private(set) var history: [Archive] = []
    private(set) var restored = false
    private(set) var isDeep = false
    private(set) var saveFailed = false
    var panel: Panel?
    var message: String?
    var week = 0
    var mode = 0
    @ObservationIgnored private var task: Task<Solutions, Never>?
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var location: URL?
    var config: Config { archive.config }
    var groups: [Group] { archive.config.groups }
    var active: Int { archive.active }
    var plan: Plan? { result.plans.indices.contains(active) ? result.plans[active] : nil }
    var favorite: Bool { archive.stars.contains { $0.key == plan?.key } }
    var viewingSaved: Bool { restored && active == result.plans.count - 1 }
    var missing: Int { groups.count - (plan?.count ?? 0) }

    init(db: Catalog, location: URL?) {
        self.db = db
        self.location = location
        archive = Archive(catalogID: db.identifier)
        if let location, FileManager.default.fileExists(atPath: location.path) {
            do { archive = try Archive.load(Data(contentsOf: location), catalog: db) } catch {
                self.location = nil
                saveFailed = true
                message = "未能读取上次设置。原文件已保留，本次请使用导出备份保存。\(error.localizedDescription)"
            }
        }
        calculate(keepChoice: true)
    }
    func save() {
        guard let location else { return }
        do {
            try FileManager.default.createDirectory(
                at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try archive.data().write(to: location, options: .atomic)
            saveFailed = false
        } catch {
            saveFailed = true
            message = "无法自动保存，请导出备份。\(error.localizedDescription)"
        }
    }
    func apply(_ config: Config) {
        guard config != self.config else { return }
        var new = archive
        new.config = config
        new.active = 0
        new.chosen = nil
        replace(new)
    }
    func replace(_ new: Archive) {
        guard new != archive else { return }
        remember()
        archive = new
        save()
        calculate(keepChoice: true)
    }
    func remember() {
        history.append(archive)
        if history.count > 36 { history.removeFirst() }
    }
    func undo() {
        guard let last = history.popLast() else { return }
        archive = last
        save()
        calculate(keepChoice: true)
    }
    func update(_ group: Group) {
        var c = config
        guard let i = c.groups.firstIndex(where: { $0.code == group.code }) else { return }
        c.groups[i] = group
        c.groups.removeAll { group.alt.contains($0.code) }
        apply(c)
    }
    func remove(_ code: String) {
        var c = config
        c.groups.removeAll { $0.code == code }
        apply(c)
    }
    func select(key: String) {
        guard !busy, let index = result.plans.firstIndex(where: { $0.key == key }) else { return }
        select(index)
    }
    func select(_ index: Int) {
        guard result.plans.indices.contains(index) else { return }
        archive.active = index
        archive.chosen = plan?.key
        save()
    }
    func toggleStar() {
        guard let plan, plan.count > 0 else { return }
        remember()
        if favorite {
            archive.stars.removeAll { $0.key == plan.key }
        } else {
            archive.stars.insert(
                Bookmark(
                    config: config, active: active, key: plan.key, titles: plan.picked(db).map(\.title),
                    credits: plan.credits), at: 0)
        }
        save()
    }
    func deleteStar(_ star: Bookmark) {
        remember()
        archive.stars.removeAll { $0.key == star.key }
        save()
    }
    func restore(_ star: Bookmark) {
        var file = archive
        file.config = star.config
        file.active = star.active
        file.chosen = star.key
        replace(file)
    }
    func stopSearch() { task?.cancel() }
    func calculate(deep: Bool = false, unlimited: Bool = false, keepChoice: Bool = false) {
        task?.cancel()
        revision += 1
        let token = revision
        let config = config
        let db = db
        let requested = keepChoice ? archive.chosen : nil
        let index = keepChoice ? active : 0
        busy = true
        isDeep = deep || unlimited
        restored = false
        result = Solutions()
        let worker = Task.detached(priority: .userInitiated) {
            Solver(config, catalog: db, seconds: unlimited ? nil : (deep ? 30 : 2.5)).solve()
        }
        task = worker
        Task { [weak self] in
            let found = await worker.value
            guard let self, revision == token else { return }
            result = found
            var next = min(index, max(0, found.plans.count - 1))
            if let key = requested {
                if let idx = found.plans.firstIndex(where: { $0.key == key }) {
                    next = idx
                } else if let saved = archive.plan(for: key, catalog: db) {
                    result.plans.append(saved)
                    restored = true
                    next = result.plans.count - 1
                }
            }
            busy = false
            task = nil
            select(next)
        }
    }
    func selected(_ i: Int) -> Offering? {
        guard let plan, plan.ids.indices.contains(i), let id = plan.ids[i] else { return nil }
        return db.sections[id]
    }
    func reason(_ i: Int, for candidates: [Offering]? = nil) -> String {
        let g = groups[i]
        let all = candidates ?? db.all(g)
        let allowed = all.filter { g.lock == nil || $0.id == g.lock }
        if allowed.isEmpty { return "已锁定其他教学班" }
        let timed = allowed.filter { !$0.slots.isEmpty }
        if timed.isEmpty { return "没有公布上课时间，可添加替代课" }
        let eligible = timed.filter { $0.warning == nil || $0.id == g.lock }
        if eligible.isEmpty { return "需核对选课限制或余量，确认后可锁定班级" }
        let usable = eligible.filter { $0.id == g.lock || (!g.omit.contains($0.id) && !g.prefs.excludes($0)) }
        if usable.isEmpty { return "符合条件的班级均被排除，请调整偏好" }
        let unblocked = usable.filter { g.unavailable($0, rules: config.rules) == nil }
        if unblocked.isEmpty {
            let global = usable.allSatisfy { row in row.occupancy.contains { config.rules.blocked.contains($0.cell) } }
            let local = usable.allSatisfy { g.forbids($0) }
            let name = global ? "全局禁排" : (local ? "本课禁排" : "全局或本课禁排")
            let times = Set(
                usable.flatMap { row in
                    row.slots.filter { slot in
                        slot.cells.contains { cell in
                            config.rules.blocked.contains(cell) || g[scope: "*"].contains(cell)
                                || g[scope: row.code].contains(cell)
                        }
                    }.map(\.timing)
                }
            ).sorted()
            return "与\(name)冲突" + (times.isEmpty ? "" : " · " + times.prefix(2).joined(separator: "、"))
        }
        let others = groups.indices.filter { $0 != i }.compactMap { selected($0) }
        let credits = others.reduce(0.0) { $0 + $1.credits }
        let fitting = unblocked.filter { credits + $0.credits <= (config.rules.cap ?? .infinity) }
        if fitting.isEmpty { return "加入后超过学分上限" }
        let nonconflicting = fitting.filter { item in !others.contains { $0.overlaps(item) } }
        if nonconflicting.isEmpty {
            let conflict = others.filter { item in fitting.contains { $0.overlaps(item) } }
            return "与" + conflict.map(\.name).joined(separator: "、") + "的上课时间冲突"
        }
        if config.rules.weekly.active {
            let load = WeeklyLoad(others)
            let violations = nonconflicting.compactMap { config.rules.weekly.violation(load.adding(WeeklyLoad([$0]))) }
            if violations.count == nonconflicting.count, let reason = violations.first {
                return Set(violations).count == 1 ? "加入后" + reason : "可用班级均会超过每周上限，例如" + reason
            }
        }
        return result.limited || viewingSaved ? "当前方案未选中，可重新搜索" : "同级偏好和其他课程需一起权衡"
    }
    func missingPickReason(_ pick: TopPick, index: Int) -> String {
        let group = groups[index]
        let matching = db.all(group).filter { group.picks($0).contains(pick) }
        if matching.allSatisfy({ group.unavailable($0, rules: config.rules) != nil }) {
            return reason(index, for: matching)
        }
        if result.discovered.contains(pick) { return "有可行搭配，建议增加方案数量" }
        if result.limited { return "搜索尚未完成，可尝试完整搜索" }
        if config.rules.style == .ranked { return "当前分数排名未收录，可切换到综合推荐" }
        if config.rules.isStrict { return "无法同时满足当前排入门数和严格选班顺序" }
        if config.rules.weekly.active {
            let detail = reason(index, for: matching)
            if detail.contains("上限") { return detail }
        }
        return "在当前规则下，无法保持各优先级的排入门数"
    }
    func preferenceInfo(_ i: Int) -> String {
        let g = groups[i]
        guard let o = selected(i) else { return reason(i) }
        if g.lock != nil { return "已锁定 \(o.shortTitle)" }
        let pref = g.prefs
        let rank = pref.rank(o)
        var parts: [String] = []
        if let sport = o.sport, rank.sport > 0 { parts.append(rankName(rank.sport) + " · " + sport) }
        if rank.section > 0 { parts.append(rankName(rank.section) + "教学班") }
        if rank.teacher > 0 { parts.append(rankName(rank.teacher) + "老师") }
        if o.code != g.code { parts.append("替代 " + g.code) }
        if let choice = pref.courses[o.code], choice > 0 { parts.append(rankName(choice) + "课程 " + o.code) }
        if !config.rules.isStrict {
            let cost = g.penalty(o, rules: config.rules)
            if cost > 0 { parts.append("选班代价 \(cost) 分，已与时间一起加权") }
            return parts.joined(separator: "  ·  ")
        }
        let best = PreferenceScore(o, pref, groups.count)
        let better = db.all(g).filter { !pref.excludes($0) && PreferenceScore($0, pref, groups.count) > best }
        if !better.isEmpty {
            let names = Set(better.compactMap(\.sport)).sorted().joined(separator: "、")
            parts.append((names.isEmpty || names == o.sport ? "更优先的班级" : names) + "未排入，" + reason(i, for: better))
        }
        return parts.joined(separator: "  ·  ")
    }
}
