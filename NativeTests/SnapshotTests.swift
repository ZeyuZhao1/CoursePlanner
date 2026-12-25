import Foundation
import Testing

@testable import CoursePlanner

@Test func compareRuleProfiles() throws {
    let original = testConfig
    for day in -1...4 {
        var c = original
        c.rules.limit = 5
        c.rules[.early] = 80
        c.rules[.late] = 20
        if day >= 0 { c.rules[day: day] = 100 }
        let result = Solver(c, catalog: db, seconds: nil).solve()
        #expect(!result.plans.isEmpty)
        #expect(result.plans.allSatisfy { Plan.checked($0.ids, config: c, catalog: db) == $0 })
        #expect(result.plans.allSatisfy { Set($0.picks(c, db)).isSubset(of: result.discovered) })
        #expect(Set(result.plans.map(\.key)).count == result.plans.count)
        #expect(result.plans.count <= c.rules.maxPlans)
        c.rules.limit = 40
        let large = Solver(c, catalog: db, seconds: nil).solve()
        #expect(large.plans.first == result.plans.first)
    }
}
