import Foundation

// Strict mode appends rank histograms per tier. Weighted mode only uses the coverage counts.
// Each component is a rank-maximal histogram encoded in base groupCount+1.
// Thus no number of lower ranked choices can outweigh a single higher one.
struct PreferenceScore: Comparable, Sendable {
    let sport: Int, section: Int, teacher: Int, course: Int
    static func < (a: Self, b: Self) -> Bool {
        (a.sport, a.section, a.teacher, a.course) < (b.sport, b.section, b.teacher, b.course)
    }
    init(_ o: Offering, _ prefs: Preferences, _ groupCount: Int, strict: Bool = true) {
        guard strict else {
            sport = 0
            section = 0
            teacher = 0
            course = 0
            return
        }
        let r = prefs.rank(o)
        let b = groupCount + 1
        let b2 = b * b
        let weight = [0, b2 * b2, b2 * b, b2, b, 1]
        sport = weight[max(r.sport, 0)]
        section = weight[max(r.section, 0)]
        teacher = weight[max(r.teacher, 0)]
        course = weight[max(prefs.courses[o.code] ?? 0, 0)]
    }
    func add(to scores: inout [Int], tier: Int, sign: Int = 1) {
        scores[tier] += sign
        let base = 5 + 4 * tier
        scores[base] += sign * sport
        scores[base + 1] += sign * section
        scores[base + 2] += sign * teacher
        scores[base + 3] += sign * course
    }
}

private struct Footprint: Hashable {
    let code: String
    let credits: Double
    let occupancy: [Occupancy]
    let picks: [Int]
}

struct Option {
    let id: Int
    let credits: Double
    let other: Int
    let merit: PreferenceScore
    let dates: Dates, late: Dates, mornings: Dates
    let am, pm: Dates
    let early, load, cost, penalty: Int
    let picks: [Int]
    let periods: [(day: Int, bits: UInt16)]
    var peers: [Int] = []

    init(_ row: Offering, group: Group, count: Int, weights: TimeWeights, rules: Rules, picks: [Int]) {
        id = row.id
        credits = row.credits
        other = row.code == group.code ? 0 : 1
        merit = PreferenceScore(row, group.prefs, count, strict: rules.isStrict)
        self.picks = picks
        penalty = group.penalty(row, rules: rules)
        var calendar = [UInt16](repeating: 0, count: 112)
        var days: Dates = 0
        var nights: Dates = 0
        var beforeNoon: Dates = 0
        var afternoon: Dates = 0
        for t in row.slots {
            let mask = t.mask
            let occupied = Dates(mask) << (16 * t.day)
            days |= occupied
            if t.end >= 9 { nights |= occupied }
            if t.start <= 4 { beforeNoon |= occupied }
            if t.start <= 8 && t.end >= 5 { afternoon |= occupied }
            for w in 0..<16 where mask & (1 << w) != 0 { calendar[16 * t.day + w] |= t.periods }
        }
        am = beforeNoon
        pm = afternoon
        dates = days
        late = nights
        periods = calendar.enumerated().compactMap { $0.element == 0 ? nil : ($0.offset, $0.element) }
        let stats = Stats.measure(calendar)
        mornings = stats.weekly.mornings
        early = stats.early
        load = stats.load
        cost = weights.cost(stats) + penalty
    }

    func ahead(_ rhs: Option) -> Bool {
        if merit != rhs.merit { return merit > rhs.merit }
        return (cost, other, id) < (rhs.cost, rhs.other, rhs.id)
    }
}

struct Job {
    let tier: Int
    let words: Range<Int>
    let maxCredit: Double
}

struct Removal {
    let word: Int
    let mask: UInt64
}

// A course owns one or more 64-bit words. Each set bit denotes a valid option.
// Precompute sparse, week-aware conflict masks once. There is no 64-section limit.
struct Domains {
    var jobs: [Job] = []
    var options: [Option] = []
    var removals: [[Removal]] = []
    var initial: [UInt64] = []
    var offset: [Int] = []
    var peers: [Int: [Int]] = [:]
    var pickIDs: [TopPick: Int] = [:]
    var possible = [UInt16](repeating: 0, count: 112)

    init(_ config: Config, _ catalog: Catalog, _ weights: TimeWeights, diversify: Bool) {
        var indices: [TopPick: Int] = [:]
        var location: [(word: Int, bit: UInt64, job: Int)] = []
        for (index, group) in config.groups.enumerated() {
            var unique: [Footprint: Option] = [:]
            for row in catalog.all(group) where group.unavailable(row, rules: config.rules) == nil {
                if let cap = config.rules.cap, row.credits > cap { continue }
                let tags: [Int] =
                    diversify
                    ? Set(
                        group.picks(row).map { pick -> Int in
                            if let index = indices[pick] { return index }
                            let index = indices.count
                            indices[pick] = index
                            return index
                        }
                    ).sorted() : []
                let op = Option(
                    row, group: group, count: config.groups.count, weights: weights, rules: config.rules, picks: tags)
                if config.rules.weekly.active
                    && !config.rules.weekly.allows(WeeklyLoad(mornings: op.mornings, evenings: op.late))
                {
                    continue
                }
                let key = Footprint(code: row.code, credits: row.credits, occupancy: row.occupancy, picks: tags)
                if let old = unique[key] {
                    if old.merit == op.merit && old.penalty == op.penalty {
                        unique[key]!.peers.append(op.id)
                        continue
                    }
                    if old.ahead(op) { continue }
                }
                unique[key] = op
            }
            let begin = initial.count
            let rows = unique.values.sorted { $0.ahead($1) }
            for (local, option) in rows.enumerated() {
                if local % 64 == 0 {
                    initial.append(0)
                    offset.append(options.count)
                }
                let word = initial.count - 1
                let bit = UInt64(1) << (local % 64)
                initial[word] |= bit
                location.append((word, bit, index))
                if !option.peers.isEmpty { peers[option.id] = option.peers }
                for t in option.periods { possible[t.day] |= t.bits }
                options.append(option)
            }
            jobs.append(Job(tier: group.tier, words: begin..<initial.count, maxCredit: rows.map(\.credits).max() ?? 0))
        }
        pickIDs = indices
        var used = [[(option: Int, weeks: UInt16)]](repeating: [], count: 77)
        var conflicts = [[Int: UInt64]](repeating: [:], count: options.count)
        for (a, option) in options.enumerated() {
            let here = location[a]
            for t in catalog.sections[option.id].occupancy {
                for (b, weeks) in used[t.cell] where weeks & t.weeks != 0 {
                    let there = location[b]
                    if here.job == there.job { continue }
                    conflicts[a][there.word, default: 0] |= there.bit
                    conflicts[b][here.word, default: 0] |= here.bit
                }
                used[t.cell].append((a, t.weeks))
            }
        }
        removals = conflicts.map { row in
            row.keys.sorted().map { Removal(word: $0, mask: row[$0]!) }
        }
    }
}
