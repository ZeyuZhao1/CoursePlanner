import Foundation
import Testing

@testable import CoursePlanner

func fixture(_ groups: [(String, [(Int, Int, String)])]) throws -> Catalog {
    var items: [[String: Any]] = []
    for (code, times) in groups {
        var row = dummyRow(code)
        row["teachers"] = "T\(items.count)"
        row["slots"] = times.map { day, period, weeks -> [String: Any] in
            ["day": day, "start": period, "end": period, "weeks": weeks, "room": "A", "task": "", "teacher": "T"]
        }
        items.append(row)
    }
    return try Catalog(data: JSONSerialization.data(withJSONObject: items))
}

@Test func exactWeightReversalAndSoftVsHard() throws {
    let catalog = try fixture([("A", [(0, 1, "1-16周")]), ("A", [(4, 9, "1-16周")])])
    var c = Config(groups: [Group(code: "A", priority: 0)])
    c.rules[.early] = 80
    c.rules[.late] = 20
    var best = try #require(Solver(c, catalog: catalog).solve().plans.first)
    #expect(best.ids == [1])
    #expect(best.loss == 320)
    c.rules[.late] = 100
    best = try #require(Solver(c, catalog: catalog).solve().plans.first)
    #expect(best.ids == [0])
    #expect(best.loss == 1280)
    c.rules[.late] = 20
    c.rules[day: 4] = 100
    #expect(Solver(c, catalog: catalog).solve().plans.first?.ids == [0])
    c.rules.blocked = [0]
    best = try #require(Solver(c, catalog: catalog).solve().plans.first)
    #expect(best.ids == [1])
    #expect(best.loss == 1920)
    c.rules.blocked.insert(52)
    #expect(Solver(c, catalog: catalog).solve().plans.first?.incomplete(c) == true)
}

@Test func countsPerActualDayAndFixedWeekday() throws {
    let catalog = try fixture([
        ("A", [(0, 3, "1-16周"), (1, 3, "1-16周"), (2, 3, "1-16周"), (3, 3, "1-15单周"), (4, 3, "2-16双周")]),
        ("B", [(4, 4, "2-16双周"), (4, 5, "2-16双周"), (0, 4, "1-16周")]),
    ])
    var c = Config(groups: [Group(code: "A"), Group(code: "B")])
    c.rules.freeWeekday = 35
    c.rules[day: 4] = 60
    c.rules[day: 0] = 10
    let plan = try #require(Solver(c, catalog: catalog).solve().plans.first)
    #expect(plan.stats.days == 64)
    #expect(plan.stats.dayHits[4] == 8)
    #expect(plan.loss == 8 * 35 + 8 * 60 + 16 * 10)
    #expect(Plan.checked(plan.ids, config: c, catalog: catalog) == plan)
}

@Test func moreThanOneDomainWord() throws {
    var items: [(String, [(Int, Int, String)])] = (0..<77).map { ("A", [($0 / 11, $0 % 11 + 1, "1-16周")]) }
    items.append(("B", [(5, 10, "1-16周")]))
    let catalog = try fixture(items)
    var g = Group(code: "A")
    g.prefs.classes = [64: 1, 76: 2]
    let c = Config(groups: [g, Group(code: "B", lock: 77)])
    let sol = Solver(c, catalog: catalog).solve()
    #expect(sol.plans.first?.ids == [76, 77])
    #expect(sol.plans.first?.count == 2)
}

@Test func equalTimePeersAndDiversity() throws {
    let catalog = try fixture([
        ("A", [(0, 3, "1-16周")]), ("A", [(0, 3, "1-16周")]), ("A", [(4, 3, "1-16周")]),
        ("B", [(2, 4, "1-16周")]), ("B", [(2, 4, "1-16周")]),
    ])
    var c = Config(groups: [Group(code: "A"), Group(code: "B")])
    let result = Solver(c, catalog: catalog).solve()
    #expect(result.timePatterns == 2)
    #expect(result.plans.count == 6)
    #expect(Tradeoffs.frontier(result.plans, rules: c.rules).count == 2)
    c.rules.strict = true
    c.groups[0].prefs.teachers = ["T1": 1]
    let changed = Solver(c, catalog: catalog).solve()
    #expect(changed.plans.count == 2)
    #expect(changed.plans.allSatisfy { $0.ids.first == 1 })
}

@Test func scoringArchiveRoundTrip() throws {
    var c = testConfig
    c.rules[.early] = 95
    c.rules[.late] = 0
    c.rules[day: 2] = 67
    c.rules.freeWeekday = 29
    c.rules.ordering = .ranked
    c.rules.limit = 40
    let all = Solver(c, catalog: db, seconds: nil).solve()
    let last = try #require(all.plans.last)
    let file = Archive(catalogID: db.identifier, config: c, active: all.plans.count - 1, chosen: last.key)
    let decoded = try Archive.load(file.data(), catalog: db)
    #expect(decoded == file)
    #expect(decoded.plan(for: last.key, catalog: db) == last)
    for (a, b) in zip(all.plans, all.plans.dropFirst()) { #expect(!b.ahead(of: a)) }
    c.rules.weights = ["减少早八": 9999]
    #expect(throws: DataError.self) { try c.validate(db) }
    c.rules.weights = nil
    c.rules.daysOff = [7: 55]
    #expect(throws: DataError.self) { try c.validate(db) }
}

@Test func gapAndDayTieBreak() throws {
    let catalog = try fixture([
        ("A", [(0, 3, "1-16周")]), ("B", [(0, 7, "1-16周")]), ("B", [(4, 3, "1-16周")]), ("B", [(0, 4, "1-16周")]),
    ])
    var c = Config(groups: [Group(code: "A"), Group(code: "B")])
    c.rules.goals = []
    let r = Solver(c, catalog: catalog, seconds: nil).solve()
    #expect(r.plans.map(\.loss) == [0, 0, 0])
    #expect(r.plans.map { $0.ids[1] } == [3, 2, 1])
}
