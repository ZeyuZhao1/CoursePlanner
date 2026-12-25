import Foundation
import Testing

@testable import CoursePlanner

@Test func favoriteVsFridayAndMorning() throws {
    let cat = try fixture([("A", [(4, 1, "1-16周")]), ("A", [(1, 5, "1-16周")])])
    var c = Config(groups: [Group(code: "A", priority: 0)])
    c.groups[0].prefs.teachers = ["T0": 1, "T1": 2]
    c.rules[.early] = 30
    c.rules[day: 4] = 60
    c.rules[choice: .teacher] = 70
    let r = Solver(c, catalog: cat, seconds: nil).solve()
    #expect(r.plans.map(\.ids) == [[1], [0]])
    let winner = try #require(r.plans.first)
    #expect(winner.timeLoss == 0)
    #expect(winner.preferenceLoss == 1120)
    #expect(winner.loss == 1120)
    #expect(r.plans[1].loss == 1440)
    c.rules[choice: .teacher] = 95
    #expect(Solver(c, catalog: cat).solve().plans.first?.ids == [0])
    c.rules[choice: .teacher] = 0
    #expect(Solver(c, catalog: cat).solve().plans.first?.ids == [1])
    c.rules.strict = true
    #expect(Solver(c, catalog: cat).solve().plans.first?.ids == [0])
    c.rules.strict = false
    c.groups[0].prefs.teachers["T1"] = -1
    #expect(Solver(c, catalog: cat).solve().plans.first?.ids == [0])
    c.groups[0].lock = 1
    #expect(Solver(c, catalog: cat).solve().plans.first?.ids == [1])
}

@Test func allChoiceDimensionsAndBackups() throws {
    let bb = try #require(db.offerings("F").first { $0.sport == "甲项" && $0.warning == nil })
    let tennis = try #require(
        db.offerings("F").first { $0.sport == "乙项" && !$0.people.contains(bb.people[0]) && $0.warning == nil })
    var g = Group(code: "F", alt: ["M"])
    g.omit = Set(db.all(g).map(\.id)).subtracting([bb.id, tennis.id])
    g.prefs.sports = ["甲项": 1, "乙项": 2]
    g.prefs.teachers = [bb.people[0]: 2, tennis.people[0]: 1]
    g.prefs.classes = [bb.id: 2, tennis.id: 1]
    g.prefs.courses = ["F": 2, "M": 1]
    g[scope: "M"] = [12, 13]
    var c = Config(groups: [g])
    c.rules.goals = []
    c.rules[choice: .sport] = 90
    c.rules[choice: .teacher] = 20
    c.rules[choice: .section] = 50
    c.rules[choice: .course] = 16
    let r = Solver(c, catalog: db).solve()
    #expect(r.plans.first?.ids == [bb.id])
    #expect(r.plans.first?.loss == 16 * (20 + 50 + 16))
    c.rules[choice: .sport] = 50
    let p = try #require(Solver(c, catalog: db).solve().plans.first)
    #expect(p.ids == [tennis.id])
    #expect(p.loss == 16 * (50 + 16))
    let a = Archive(catalogID: db.identifier, config: c, chosen: p.key)
    let restored = try Archive.load(a.data(), catalog: db)
    #expect(a == restored)
    #expect(restored.plan(for: p.key, catalog: db) == p)
    c.rules.choiceWeights = ["unknown": 8]
    #expect(throws: DataError.self) { try c.validate(db) }
}

@Test func everyHalfDayMask() {
    for raw in 0..<2048 {
        let periods = (1...11).filter { raw & (1 << ($0 - 1)) != 0 }
        let freeAM = periods.allSatisfy { $0 > 4 }
        let freePM = periods.allSatisfy { !(5...8).contains($0) }
        var interior = Set<Int>()
        for p in 1...11 where !periods.contains(p) {
            guard let first = periods.first, let last = periods.last, first < p, p < last else { continue }
            if (p <= 4 && freeAM) || ((5...8).contains(p) && freePM) { continue }
            interior.insert(p)
        }
        let reference = interior.reduce(UInt16.zero) { $0 | (1 << ($1 - 1)) }
        #expect(GapMask.table[raw] == reference)
        #expect(Stats.measure([UInt16(raw)]).gaps == interior.count)
    }
}

