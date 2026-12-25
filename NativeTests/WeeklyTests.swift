import Foundation
import Testing

@testable import CoursePlanner

@Test func weeklyCounterAgreement() {
    // Compare every possible weekday subset, in each bit position, including Sunday of week 16.
    for days in 0..<128 {
        for w in 1...16 {
            var dates = Dates.zero
            for d in 0..<7 where days & (1 << d) != 0 { dates |= 1 << (d * 16 + w - 1) }
            let load = WeeklyLoad(mornings: dates, evenings: dates)
            #expect(load.maxEarly == days.nonzeroBitCount)
            #expect(load.late(w) == days.nonzeroBitCount)
            #expect(load.early(w % 16 + 1) == 0)
        }
    }
    var seed: UInt64 = 482633
    for _ in 0..<2000 {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1
        var dates = Dates(seed)
        seed = seed &* 6_364_136_223_846_793_005 &+ 1
        dates |= Dates(seed >> 16) << 64
        let load = WeeklyLoad(mornings: dates, evenings: dates)
        #expect(load.maxLate == (1...16).map(load.early).max())
    }
}

@Test func scatteredLateAndSplitWeeks() throws {
    let cat = try fixture([
        ("A", [(0, 9, "1-15单周")]), ("B", [(0, 10, "1-15单周")]), ("C", [(6, 11, "2-16双周")]),
        ("D", [(4, 9, "16周")]), ("E", [(1, 1, "1-15单周")]), ("F", [(2, 1, "2-16双周")]), ("G", [(3, 1, "15周")]),
    ])
    var c = Config(groups: cat.codes.map { Group(code: $0) })
    c.rules.weekly = WeeklyCaps(early: 1, late: 1)
    let solution = Solver(c, catalog: cat, seconds: nil).solve()
    #expect(solution.plans.first?.count == 5)
    for p in solution.plans {
        #expect(p.stats.weekly.maxEarly <= 1)
        #expect(p.stats.weekly.maxLate <= 1)
        #expect(Plan.checked(p.ids, config: c, catalog: cat) == p)
    }
    #expect(Plan.checked([0, 1, 2, 3, 4, 5, 6], config: c, catalog: cat) == nil)
    let p = try #require(Plan.checked([0, 1, 2, nil, 4, 5, nil], config: c, catalog: cat))
    #expect(p.stats.early == 16 && p.stats.late == 16)
    #expect(p.stats.weekly.early(15) == 1)
    #expect(p.stats.weekly.late(16) == 1)
    c.rules.weekly = WeeklyCaps(early: 0, late: 0)
    c.groups[0].lock = 0
    let empty = try #require(Solver(c, catalog: cat).solve().plans.first)
    #expect(empty.count == 0 && empty.incomplete(c))
}

@Test func weeklyCapOutranksFridayAndLocks() throws {
    let cat = try fixture([("A", [(0, 9, "1-16周")]), ("B", [(2, 11, "2周")]), ("B", [(4, 5, "1-16周")])])
    var c = Config(groups: [Group(code: "A", priority: 0), Group(code: "B", priority: 0)])
    c.rules.goals = []
    c.rules[day: 4] = 100
    #expect(Solver(c, catalog: cat).solve().plans.first?.ids == [0, 1])
    c.rules.weekly = WeeklyCaps(late: 1)
    for mode in Recommendation.allCases {
        c.rules.ordering = mode
        let results = Solver(c, catalog: cat).solve()
        #expect(results.plans.map(\.ids) == [[0, 2]])
        #expect(results.plans.first?.stats.weekly.maxLate == 1)
    }
    c.groups[1].lock = 1
    let p = try #require(Solver(c, catalog: cat).solve().plans.first)
    #expect(p.ids == [nil, 1])
    #expect(p.incomplete(c))
}

@Test func perCourseWeightsWinnerAndInheritance() throws {
    let cat = try fixture([
        ("Left", [(1, 3, "1-16周")]), ("Left", [(2, 3, "1-16周")]),
        ("Right", [(1, 3, "1-16周")]), ("Right", [(2, 3, "1-16周")]),
    ])
    var a = Group(code: "Left")
    var b = Group(code: "Right")
    a.prefs.teachers = ["T0": 1, "T1": 2]
    b.prefs.teachers = ["T2": 1, "T3": 2]
    a[weight: .teacher, scope: "*"] = 95
    b[weight: .teacher, scope: "*"] = 6
    var c = Config(groups: [a, b])
    var p = try #require(Solver(c, catalog: cat).solve().plans.first)
    #expect(p.ids == [0, 3])
    #expect(p.preferenceLoss == 6 * 16)
    c.rules[choice: .teacher] = 2
    #expect(Solver(c, catalog: cat).solve().plans.first == p)
    c.groups[0][weight: .teacher, scope: "*"] = nil
    p = try #require(Solver(c, catalog: cat).solve().plans.first)
    #expect(p.ids == [1, 2])
    #expect(p.loss == 32)
    c.groups[1][weight: .teacher, scope: "*"] = 0
    #expect(Solver(c, catalog: cat).solve().plans.first?.ids == [0, 3])
    #expect(Solver(c, catalog: cat).solve().plans.first?.loss == 0)
}

