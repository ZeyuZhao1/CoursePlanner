import Foundation
import Testing

@testable import CoursePlanner

struct DiversityTests {
    // Keep these fixtures self-contained. No installed catalog or user settings.
    private struct Section {
        let code: String
        let day: Int
        let period: Int
        let teacher: String
        let sport: String?
        let weeks: String
        init(
            _ code: String, _ day: Int, _ period: Int, _ teacher: String = "T", sport: String? = nil,
            weeks: String = "1-16周"
        ) {
            self.code = code
            self.day = day
            self.period = period
            self.teacher = teacher
            self.sport = sport
            self.weeks = weeks
        }
    }

    private func catalog(_ sections: [Section]) throws -> Catalog {
        let rows = sections.enumerated().map { index, s -> [String: Any] in
            let name = s.sport == nil ? s.code : "体育"
            let slot: [String: Any] = [
                "day": s.day, "start": s.period, "end": s.period, "weeks": s.weeks,
                "room": "", "task": "", "teacher": s.teacher,
            ]
            return [
                "code": s.code, "name": name, "title": "\(name)-\(s.sport ?? "")\(index)班",
                "teachers": s.teacher, "hours": 16, "credits": 1, "slots": [slot], "parent": false,
                "level": "", "category": "", "kind": "", "lang": "", "note": "", "target": "",
                "limit": "", "dept": "", "english": "",
            ]
        }
        return try Catalog(data: JSONSerialization.data(withJSONObject: rows))
    }

    @Test func halfDayAlternativesSurviveManyEquivalentScores() throws {
        // The 64 ways to shift Tue–Sun by one morning period all share one
        // weekly shape. A second, equally good shape moves Monday to the afternoon.
        var rows = [Section("A", 0, 2), Section("A", 0, 6)]
        for day in 1...6 {
            rows += [Section("B\(day)", day, 2), Section("B\(day)", day, 3)]
        }
        let db = try catalog(rows)
        let config = Config(groups: db.codes.map { Group(code: $0) })
        let plans = Solver(config, catalog: db, maxPlans: 5, seconds: nil).solve().plans
        #expect(plans.count == 5)
        #expect(plans.allSatisfy { $0.count == 7 && $0.loss == 0 })
        #expect(Set(plans.compactMap { $0.ids[0] }) == [0, 1])
    }

    @Test func sameScheduleShowsDifferentTeachersProjectsAndAlternatives() throws {
        // Identical occupied cells everywhere. Repeating the earliest teacher
        // or project under a different section number adds little value.
        var rows = Array(repeating: Section("A", 0, 3, "T0"), count: 12)
        rows += [Section("A", 0, 3, "T1"), Section("A", 0, 3, "T2")]
        rows += Array(repeating: Section("B", 1, 3, sport: "甲"), count: 12)
        rows += [Section("B", 1, 3, sport: "乙"), Section("B", 1, 3, sport: "丙")]
        rows += ["C", "D", "E"].map { Section($0, 2, 3) }
        let db = try catalog(rows)
        let config = Config(groups: [Group(code: "A"), Group(code: "B"), Group(code: "C", alt: ["D", "E"])])
        let plans = Solver(config, catalog: db, maxPlans: 5, seconds: nil).solve().plans
        let choices = plans.flatMap { $0.picked(db) }
        #expect(Set(choices.filter { $0.code == "A" }.map(\.teachers)).count > 1)
        #expect(Set(choices.compactMap(\.sport)).count > 1)
        #expect(Set(choices.map(\.code)).isSuperset(of: ["C", "D", "E"]))
        #expect(Set(plans.map(\.key)).count == 5)
        #expect(plans.allSatisfy { Plan.checked($0.ids, config: config, catalog: db) == $0 })
    }

    @Test func sameOccupiedCellsAllowDifferentCourseAssignments() throws {
        // A and B can swap slots, independently of C and D. All four
        // plans look alike as bitmaps but differ in which course meets when.
        let db = try catalog([
            Section("A", 0, 2), Section("A", 1, 6), Section("B", 0, 2), Section("B", 1, 6),
            Section("C", 2, 3), Section("C", 3, 7), Section("D", 2, 3), Section("D", 3, 7),
        ])
        let config = Config(groups: db.codes.map { Group(code: $0) })
        let results = Solver(config, catalog: db, maxPlans: 5, seconds: nil).solve()
        #expect(results.plans.count == 4)
        #expect(results.timePatterns == 1)
        #expect(Set(results.plans.map(\.key)).count == 4)
        #expect(results.plans.allSatisfy { $0.count == 4 && Plan.checked($0.ids, config: config, catalog: db) == $0 })
    }