@Test func gapsVaryByWeekAndAreNotMonotone() throws {
    let cat = try fixture([
        ("A", [(1, 3, "1-16周"), (1, 4, "1-16周")]),
        ("B", [(1, 9, "1-16周"), (1, 10, "1-16周")]),
        ("C", [(1, 6, "1-15单周")]), ("C", [(0, 6, "1-16周")]),
    ])
    var c = Config(groups: ["A", "B", "C"].map { Group(code: $0) })
    c.rules.goals = [.gaps]
    let found = Solver(c, catalog: cat, seconds: nil).solve().plans
    #expect(found.map(\.ids) == [[0, 1, 3], [0, 1, 2]])
    #expect(found.map { $0.stats.gaps } == [0, 24])
    #expect(found.allSatisfy { Plan.checked($0.ids, config: c, catalog: cat) == $0 })
    // Periods 1–2 and 9–10 leave only 3–4 as interior gaps.
    #expect(Stats.measure([0x303]).gaps == 2)
}

@Test func courseBanScopeAndLinkedLab() throws {
    let cat = try fixture([
        ("A", [(0, 1, "1-16周"), (4, 7, "3-15单周")]),
        ("B", [(4, 7, "3-15单周")]), ("C", [(4, 7, "2-16双周")]),
    ])
    var c = Config(groups: [Group(code: "A", alt: ["B"]), Group(code: "C")])
    c.groups[0][scope: "A"] = [50]
    try c.validate(cat)
    #expect(Solver(c, catalog: cat).solve().plans.first?.ids == [1, 2])
    #expect(Plan.checked([0, 2], config: c, catalog: cat) == nil)
    c.groups[0].lock = 0
    #expect(Solver(c, catalog: cat).solve().plans.first?.ids == [nil, 2])
    c.groups[0].lock = nil
    c.groups[0][scope: "*"] = [50]
    #expect(Solver(c, catalog: cat).solve().plans.first?.ids == [nil, 2])
    c.groups[0][scope: "B"] = [16]
    c.groups[0].alt = []
    c.groups[0].clean(cat)
    #expect(c.groups[0].forbidden == ["A": [50]])
    c.groups[0][scope: "A"] = [77]
    #expect(throws: DataError.self) { try c.validate(cat) }
    c.groups[0][scope: "A"] = []
    c.groups[0][scope: "unknown"] = [0]
    #expect(throws: DataError.self) { try c.validate(cat) }
}

@Test func coFirstEvenAtIdenticalTime() throws {
    let cat = try fixture([
        ("A", [(1, 3, "1-16周")]), ("A", [(1, 3, "1-16周")]), ("A", [(1, 3, "1-16周")]),
        ("B", [(1, 3, "1-16周")]), ("C", [(1, 3, "1-16周")]),
    ])
    var g = Group(code: "A", alt: ["B", "C"])
    g.prefs.courses = ["A": 1, "B": 1, "C": 1]
    g.prefs.teachers = ["T0": 1, "T1": 1, "T2": 1]
    g.prefs.classes = [0: 1, 1: 1, 2: 1]
    let c = Config(groups: [g])
    let r = Solver(c, catalog: cat, maxPlans: 5, seconds: nil).solve()
    #expect(Set(r.plans.compactMap { $0.ids[0] }) == Set(0...4))
    #expect(r.discovered == Set(g.preferred))
    #expect(r.plans.allSatisfy { Plan.checked($0.ids, config: c, catalog: cat) == $0 })
}

