import Foundation

// One bit per actual date, so a move on an odd week has half the weight
// of a move on every week. AM, PM, early starts and evenings are independent.
struct Rhythm: Hashable {
    let am, pm, early, late: Dates
    var days: Dates { am | pm | late }

    func distance(to b: Rhythm) -> Double {
        let blocks =
            (am ^ b.am).nonzeroBitCount + (pm ^ b.pm).nonzeroBitCount
            + (late ^ b.late).nonzeroBitCount + (early ^ b.early).nonzeroBitCount
        let scale =
            (am | b.am).nonzeroBitCount + (pm | b.pm).nonzeroBitCount
            + (late | b.late).nonzeroBitCount + (early | b.early).nonzeroBitCount
        let attendance = Double((days ^ b.days).nonzeroBitCount) / Double(max(1, (days | b.days).nonzeroBitCount))
        return 0.7 * Double(blocks) / Double(max(1, scale)) + 0.3 * attendance
    }
}

private struct Identity: Hashable {
    let code: String
    let sport: String?
    let teachers: [String]
    init(_ row: Offering) {
        code = row.code
        sport = row.sport
        teachers = Set(row.people).sorted()
    }
}

extension Solutions {
    // Count what the user actually receives, including assignments that swap
    // two courses without changing any occupied cells. No hashes as identities.
    mutating func measureDiversity(_ catalog: Catalog) {
        var calendars = Set<[UInt16]>()
        var layouts = Set<[[Occupancy]]>()
        var options = Set<[Identity?]>()
        var rhythms = Set<Rhythm>()
        for plan in plans {
            var calendar = [UInt16](repeating: 0, count: 112)
            var am: Dates = 0
            var pm: Dates = 0
            let rows = plan.ids.map { $0.map { catalog.sections[$0] } }
            for case let row? in rows {
                for cell in row.occupancy {
                    let day = cell.cell / 11
                    let period = cell.cell % 11
                    let occupied = Dates(cell.weeks) << (16 * day)
                    if period < 4 { am |= occupied } else if period < 8 { pm |= occupied }
                    var weeks = cell.weeks
                    while weeks != 0 {
                        calendar[16 * day + weeks.trailingZeroBitCount] |= 1 << period
                        weeks &= weeks - 1
                    }
                }
            }
            calendars.insert(calendar)
            layouts.insert(rows.map { $0?.occupancy ?? [] })
            options.insert(rows.map { $0.map(Identity.init) })
            rhythms.insert(Rhythm(am: am, pm: pm, early: plan.stats.weekly.mornings, late: plan.stats.weekly.evenings))
        }
        timePatterns = calendars.count
        rhythmCount = rhythms.count
        layoutCount = layouts.count
        optionCount = options.count
    }
}

// Intern actual times and option identities once, outside the pairwise loop.
struct Fingerprint {
    let layout, options, courses, sports: [Int]
    let metrics: [Int]
    let units: Int

    init(_ c: Candidate, _ index: inout FeatureIndex, _ catalog: Catalog) {
        var times = [Int]()
        var identities = [Int]()
        var codes = [Int]()
        var projects = [Int]()
        for id in c.plan.ids {
            let f = index.features(id, catalog)
            times.append(f.layout)
            identities.append(f.option)
            codes.append(f.code)
            projects.append(f.sport)
        }
        layout = times
        options = identities
        courses = codes
        sports = projects
        let s = c.plan.stats
        metrics = [s.days, s.early, s.late, s.gaps, s.weekend, s.weekly.maxEarly, s.weekly.maxLate]
        units = c.calendar.reduce(0) { $0 + $1.nonzeroBitCount }
    }
    func distance(from a: Candidate, to b: Candidate, _ other: Fingerprint) -> Double {
        var slots = 0
        for i in a.calendar.indices { slots += (a.calendar[i] ^ b.calendar[i]).nonzeroBitCount }
        var moved = 0
        var different = 0
        for i in layout.indices {
            if layout[i] != other.layout[i] { moved += 1 }
            if options[i] != other.options[i] { different += 1 }
        }
        let n = Double(max(1, a.plan.count))
        let exact = Double(slots) / Double(max(1, units + other.units))
        return 0.35 * a.rhythm.distance(to: b.rhythm) + 0.30 * exact
            + (0.20 * Double(moved) + 0.15 * Double(different)) / n
    }
}

