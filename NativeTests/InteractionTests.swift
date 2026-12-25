import Foundation
import Testing

@testable import CoursePlanner

@Test func oddEvenAndSplitWeeks() throws {
    // Two full-semester records with different parity, plus one overlapping week.
    var items: [[String: Any]] = []
    for (code, weeks) in [("A", "1-15单周"), ("B", "2-16双周"), ("C", "5周")] {
        var o = dummyRow(code)
        o["slots"] = [["weeks": weeks, "day": 1, "start": 3, "end": 4, "task": "", "room": "A", "teacher": "T"]]
        items.append(o)
    }
    let catalog = try Catalog(data: JSONSerialization.data(withJSONObject: items))
    let c = Config(groups: [Group(code: "A", priority: 0), Group(code: "B"), Group(code: "C", priority: 1)])
    let p = try #require(Solver(c, catalog: catalog).solve().plans.first)
    #expect(p.ids == [0, 1, nil])
    #expect(p.stats.days == 16)
    #expect(Meeting.placements(p, catalog, 0).allSatisfy { $0.columns == 2 })
    #expect(Meeting.placements(p, catalog, 1).map(\.row.code) == ["A"])
    #expect(Meeting.placements(p, catalog, 2).map(\.row.code) == ["B"])
    #expect(!p.incomplete(c))
    #expect(
        db.sections.filter { $0.code == "E" }.allSatisfy { $0.occupancy.allSatisfy { $0.weeks == UInt16.max } })
}

@Test func eligibilityAndSubstitution() throws {
    var c = Config(groups: [Group(code: "Restricted", priority: 0), Group(code: "Pending", priority: 1)])
    #expect(Solver(c, catalog: db).solve().plans.first?.count == 0)
    c.groups[0].lock = db.course("Restricted").id
    #expect(Solver(c, catalog: db).solve().plans.first?.ids == [db.course("Restricted").id, nil])
    c.groups[1].alt = ["F"]
    #expect(Solver(c, catalog: db).solve().plans.first?.count == 2)
    c.groups[1].lock = db.course("Pending").id
    #expect(throws: DataError.self) { try c.validate(db) }
}

@Test func prioritiesAndLocks() {
    var c = Config(groups: [Group(code: "B", priority: 3), Group(code: "A", priority: 1)])
    c.rules.cap = 4
    #expect(Solver(c, catalog: db).solve().plans.first?.picked(db).map(\.code) == ["A"])
    c.groups[0].lock = db.course("B").id
    #expect(Solver(c, catalog: db).solve().plans.first?.ids == [db.course("B").id, nil])
    c.groups[1].lock = db.course("A").id
    c.rules.cap = nil
    let partial = Solver(c, catalog: db).solve().plans.first!
    #expect(partial.incomplete(c))
    #expect(partial.count == 1)
}

@Test func teacherAcrossSportsAndClassFallback() {
    var c = testConfig
    c.rules.strict = true
    let pool = db.offerings("F")
    c.groups[5].prefs.teachers = [pool[0].teachers: 1]
    let first = Solver(c, catalog: db).solve().plans.first!
    #expect(first.ids[5] == pool[0].id)
    c.groups[5].prefs.classes = [pool[1].id: 1, pool[0].id: 2]
    #expect(Solver(c, catalog: db).solve().plans.first?.ids[5] == pool[1].id)
    c.rules.blocked = Set(pool[1].occupancy.map(\.cell))
    #expect(Solver(c, catalog: db).solve().plans.first?.ids[5] == pool[0].id)
    c.groups[5].prefs.teachers = [pool[0].teachers: -1]
    #expect(Solver(c, catalog: db).solve().plans.first?.ids[5] == pool[2].id)
}

@Test func timeoutAndFullSearch() throws {
    var c = testConfig
    c.rules.ordering = .ranked
    c.rules.goals = Set(Goal.allCases)
    c.groups += [Group(code: "G"), Group(code: "H")]
    let short = Solver(c, catalog: db, seconds: 0).solve()
    let long = Solver(c, catalog: db, seconds: nil).solve()
    #expect(short.limited)
    #expect(!long.limited)
    #expect(!short.plans.isEmpty)
    #expect(long.plans.count == c.rules.maxPlans)
    #expect(Set(long.plans.map(\.key)).count == c.rules.maxPlans)
    for (p, q) in zip(long.plans, long.plans.dropFirst()) {
        #expect(!q.ahead(of: p))
    }
}

@Test @MainActor func autosaveReloadAndUndo() async throws {
    let location = URL.temporaryDirectory.appendingPathComponent("CoursePlanner-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: location) }
    let s = Planner(db: db, location: location)
    while s.busy { await Task.yield() }
    s.apply(testConfig)
    while s.busy { await Task.yield() }
    s.select(3)
    s.toggleStar()
    let key = try #require(s.plan?.key)
    s.remove("D")
    s.remove("A")
    s.undo()
    while s.busy { await Task.yield() }
    #expect(s.groups.count == 5)
    let restored = Planner(db: db, location: location)
    while restored.busy { await Task.yield() }
    #expect(restored.groups == s.groups)
    #expect(!restored.saveFailed)
    let star = try #require(restored.archive.stars.first)
    restored.restore(star)
    while restored.busy { await Task.yield() }
    #expect(restored.favorite)
    #expect(restored.plan?.key == key)
    #expect(restored.groups.count == 6)
    #expect(restored.active == 3)
}
