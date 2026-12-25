import Foundation

enum Goal: String, Codable, CaseIterable, Identifiable, Sendable {
    case early = "减少早八"
    case late = "减少晚课"
    case days = "集中上课"
    case gaps = "减少空档"
    case balance = "每天均衡"
    case weekend = "减少周末"
    var id: Self { self }
    var originalWeight: Int {
        switch self {
        case .early, .weekend: 24
        case .late: 20
        case .days: 10
        case .gaps: 4
        case .balance: 1
        }
    }
    var icon: String {
        switch self {
        case .early: "sunrise"
        case .late: "moon.stars"
        case .days: "calendar"
        case .gaps: "arrow.left.and.right"
        case .balance: "scale.3d"
        case .weekend: "beach.umbrella"
        }
    }
    var tip: String {
        switch self {
        case .early: "有第 1 节的天数"
        case .late: "有第 9–11 节的天数"
        case .days: "上课天数"
        case .gaps: "课间空节，扣除整半天"
        case .balance: "每日节数平方和"
        case .weekend: "周末上课天数"
        }
    }
}

enum Recommendation: String, Codable, CaseIterable, Identifiable, Sendable {
    case varied = "综合推荐"
    case ranked = "按分数排序"
    var id: Self { self }
}

struct Rules: Equatable, Codable, Sendable {
    var goals: Set<Goal> = [.early, .late]
    var blocked: Set<Int> = []
    var cap: Double?
    // Keep these additions optional for v1 archives, including saved favorites.
    var weights: [String: Int]?
    var daysOff: [Int: Int]?
    var freeWeekday: Int?
    var limit: Int?
    var ordering: Recommendation?
    var choiceWeights: [String: Int]?
    var weeklyLimits: WeeklyCaps?
    var weekly: WeeklyCaps {
        get { weeklyLimits ?? WeeklyCaps() }
        set {
            var adjusted = newValue
            if adjusted.early == 7 { adjusted.early = nil }
            if adjusted.late == 7 { adjusted.late = nil }
            weeklyLimits = (adjusted.early == nil && adjusted.late == nil) ? nil : adjusted
        }
    }
    var strict: Bool?
    var isStrict: Bool { strict == true }
    subscript(choice kind: ChoiceKind) -> Int {
        get { choiceWeights?[kind.rawValue] ?? kind.defaultWeight }
        set {
            if choiceWeights == nil { choiceWeights = [:] }
            choiceWeights?[kind.rawValue] = min(100, max(0, newValue))
        }
    }
    static let limits = [5, 10, 20, 40]
    var maxPlans: Int { limit ?? 20 }
    var style: Recommendation { ordering ?? .varied }
    var preferredDays: [Int] { (0..<7).filter { self[day: $0] > 0 } }
    var valid: Bool {
        weekly.valid && Self.limits.contains(maxPlans) && (0...100).contains(freeWeekday ?? 0)
            && (choiceWeights ?? [:]).allSatisfy {
                ChoiceKind(rawValue: $0.key) != nil && (0...100).contains($0.value)
            }
            && (weights ?? [:]).allSatisfy {
                Goal(rawValue: $0.key) != nil && (1...100).contains($0.value)
            }
            && (daysOff ?? [:]).allSatisfy { (0..<7).contains($0.key) && (1...100).contains($0.value) }
    }
    subscript(_ goal: Goal) -> Int {
        get { goals.contains(goal) ? (weights?[goal.rawValue] ?? goal.originalWeight) : 0 }
        set {
            guard newValue > 0 else {
                goals.remove(goal)
                return
            }
            goals.insert(goal)
            if weights == nil { weights = [:] }
            weights?[goal.rawValue] = min(100, newValue)
        }
    }
    subscript(day d: Int) -> Int {
        get { daysOff?[d] ?? 0 }
        set {
            if daysOff == nil { daysOff = [:] }
            daysOff?[d] = newValue > 0 ? min(100, newValue) : nil
        }
    }
}

struct Preferences: Equatable, Codable, Sendable {
    // 1...5 are ordered ranks, absence is neutral, -1 excludes an entire set.
    var sports: [String: Int] = [:]
    var teachers: [String: Int] = [:]
    var classes: [Int: Int] = [:]
    var onlySports = false
    var alternatives: [String: Int]?
    var courses: [String: Int] {
        get { alternatives ?? [:] }
        set { alternatives = newValue.isEmpty ? nil : newValue }
    }
    var count: Int { sports.count + teachers.count + classes.count + courses.count }
    func rank(_ o: Offering) -> (sport: Int, section: Int, teacher: Int) {
        let t = o.people.compactMap { teachers[$0] }.min() ?? 0
        let s = o.sport.flatMap { sports[$0] } ?? 0
        return (s, classes[o.id] ?? 0, t)
    }
    func excludes(_ o: Offering) -> Bool {
        let r = rank(o)
        return (courses[o.code] ?? 0) < 0 || r.sport < 0 || r.section < 0 || r.teacher < 0
            || (onlySports && o.sport != nil && r.sport == 0)
    }
}