struct FeatureIndex {
    struct Features {
        let layout, option, code, sport: Int
    }
    private var times = [[Occupancy]: Int]()
    private var identities = [Identity: Int]()
    private var codes = [String: Int]()
    private var sports = [String: Int]()
    private var cache = [Int: Features]()

    mutating func features(_ id: Int?, _ catalog: Catalog) -> Features {
        guard let id else { return Features(layout: -1, option: -1, code: -1, sport: -1) }
        if let f = cache[id] { return f }
        let row = catalog.sections[id]
        let identity = Identity(row)
        func token<T>(_ key: T, _ dict: inout [T: Int]) -> Int where T: Hashable {
            if let value = dict[key] { return value }
            let value = dict.count
            dict[key] = value
            return value
        }
        let f = Features(
            layout: token(row.occupancy, &times), option: token(identity, &identities),
            code: token(row.code, &codes), sport: row.sport.map { token($0, &sports) } ?? -1)
        cache[id] = f
        return f
    }
}

// A section can match several top choices at once. If a greedy cover misses
// some when K is tight, search unions of signatures, not the cartesian product
// of all schedules. Preserve the best known cover if the work budget runs out.
enum FirstChoiceCover {
    private struct Bundle {
        let picks: Set<Int>
        let cost: Int
    }
    private struct Cover {
        var picks: Set<Int> = []
        var slots: [Int] = []
        var cost = 0
        func adding(_ bundle: Bundle, at index: Int) -> Cover {
            Cover(picks: picks.union(bundle.picks), slots: slots + [index], cost: cost + bundle.cost)
        }
        func beats(_ other: Cover) -> Bool {
            (-picks.count, slots.count, cost) < (-other.picks.count, other.slots.count, other.cost)
        }
    }
    static func reserve(_ candidates: [Candidate], seats: Int) -> [Set<Int>] {
        guard seats > 0, let first = candidates.first else { return [] }
        let already = Set(first.picks)
        var seen = Set<Set<Int>>()
        var all = Set<Int>()
        var bundles = [Bundle]()
        // Candidates are in stable merit order. Retain only the lowest cost per signature.
        for candidate in candidates.dropFirst() where !candidate.picks.isEmpty {
            let gain = Set(candidate.picks).subtracting(already)
            if gain.isEmpty || !seen.insert(gain).inserted { continue }
            all.formUnion(gain)
            bundles.append(Bundle(picks: gain, cost: candidate.plan.loss - first.plan.loss))
        }
        // For independent singletons any distinct K picks are equally good.
        // Let the selector choose which ones by score and schedule diversity.
        if bundles.allSatisfy({ $0.picks.count == 1 }) { return bundles.map(\.picks) }
        var best = Cover()
        while best.slots.count < seats && best.picks != all {
            var next = best
            for (i, b) in bundles.enumerated() {
                let count = b.picks.reduce(0) { $0 + (best.picks.contains($1) ? 0 : 1) }
                if count > next.picks.count - best.picks.count { next = best.adding(b, at: i) }
            }
            guard next.picks.count > best.picks.count else { break }
            best = next
        }
        if best.picks != all && bundles.contains(where: { $0.picks.count > 1 }) {
            var states = [Cover()]
            var position = [Set<Int>: Int]()
            var budget = 50_000
            outer: for (i, b) in bundles.enumerated() {
                for j in (0..<states.count).reversed() where states[j].slots.count < seats {
                    budget -= 1
                    if budget <= 0 || Task.isCancelled { break outer }
                    if b.picks.isSubset(of: states[j].picks) { continue }
                    let next = states[j].adding(b, at: i)
                    if next.beats(best) { best = next }
                    if next.slots.count == seats { continue }
                    if let k = position[next.picks] {
                        if next.beats(states[k]) { states[k] = next }
                    } else {
                        position[next.picks] = states.count
                        states.append(next)
                    }
                }
            }
        }
        return best.slots.map { bundles[$0].picks }
    }
}
