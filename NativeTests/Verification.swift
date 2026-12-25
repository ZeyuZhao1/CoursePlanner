import Foundation
import Testing

@testable import CoursePlanner

private struct RNG {
    var seed: UInt64 = 86571
    mutating func roll(_ n: Int) -> Int {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int(seed >> 33) % n
    }
}

// Independent reference: enumerate each section and the empty choice, do no
// footprint merging, and compare explicit (non-encoded) rank histograms.
private func referenceMerit(_ p: Plan, _ c: Config) -> [Int] {
    var v = [Int](repeating: 0, count: 105)
    var cost = 0
    for (g, id) in zip(c.groups, p.ids) {
        guard let id else { continue }
        let tier = g.lock == nil ? g.priority + 1 : 0
        v[tier] += 1
        let row = db.sections[id]
        let s = row.sport.flatMap { g.prefs.sports[$0] } ?? 0
        let t = row.people.compactMap { g.prefs.teachers[$0] }.min() ?? 0
        let ranks = [s, g.prefs.classes[id] ?? 0, t, g.prefs.courses[row.code] ?? 0]
        if c.rules.isStrict {
            for (k, n) in ranks.enumerated() where n > 0 {
                v[5 + tier * 20 + k * 5 + n - 1] += 1
            }
        } else if g.lock == nil {
            let last = [
                g.prefs.sports.values.max(), g.prefs.classes.values.max(), g.prefs.teachers.values.max(),
                g.prefs.courses.values.max(),
            ]
            for (k, kind) in [ChoiceKind.sport, .section, .teacher, .course].enumerated() {
                let steps = ranks[k] > 0 ? ranks[k] - 1 : max(0, last[k] ?? 0)
                let applied =
                    g.localWeights?[row.code]?[kind.rawValue] ?? g.localWeights?["*"]?[kind.rawValue]
                    ?? c.rules[choice: kind]
                cost += 16 * applied * steps
            }
        }
    }
    // Compute weighted cost directly, independently of the solver's masks and
    // lower bounds. Compare all tie breakers as well as the primary objective.
    let s = p.stats
    for (g, n) in [
        (Goal.early, s.early), (.late, s.late), (.days, s.days), (.weekend, s.weekend), (.balance, s.load),
        (.gaps, s.gaps),
    ] {
        cost += n * c.rules[g]
    }
    var counts = [Int](repeating: 0, count: 7)
    for row in p.picked(db) {
        for t in row.slots { counts[t.day] |= Int(t.mask) }
    }
    for d in 0..<7 { cost += counts[d].nonzeroBitCount * c.rules[day: d] }
    cost += (c.rules.freeWeekday ?? 0) * counts.prefix(5).map(\.nonzeroBitCount).min()!
    return v + [-cost, -p.substitutions, -s.gaps, -s.days, -s.load]
}

private func bruteForce(_ c: Config) -> [Int] {
    var best: [Int] = []
    let allowed = c.groups.map { g in db.all(g).filter { g.unavailable($0, rules: c.rules) == nil }.map(\.id) }
    func enumerate(_ i: Int, _ ids: [Int?]) {
        if i == c.groups.count {
            var check = c
            check.rules.weeklyLimits = nil
            guard let p = Plan.checked(ids, config: check, catalog: db) else { return }
            if c.rules.weekly.active {
                let sessions = p.picked(db).flatMap(\.slots)
                for w in 0..<16 {
                    let active = sessions.filter { $0.mask & (1 << w) != 0 }
                    let days = Set(active.filter { $0.start == 1 }.map(\.day))
                    let nights = Set(active.filter { $0.end >= 9 }.map(\.day))
                    if days.count > (c.rules.weekly.early ?? 7) || nights.count > (c.rules.weekly.late ?? 7) { return }
                }
            }
            let v = referenceMerit(p, c)
            if best.lexicographicallyPrecedes(v) { best = v }
            return
        }
        enumerate(i + 1, ids + [nil])
        for id in allowed[i] { enumerate(i + 1, ids + [id]) }
    }
    enumerate(0, [])
    return best
}

