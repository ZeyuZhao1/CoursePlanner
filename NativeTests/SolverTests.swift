import Foundation
import Testing

@testable import CoursePlanner

@Test func catalogAndWeeks() throws {
    #expect(db.codes.count == Set(db.sections.map(\.code)).count)
    #expect(db.sections.filter { $0.slots.isEmpty }.count == 1)
    #expect(Slot.parseWeeks("6,7-11单周") == 0b101_01100000)
    #expect(Slot.parseWeeks("1-16周") == 65535)
    #expect(Slot.parseWeeks("2-16双周") == 0xaaaa)
    #expect(Slot.parseWeeks("1-15单周") == 0x5555)
    #expect(Slot.parseWeeks("3-17周") == nil)
    #expect(db.find("体育 甲项") == ["F"])
    try testConfig.validate(db)
}

@Test func projectFallback() throws {
    var c = testConfig
    c.rules.strict = true
    for scenario in ["首选", "次选", "无可用项目"] {
        let results = Solver(c, catalog: db).solve()
        let plan = try #require(results.plans.first)
        #expect(!results.limited)
        for p in results.plans {
            #expect(Plan.checked(p.ids, config: c, catalog: db) == p)
            if scenario == "无可用项目" {
                #expect(p.ids.last! == nil)
            } else {
                #expect(p.count == 6)
                #expect(p.credits == 12)
                #expect(p.picked(db).last?.sport == (scenario == "首选" ? "甲项" : "乙项"))
                #expect(p.picked(db)[3].slots.count == 2)
            }
        }
        let block = scenario == "首选" ? "甲项" : "乙项"
        for o in db.offerings("F") where o.sport == block {
            c.rules.blocked.formUnion(o.occupancy.map(\.cell))
        }
        c.groups[5].prefs.onlySports = true
    }
}

@Test func sameTimeTeacherAndSection() throws {
    var c = Config(groups: [Group(code: "A")])
    c.rules.strict = true
    let options = db.offerings("A")
    let a = options[0]
    let b = options[3]
    #expect(a.occupancy == b.occupancy)
    c.groups[0].prefs.teachers = [a.teachers: 1, b.teachers: 2]
    #expect(Solver(c, catalog: db).solve().plans.first?.ids == [a.id])
    c.groups[0].prefs.classes = [b.id: 1, a.id: 2]
    #expect(Solver(c, catalog: db).solve().plans.first?.ids == [b.id])
    c.groups[0].prefs.classes[b.id] = -1
    #expect(Solver(c, catalog: db).solve().plans.first?.ids == [a.id])
    let locked = options[1]
    c.groups[0].lock = locked.id
    #expect(Solver(c, catalog: db).solve().plans.first?.ids == [locked.id])
    c.rules.blocked = Set(locked.occupancy.map(\.cell))
    #expect(Solver(c, catalog: db).solve().plans.first?.incomplete(c) == true)
}

@Test func capAndReplacement() {
    var c = Config(groups: [Group(code: "A", priority: 0), Group(code: "B", priority: 1)])
    c.rules.cap = db.course("A").credits
    #expect(Solver(c, catalog: db).solve().plans.first?.picked(db).map(\.code) == ["A"])
    c.groups[0].alt = ["F"]
    c.rules.cap = db.course("F").credits
    #expect(Solver(c, catalog: db).solve().plans.first?.picked(db).map(\.code) == ["F"])
    c.rules.blocked = Set(0..<77)
    #expect(Solver(c, catalog: db).solve().plans.first?.count == 0)
}