    @Test func occupancyCountsActualWeeksInBothModes() throws {
        // Same section times on odd vs. even weeks are two distinct schedules.
        // Changing only the teacher on odd weeks should not create a third.
        let db = try catalog([
            Section("A", 0, 3, "T0", weeks: "1-15单周"),
            Section("A", 0, 3, "T1", weeks: "1-15单周"),
            Section("A", 0, 3, "T2", weeks: "2-16双周"),
        ])
        var group = Group(code: "A")
        group.prefs.teachers = ["T0": 1, "T1": 1, "T2": 1]
        var config = Config(groups: [group])
        for mode in Recommendation.allCases {
            config.rules.ordering = mode
            let results = Solver(config, catalog: db, maxPlans: 5, seconds: nil).solve()
            #expect(results.plans.count == 3)
            #expect(results.timePatterns == 2)
        }
    }

    @Test func coFirstCoverageBeyondOneMachineWord() throws {
        // Distinguish a list-size limit from the number of reachable picks.
        let db = try catalog((0..<72).map { Section("A", 1, 2, "T\($0)") })
        var group = Group(code: "A")
        group.prefs.teachers = Dictionary(uniqueKeysWithValues: db.sections.map { ($0.teachers, 1) })
        let config = Config(groups: [group])
        let results = Solver(config, catalog: db, maxPlans: 5, seconds: nil).solve()
        #expect(results.discovered == Set(group.preferred))
        #expect(results.plans.count == 5)
        #expect(Set(results.plans.flatMap { $0.picks(config, db) }).count == 5)
    }

    @Test func jointFirstChoicesFitSmallList() throws {
        // After the winner, T1+甲 looks attractive but leaves T2+乙,
        // a pairing that does not exist. T1+乙 and T2+甲 together cover all six.
        let db = try catalog([
            Section("A", 0, 2, "T0", sport: "丙"),
            Section("A", 1, 2, "T1", sport: "甲"),
            Section("A", 1, 2, "T1", sport: "乙"),
            Section("A", 1, 2, "T2", sport: "甲"),
        ])
        var g = Group(code: "A")
        g.prefs.teachers = ["T0": 1, "T1": 1, "T2": 1]
        g.prefs.sports = ["甲": 1, "乙": 1, "丙": 1]
        var config = Config(groups: [g])
        config.rules[day: 1] = 1
        let results = Solver(config, catalog: db, maxPlans: 3, seconds: nil).solve()
        #expect(results.plans.first?.ids == [0])
        #expect(results.plans.count == 3)
        #expect(Set(results.plans.flatMap { $0.picks(config, db) }) == Set(g.preferred))
    }

    @Test func diversePlansRespectConstraintsRankingAndRepeatability() throws {
        let db = try catalog([
            Section("A", 0, 2),
            Section("B", 0, 2), Section("B", 0, 1), Section("B", 5, 2), Section("B", 3, 9),
            Section("B", 3, 3), Section("B", 2, 2, "T1"), Section("B", 1, 2, "T0"),
            Section("B", 4, 2, "T0"), Section("B", 2, 6, "T2"), Section("B", 1, 7, "T3"),
            Section("C", 6, 2),
        ])
        var b = Group(code: "B", priority: 0)
        b[scope: "B"] = [3 * 11 + 2]
        b.prefs.teachers = ["T0": 1, "T1": 2, "T2": 3, "T3": -1]
        var config = Config(groups: [Group(code: "A", lock: 0), b, Group(code: "C", priority: 3)])
        config.rules[day: 4] = 65
        config.rules.cap = 2
        config.rules.blocked = [5 * 11 + 1]
        config.rules.weekly = WeeklyCaps(early: 0, late: 0)
        try config.validate(db)
        let diverse = Solver(config, catalog: db, maxPlans: 5, seconds: nil).solve().plans
        let repeatRun = Solver(config, catalog: db, maxPlans: 5, seconds: nil).solve().plans
        #expect(repeatRun == diverse)
        config.rules.ordering = .ranked
        let ranked = Solver(config, catalog: db, maxPlans: 5, seconds: nil).solve().plans
        #expect(diverse.first == ranked.first)
        #expect(ranked.first?.ids == [0, 7, nil])
        #expect(zip(ranked, ranked.dropFirst()).allSatisfy { !$1.ahead(of: $0) })
        for plans in [ranked, diverse] {
            #expect(Set(plans.compactMap { $0.ids[1] }) == [6, 7, 8, 9])
            #expect(plans.count == 4)
            #expect(plans.allSatisfy { $0.ids[0] == 0 && $0.ids[2] == nil })
            #expect(plans.allSatisfy { Plan.checked($0.ids, config: config, catalog: db) == $0 })
        }
    }

