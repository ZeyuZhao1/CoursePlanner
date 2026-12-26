import Foundation

struct TimeOrder: Comparable {
    let loss, subs, gaps, days, load: Int
    init(_ stats: Stats, _ loss: Int, _ subs: Int) {
        self.loss = loss
        self.subs = subs
        gaps = stats.gaps
        days = stats.days
        load = stats.load
    }
    static func < (a: Self, b: Self) -> Bool {
        (a.loss, a.subs, a.gaps, a.days, a.load) < (b.loss, b.subs, b.gaps, b.days, b.load)
    }
}

struct Plan: Equatable, Sendable {
    let ids: [Int?]
    let credits: Double
    let stats: Stats
    let loss: Int
    let substitutions: Int
    var preferenceLoss = 0
    var timeLoss: Int { loss - preferenceLoss }
    var count: Int { ids.compactMap { $0 }.count }
    var key: String { ids.compactMap { $0 }.sorted().map(String.init).joined(separator: ",") }
    var order: TimeOrder { TimeOrder(stats, loss, substitutions) }
    func ahead(of right: Plan) -> Bool { order < right.order }
    func picked(_ catalog: Catalog) -> [Offering] { ids.compactMap { $0.map { catalog.sections[$0] } } }
    func incomplete(_ config: Config) -> Bool {
        zip(ids, config.groups).contains { $0 == nil && $1.required }
    }
    static func checked(_ ids: [Int?], config: Config, catalog: Catalog) -> Plan? {
        guard ids.count == config.groups.count else { return nil }
        var calendar = [UInt16](repeating: 0, count: 112)
        var credits = 0.0
        var subs = 0
        var penalty = 0
        for (g, id) in zip(config.groups, ids) {
            guard let id else { continue }
            guard catalog.sections.indices.contains(id) else { return nil }
            let s = catalog.sections[id]
            guard g.codes.contains(s.code), g.unavailable(s, rules: config.rules) == nil else { return nil }
            credits += s.credits
            penalty += g.penalty(s, rules: config.rules)
            if g.code != s.code { subs += 1 }
            for slot in s.slots {
                let mask = slot.mask
                for w in 0..<16 where mask & (1 << w) != 0 {
                    let d = slot.day * 16 + w
                    if calendar[d] & slot.periods != 0 { return nil }
                    calendar[d] |= slot.periods
                }
            }
        }
        guard credits <= (config.rules.cap ?? .infinity) else { return nil }
        let stats = Stats.measure(calendar)
        guard config.rules.weekly.allows(stats.weekly) else { return nil }
        return Plan(
            ids: ids, credits: credits, stats: stats, loss: TimeWeights(config.rules).cost(stats) + penalty,
            substitutions: subs, preferenceLoss: penalty)
    }
}

// Compare profiles, not identifiers. Among identical profiles a single
// representative is enough. Retain the identity of free weekdays.
enum Tradeoffs {
    static func frontier(_ plans: [Plan], rules: Rules) -> [Int] {
        let preferences = rules.preferredDays
        var profiles: [[Int]] = []
        for p in plans {
            let s = p.stats
            var v = [
                p.loss, p.timeLoss, p.preferenceLoss, p.substitutions, s.early, s.late, s.gaps, s.days, s.load,
                s.weekend, s.weekly.maxEarly, s.weekly.maxLate,
            ]
            for d in 0..<5 { v.append(s.dayHits[d] == 0 ? 0 : 1) }
            for d in preferences { v.append(s.dayHits[d]) }
            if (rules.freeWeekday ?? 0) > 0 { v.append(s.dayHits[s.lightest]) }
            profiles.append(v)
        }
        var indices: [Int] = []
        func dominates(_ a: Int, _ b: Int) -> Bool {
            var better = false
            for k in profiles[a].indices {
                if profiles[a][k] > profiles[b][k] { return false }
                if profiles[a][k] < profiles[b][k] { better = true }
            }
            return better || a < b
        }
        for i in plans.indices {
            if indices.contains(where: { dominates($0, i) }) { continue }
            indices.removeAll { dominates(i, $0) }
            indices.append(i)
        }
        return indices
    }
}

struct Solutions: Sendable {
    var plans: [Plan] = []
    var limited = false
    var nodes = 0
    var millis = 0
    var evaluated = 0
    var cut = 0
    var timePatterns = 0
    var rhythmCount = 0
    var layoutCount = 0
    var optionCount = 0
    var discovered: Set<TopPick> = []
}
