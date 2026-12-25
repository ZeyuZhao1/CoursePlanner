import Foundation

enum ChoiceKind: String, CaseIterable, Sendable, Identifiable {
    case teacher, section, sport, course
    var id: Self { self }
    var title: String {
        switch self {
        case .teacher: "授课老师"
        case .section: "教学班"
        case .sport: "体育项目"
        case .course: "替代课程"
        }
    }
    var defaultWeight: Int {
        switch self {
        case .teacher, .course: 32
        case .section: 40
        case .sport: 48
        }
    }
}

struct ChoiceCost: Sendable {
    let kind: ChoiceKind
    let rank, steps, weight: Int
    var total: Int { steps * weight * 16 }
}

struct TopPick: Hashable, Sendable {
    let group: String
    let kind: ChoiceKind
    let value: String
    func label(_ db: Catalog) -> String {
        if kind == .section, let id = Int(value) {
            let row = db.sections[id]
            return row.code + " " + row.shortTitle
        }
        return value
    }
}

extension Group {
    // A rank difference is a whole-term choice. Compare it to one occurrence
    // of a time goal each week. Zero ranks follow the last explicitly used rank.
    func charges(_ o: Offering, rules: Rules) -> [ChoiceCost] {
        guard lock == nil, !rules.isStrict, prefs.count > 0 else { return [] }
        let r = prefs.rank(o)
        var costs: [ChoiceCost] = []
        func add(_ kind: ChoiceKind, _ rank: Int, _ last: Int?) {
            guard let last, last > 0 else { return }
            let applied = weight(kind, for: o.code, rules: rules)
            costs.append(
                ChoiceCost(kind: kind, rank: rank, steps: rank > 0 ? rank - 1 : last, weight: applied))
        }
        add(.teacher, r.teacher, prefs.teachers.values.max())
        add(.section, r.section, prefs.classes.values.max())
        add(.sport, r.sport, prefs.sports.values.max())
        add(.course, prefs.courses[o.code] ?? 0, prefs.courses.values.max())
        return costs
    }
    func penalty(_ o: Offering, rules: Rules) -> Int {
        charges(o, rules: rules).reduce(0) { $0 + $1.total }
    }
    // Equal alternatives in older settings have no explicit course ranks.
    private func topCode(_ code: String) -> Bool {
        guard !alt.isEmpty else { return false }
        let rank = prefs.courses[code] ?? 0
        return rank == 1 || (rank == 0 && !prefs.courses.values.contains { $0 > 0 })
    }
    func picks(_ o: Offering) -> [TopPick] {
        var result: [TopPick] = []
        if topCode(o.code) { result.append(TopPick(group: code, kind: .course, value: o.code)) }
        if let s = o.sport, prefs.sports[s] == 1 { result.append(TopPick(group: code, kind: .sport, value: s)) }
        for teacher in o.people where prefs.teachers[teacher] == 1 {
            result.append(TopPick(group: code, kind: .teacher, value: teacher))
        }
        if prefs.classes[o.id] == 1 { result.append(TopPick(group: code, kind: .section, value: String(o.id))) }
        return result
    }
    var preferred: [TopPick] {
        var picks = codes.filter(topCode).map { TopPick(group: code, kind: .course, value: $0) }
        for (kind, ranks) in [(ChoiceKind.sport, prefs.sports), (.teacher, prefs.teachers)] {
            for key in ranks.keys.sorted() where ranks[key] == 1 {
                picks.append(TopPick(group: code, kind: kind, value: key))
            }
        }
        for id in prefs.classes.keys.sorted() where prefs.classes[id] == 1 {
            picks.append(TopPick(group: code, kind: .section, value: String(id)))
        }
        return picks
    }
}

extension Plan {
    func picks(_ c: Config, _ db: Catalog) -> [TopPick] {
        zip(c.groups, ids).flatMap { g, id in id.map { g.picks(db.sections[$0]) } ?? [] }
    }
}