    @Test func severalIndependentGroupsCanRotateTogether() throws {
        let rows = (0..<6).flatMap { d in (0..<4).map { Section("G\(d)", d, 2, "T\($0)") } }
        let db = try catalog(rows)
        var c = Config(groups: db.codes.map { Group(code: $0) })
        let peers = Solver(c, catalog: db, maxPlans: 4, seconds: nil).solve()
        for i in c.groups.indices {
            #expect(Set(peers.plans.compactMap { $0.ids[i] }).count == 4)
            c.groups[i].prefs.teachers = ["T0": 1, "T1": 1, "T2": 1, "T3": 1]
        }
        let result = Solver(c, catalog: db, maxPlans: 4, seconds: nil).solve()
        #expect(result.discovered.count == 24)
        #expect(Set(result.plans.flatMap { $0.picks(c, db) }) == result.discovered)
        #expect(result.plans.allSatisfy { Plan.checked($0.ids, config: c, catalog: db) == $0 })
        #expect(result.rhythmCount == 1 && result.timePatterns == 1)
        #expect(result.layoutCount == 1 && result.optionCount == 4)
    }

    @Test func tiedOptionsBeforeExpensiveChanges() throws {
        var rows = (0..<6).map { Section("A", 0, 2, "T\($0)") }
        rows += [Section("A", 0, 3, "T6")]
        rows += (1...5).map { Section("A", $0, 1, "E\($0)") }
        let db = try catalog(rows)
        var c = Config(groups: [Group(code: "A")])
        c.rules[.early] = 49
        let result = Solver(c, catalog: db, maxPlans: 5, seconds: nil).solve()
        #expect(result.plans.count == 5)
        #expect(result.plans.contains { $0.ids == [6] })
        #expect(result.plans.allSatisfy { $0.loss == 0 })
        #expect(result.optionCount == 5)
        c.rules.ordering = .ranked
        let sorted = Solver(c, catalog: db, maxPlans: 5, seconds: nil).solve()
        #expect(sorted.plans.count == 5)
        #expect(sorted.plans.allSatisfy { $0.loss == 0 })
        #expect(Set(sorted.plans.map(\.key)).count == 5)
    }

    @Test func moreTiedTeachersThanSeatsStillShowsDistinctTimetables() throws {
        let rows = (0..<12).map { Section("A", 0, 2, "T\($0)") } + [Section("A", 3, 7, "T12")]
        let db = try catalog(rows)
        var g = Group(code: "A")
        g.prefs.teachers = Dictionary(uniqueKeysWithValues: db.sections.map { ($0.teachers, 1) })
        let result = Solver(Config(groups: [g]), catalog: db, maxPlans: 3, seconds: nil).solve()
        #expect(result.plans.count == 3)
        #expect(result.rhythmCount == 2)
        #expect(result.optionCount == 3)
        #expect(result.discovered.count == 13)
    }

    @Test func parallelTeachersDoNotCycleInLockstep() throws {
        let db = try catalog([
            Section("A", 0, 2, "A0"), Section("A", 0, 2, "A1"),
            Section("B", 1, 2, "B0"), Section("B", 1, 2, "B1"),
            Section("C", 2, 2), Section("C", 2, 6), Section("C", 3, 2), Section("C", 3, 6),
        ])
        let c = Config(groups: db.codes.map { Group(code: $0) })
        let r = Solver(c, catalog: db, maxPlans: 4, seconds: nil).solve()
        #expect(r.plans.count == 4)
        #expect(r.rhythmCount == 4)
        #expect(r.optionCount == 4)
        #expect(r.plans.allSatisfy { Plan.checked($0.ids, config: c, catalog: db) == $0 })
    }

    @Test func alternativeExplainsBothBenefitsAndCosts() throws {
        let db = try catalog([Section("A", 2, 9), Section("A", 2, 1)])
        let c = Config(groups: [Group(code: "A")])
        let first = try #require(Plan.checked([0], config: c, catalog: db))
        let second = try #require(Plan.checked([1], config: c, catalog: db))
        let text = PlanDifference(second, from: first, catalog: db)
        #expect(text.brief.contains("晚课少16天"))
        #expect(text.brief.contains("早八多16天"))
        #expect(text.details.contains("方案 1"))
        #expect(PlanDifference(first, from: first, catalog: db).brief == "首套推荐")
    }
}