struct Group: Identifiable, Codable, Equatable, Sendable {
    var code: String
    var alt: [String] = []
    var priority = 2
    var lock: Int?
    var omit: Set<Int> = []
    var preferences: Preferences?
    // "*" is the common weight for this group. A specific course can override it.
    var localWeights: [String: [String: Int]]?
    // "*" covers every interchangeable course. Individual codes can add restrictions.
    var forbidden: [String: Set<Int>]?
    subscript(scope code: String) -> Set<Int> {
        get { forbidden?[code] ?? [] }
        set {
            var scopes = forbidden ?? [:]
            scopes[code] = newValue.isEmpty ? nil : newValue
            forbidden = scopes.isEmpty ? nil : scopes
        }
    }
    func forbids(_ o: Offering) -> Bool {
        guard let forbidden else { return false }
        return o.occupancy.contains {
            forbidden["*"]?.contains($0.cell) == true || forbidden[o.code]?.contains($0.cell) == true
        }
    }
    var id: String { code }
    var codes: [String] { [code] + alt }
    var required: Bool { lock != nil || priority == 0 }
    var tier: Int { lock == nil ? priority + 1 : 0 }
    var prefs: Preferences {
        get { preferences ?? Preferences() }
        set { preferences = newValue }
    }
    func unavailable(_ o: Offering, rules: Rules) -> String? {
        if o.slots.isEmpty { return "未公布时间" }
        if let lock, o.id != lock { return "已锁定其他班" }
        if o.occupancy.contains(where: { rules.blocked.contains($0.cell) }) { return "与无课时段冲突" }
        if forbids(o) { return "与本课禁排时段冲突" }
        if lock == o.id { return nil }
        if let warning = o.warning { return warning }
        if omit.contains(o.id) || prefs.excludes(o) { return "已排除" }
        return nil
    }
    mutating func clean(_ catalog: Catalog) {
        let records = catalog.all(self)
        let ids = Set(records.map(\.id))
        let people = Set(records.flatMap(\.people))
        let sports = Set(records.compactMap(\.sport))
        if let lock, !ids.contains(lock) { self.lock = nil }
        omit.formIntersection(ids)
        if let lock { omit.remove(lock) }
        prefs.classes = prefs.classes.filter { ids.contains($0.key) && $0.value != 0 }
        prefs.sports = prefs.sports.filter { sports.contains($0.key) && $0.value != 0 }
        prefs.teachers = prefs.teachers.filter { people.contains($0.key) && $0.value != 0 }
        prefs.courses =
            alt.isEmpty ? [:] : prefs.courses.filter { codes.contains($0.key) && $0.value != 0 }
        forbidden = forbidden?.filter { ($0.key == "*" || codes.contains($0.key)) && !$0.value.isEmpty }
        if alt.isEmpty, forbidden?["*"] != nil {
            self[scope: code].formUnion(self[scope: "*"])
            self[scope: "*"] = []
        }
        if forbidden?.isEmpty == true { forbidden = nil }
        if sports.isEmpty { prefs.onlySports = false }
        tidyWeights(hasSports: !sports.isEmpty)
    }
}

struct Config: Equatable, Codable, Sendable {
    var groups: [Group] = []
    var rules = Rules()
    var codes: Set<String> { Set(groups.flatMap(\.codes)) }
    func validate(_ catalog: Catalog) throws {
        let invalid = DataError.invalid("课表设置不属于本学期，或包含无效的课程、班级或偏好。")
        guard codes.count == groups.flatMap(\.codes).count,
            codes.allSatisfy({ catalog.index[$0] != nil }),
            rules.valid, rules.blocked.allSatisfy({ (0..<77).contains($0) }), (rules.cap ?? 1) > 0
        else { throw invalid }
        for g in groups {
            let all = catalog.all(g)
            let ids = Set(all.map(\.id))
            guard g.validWeights, (0...3).contains(g.priority), g.omit.isSubset(of: ids),
                (g.forbidden ?? [:]).allSatisfy({ scope, cells in
                    (scope == "*" || g.codes.contains(scope)) && cells.allSatisfy({ (0..<77).contains($0) })
                }),
                Set(g.prefs.courses.keys).isSubset(of: Set(g.codes)),
                g.prefs.courses.values.allSatisfy({ $0 == -1 || (1...5).contains($0) }),
                Set(g.prefs.classes.keys).isSubset(of: ids),
                Set(g.prefs.teachers.keys).isSubset(of: Set(all.flatMap(\.people))),
                Set(g.prefs.sports.keys).isSubset(of: Set(all.compactMap(\.sport))),
                (Array(g.prefs.teachers.values) + Array(g.prefs.sports.values)
                    + Array(g.prefs.classes.values))
                    .allSatisfy({ $0 == -1 || (1...5).contains($0) })
            else { throw invalid }
            if let lock = g.lock,
                !ids.contains(lock) || g.omit.contains(lock) || catalog.sections[lock].slots.isEmpty
            {
                throw invalid
            }
        }
    }
}