@Test func exhaustiveCrossCheck() throws {
    let codes = ["F", "A", "B", "C", "D", "E", "G", "H"]
    var rng = RNG()
    for trial in 0..<512 {
        var c = Config()
        c.rules.strict = trial % 3 == 1
        for kind in ChoiceKind.allCases { c.rules[choice: kind] = rng.roll(101) }
        if trial % 4 != 3 { c.rules.weekly = WeeklyCaps(early: rng.roll(4), late: rng.roll(4)) }
        for i in 0..<(3 + rng.roll(3)) {
            var g = Group(code: codes[(trial + i) % codes.count], priority: rng.roll(4))
            if i == 0 && trial % 4 == 0 { g.alt = ["X"] }
            var list = db.all(g).filter { !$0.slots.isEmpty && $0.warning == nil }
            var allowed: [Offering] = []
            for _ in 0..<min(2 + rng.roll(3), list.count) { allowed.append(list.remove(at: rng.roll(list.count))) }
            g.omit = Set(list.map(\.id))
            for o in allowed {
                if let sport = o.sport { g.prefs.sports[sport] = 1 + rng.roll(5) }
                if let t = o.people.first, rng.roll(3) == 0 { g.prefs.teachers[t] = 1 + rng.roll(5) }
                if rng.roll(3) == 0 { g.prefs.classes[o.id] = 1 + rng.roll(5) }
            }
            if !g.alt.isEmpty { g.prefs.courses = [g.code: 2, "X": 1] }
            if rng.roll(3) == 0 { g[scope: g.code] = [rng.roll(55)] }
            if rng.roll(7) == 0 { g.lock = allowed.first?.id }
            for kind in ChoiceKind.allCases where rng.roll(3) == 0 {
                g[weight: kind, scope: "*"] = rng.roll(101)
                if kind != .course, let code = g.alt.first { g[weight: kind, scope: code] = rng.roll(101) }
            }
            c.groups.append(g)
        }
        if trial % 2 == 0 { c.rules.cap = Double(1 + rng.roll(12)) }
        c.rules.goals = Set(Goal.allCases.filter { _ in rng.roll(2) != 0 })
        for goal in Goal.allCases where rng.roll(3) == 0 { c.rules[goal] = rng.roll(101) }
        for d in 0..<7 where rng.roll(4) == 0 { c.rules[day: d] = rng.roll(101) }
        if trial % 3 == 0 { c.rules.freeWeekday = 1 + rng.roll(100) }
        c.rules.blocked = Set((0..<rng.roll(6)).map { _ in rng.roll(55) })
        try c.validate(db)
        let ref = bruteForce(c)
        let found = Solver(c, catalog: db, maxPlans: 1).solve()
        let plan = try #require(found.plans.first)
        #expect(!found.limited)
        #expect(Plan.checked(plan.ids, config: c, catalog: db) == plan)
        #expect(referenceMerit(plan, c) == ref, "trial \(trial)")
        #expect(-plan.loss == ref[105])
        if trial % 4 == 0 {
            let varied = Solver(c, catalog: db, maxPlans: 10, seconds: nil).solve()
            #expect(varied.plans.first.map { referenceMerit($0, c) } == ref)
            #expect(varied.plans.allSatisfy { Plan.checked($0.ids, config: c, catalog: db) == $0 })
        }
    }
}

@Test func packedSchedules() throws {
    var c = testConfig
    c.rules.goals = Set(Goal.allCases)
    for code in "GHIJKLMN".map(String.init) {
        c.groups.append(Group(code: code))
        if [8, 10, 12, 14].contains(c.groups.count) {
            let res = Solver(c, catalog: db, seconds: 0.5).solve()
            let plan = try #require(res.plans.first)
            print("Benchmark", c.groups.count, plan.count, res.millis, res.nodes, "limited", res.limited)
            for p in res.plans { #expect(Plan.checked(p.ids, config: c, catalog: db) == p) }
            #expect(plan.count >= 6)
        }
    }
}

@Test func backupAndMigration() throws {
    let c = testConfig
    let p = try #require(Solver(c, catalog: db).solve().plans.last)
    let star = Bookmark(config: c, active: 0, key: p.key, titles: p.picked(db).map(\.title), credits: p.credits)
    var archive = Archive(catalogID: db.identifier, config: c, stars: [star], chosen: p.key)
    let file = try Archive.load(archive.data(), catalog: db)
    #expect(archive == file)
    #expect(file.plan(for: p.key, catalog: db) == p)
    archive.config.groups[0].lock = -250
    #expect(throws: DataError.self) { try Archive.load(archive.data(), catalog: db) }
    let legacyJSON =
        #"{"catalogID":"\#(db.identifier)","config":{"groups":[{"code":"A","alt":[],"priority":2,"lock":null,"omit":[0]}],"rules":{"goals":["减少早八"],"blocked":[12],"cap":null}},"active":0,"stars":[]}"#
    let legacy = try Archive.load(Data(legacyJSON.utf8), catalog: db)
    #expect(legacy.config.groups.first?.omit == [0])
    #expect(legacy.config.rules.blocked == [12])
}

@Test @MainActor func sampleExport() throws {
    let c = testConfig
    let p = try #require(Solver(c, catalog: db).solve().plans.first)
    let csv = Outputs.csv(p, c, db)
    let text = String(decoding: csv, as: UTF8.self)
    #expect(text.contains("甲项"))
    #expect(text.contains("6-16周"))
    #expect(text.contains("1-15单周"))
    let a = Meeting.placements(p, db, 1)
    let b = Meeting.placements(p, db, 2)
    #expect(a.count == b.count + 1)
    let png = try Outputs.image(ExportView(db: db, config: c, plan: p, week: 0))
    #expect(png.prefix(4) == Data([137, 80, 78, 71]))
    #expect(png.count > 50_000)
}