@Test func firstChoiceOutsideScorePool() throws {
    let base = (0..<60).map { ("B", [($0 % 5, 2 + $0 / 5 % 6, $0 < 30 ? "1-16周" : "1-8周")]) }
    let cat = try fixture([("A", [(0, 8, "1-16周")]), ("A", [(4, 1, "1-16周")])] + base)
    var g = Group(code: "A")
    g.prefs.teachers = ["T0": 1, "T1": 1]
    var c = Config(groups: [g, Group(code: "B")])
    c.rules[.early] = 100
    c.rules.limit = 5
    let r = Solver(c, catalog: cat, seconds: nil).solve()
    #expect(r.plans.count == 5)
    #expect(r.plans.prefix(2).map { $0.ids[0] } == [0, 1])
    #expect(r.plans[1].loss == 1600)
    #expect(r.plans.allSatisfy { $0.count == 2 })
    c.rules.ordering = .ranked
    let sorted = Solver(c, catalog: cat, seconds: nil).solve()
    #expect(sorted.plans.allSatisfy { $0.loss == 0 })
    #expect(sorted.plans.first == r.plans.first)
}

@Test func fourSchedulesForThreeParallelGroups() throws {
    let cat = try fixture([
        ("A", [(0, 2, "1-16周")]), ("A", [(0, 2, "1-16周")]), ("A", [(4, 1, "1-16周")]),
        ("B", [(1, 2, "1-16周")]), ("C", [(1, 2, "1-16周")]), ("D", [(1, 2, "1-16周")]), ("E", [(1, 2, "1-16周")]),
        ("F", [(2, 2, "1-16周")]), ("F", [(2, 4, "1-16周")]), ("F", [(2, 6, "1-16周")]),
    ])
    var c = Config(groups: [Group(code: "A"), Group(code: "B", alt: ["C", "D", "E"]), Group(code: "F")])
    c.groups[0].prefs.teachers = ["T0": 1, "T1": 1, "T2": 1]
    c.groups[2].prefs.classes = [7: 1, 8: 1, 9: 1]
    c.rules[day: 4] = 98
    let found = Solver(c, catalog: cat, maxPlans: 4, seconds: nil).solve()
    let expected = Set(c.groups.flatMap(\.preferred))
    #expect(expected.count == 10)
    #expect(found.discovered == expected)
    #expect(Set(found.plans.flatMap { $0.picks(c, cat) }) == expected)
    #expect(found.plans.first?.loss == 0)
    #expect(found.plans.allSatisfy { $0.count == 3 })
}

@Test func sportsAtTheSameHourAndIndependentBans() throws {
    var g = Group(code: "F")
    g.prefs.sports = ["丙项": 1, "丁项": 1, "甲项": 1, "乙项": 1]
    g.prefs.onlySports = true
    var c = Config(groups: [g])
    c.rules.limit = 5
    let found = Solver(c, catalog: db, seconds: nil).solve()
    #expect(Set(found.plans.prefix(4).compactMap { $0.picked(db).first?.sport }) == Set(g.prefs.sports.keys))
    c.rules.blocked = [58]
    let banned = Solver(c, catalog: db, seconds: nil).solve()
    #expect(!banned.discovered.contains { $0.value == "丙项" || $0.value == "丁项" })
    #expect(banned.plans.allSatisfy { Plan.checked($0.ids, config: c, catalog: db) == $0 })
}

@Test func noPreferenceCostWithoutPositiveRank() throws {
    let cat = try fixture([("A", [(2, 4, "1-16周")]), ("A", [(3, 3, "1-16周")])])
    var g = Group(code: "A")
    g.prefs.teachers = ["T0": -1]
    var c = Config(groups: [g])
    #expect(Solver(c, catalog: cat).solve().plans.first?.preferenceLoss == 0)
    g.prefs.teachers = ["T0": 1]
    g[scope: "A"] = [25]
    c.groups[0] = g
    let fallback = try #require(Solver(c, catalog: cat).solve().plans.first)
    #expect(fallback.ids == [1])
    #expect(fallback.preferenceLoss == 16 * c.rules[choice: .teacher])
}