@Test func localWeightArchiveAndValidation() throws {
    let cat = try fixture([("A", [(0, 1, "1-16周")]), ("B", [(2, 9, "1-16周")])])
    var g = Group(code: "A", alt: ["B"])
    g.prefs.classes = [0: 1, 1: 2]
    g[weight: .section, scope: "*"] = 90
    g[weight: .section, scope: "B"] = 0
    g[weight: .teacher, scope: "A"] = 61
    var c = Config(groups: [g])
    c.rules.weekly = WeeklyCaps(early: 0, late: 1)
    let p = try #require(Solver(c, catalog: cat).solve().plans.first)
    #expect(p.ids == [1] && p.preferenceLoss == 0)
    let file = Archive(catalogID: cat.identifier, config: c, chosen: p.key)
    #expect(try Archive.load(file.data(), catalog: cat) == file)
    c.rules.weekly.late = 0
    let invalid = Archive(catalogID: cat.identifier, config: c, chosen: p.key)
    #expect(throws: DataError.self) { try Archive.load(invalid.data(), catalog: cat) }
    c.rules.weeklyLimits = WeeklyCaps(early: 8)
    #expect(throws: DataError.self) { try c.validate(cat) }
    c.rules.weeklyLimits = nil
    c.groups[0].localWeights = ["A": ["section": -10]]
    #expect(throws: DataError.self) { try c.validate(cat) }
    c.groups[0].localWeights = ["X": ["teacher": 100]]
    #expect(throws: DataError.self) { try c.validate(cat) }
    g.alt = []
    g.clean(cat)
    #expect(g[weight: .teacher, scope: "*"] == 61)
    #expect(g[weight: .section, scope: "*"] == 90)
    #expect(g[weight: .section, scope: "B"] == nil)
}

@Test func weeklyLimitCrossCheck() throws {
    for (early, late) in [(7, 7), (2, 1), (1, 1), (2, 0), (0, 1), (2, 2)] {
        var config = testConfig
        config.rules[day: 4] = 100
        config.rules.weekly = WeeklyCaps(early: early, late: late)
        let solutions = Solver(config, catalog: db, seconds: 10).solve()
        #expect(!solutions.plans.isEmpty)
        for p in solutions.plans {
            #expect(Plan.checked(p.ids, config: config, catalog: db) == p)
            let meetings = p.picked(db).flatMap(\.slots)
            for w in 0..<16 {
                let active = meetings.filter { $0.mask & (1 << w) != 0 }
                #expect(Set(active.filter { $0.start == 1 }.map(\.day)).count <= early)
                #expect(Set(active.filter { $0.end >= 9 }.map(\.day)).count <= late)
            }
        }
    }
}

@Test func trialOffersValidatedChoicesOnly() throws {
    let cat = try fixture([
        ("A", [(0, 1, "1-16周")]), ("B", [(1, 9, "1-16周")]),
        ("C", [(2, 1, "2周")]), ("C", [(3, 9, "3周")]),
    ])
    var c = Config(groups: cat.codes.map { Group(code: $0) })
    c.rules.weekly = WeeklyCaps(early: 1, late: 1)
    let trial = try #require(RuleTrial.run(c, db: cat))
    #expect(trial.plan.count == 2)
    #expect(trial.suggestions.count == 2)
    for suggestion in trial.suggestions {
        var next = c
        suggestion.apply(to: &next.rules)
        let p = try #require(Solver(next, catalog: cat, seconds: nil).solve().plans.first)
        #expect(p.count == 3 && p.count == suggestion.count)
        #expect(p.stats.weekly.maxEarly == (suggestion.morning ? 2 : 1))
        #expect(p.stats.weekly.maxLate == (suggestion.morning ? 1 : 2))
    }
    c.rules.cap = 2
    #expect(RuleTrial.run(c, db: cat)?.suggestions.isEmpty == true)
}

@Test @MainActor func staleMenuAndRapidRules() async throws {
    let app = Planner(db: db, location: nil)
    while app.busy { await Task.yield() }
    app.apply(testConfig)
    while app.busy { await Task.yield() }
    let snapshot = app.result.plans
    let old = try #require(snapshot.last)
    app.select(key: old.key)
    app.toggleStar()
    let favorite = try #require(app.archive.stars.first)
    for i in 0..<16 {
        var c = testConfig
        c.rules.weekly = WeeklyCaps(early: i % 3, late: i % 2)
        c.groups[0][weight: .teacher, scope: "*"] = i
        app.apply(c)
        app.select(key: old.key)
    }
    app.apply(Config(groups: [Group(code: "C")]))
    while app.busy { await Task.yield() }
    let current = app.plan
    app.select(key: old.key)
    #expect(app.plan == current)
    #expect(current?.ids.count == 1)
    app.restore(favorite)
    while app.busy { await Task.yield() }
    #expect(app.plan?.key == old.key)
    #expect(app.favorite)
}
