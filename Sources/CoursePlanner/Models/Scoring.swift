import Foundation

// Count only interior periods. A fully free half-day stays usable as a block.
enum GapMask {
    static let table: [UInt16] = (0..<2048).map { raw in
        let bits = UInt16(raw)
        guard bits != 0 else { return 0 }
        let end: UInt16 = (1 << (16 - bits.leadingZeroBitCount)) - 1
        let start: UInt16 = (1 << bits.trailingZeroBitCount) - 1
        var gaps = (end ^ start) & ~bits
        if bits & 0x00f == 0 { gaps &= ~0x00f }
        if bits & 0x0f0 == 0 { gaps &= ~0x0f0 }
        return gaps
    }
}

// Each day has 16 consecutive bits, one per teaching week. The top 16 bits are unused.
typealias Dates = UInt128

struct Stats: Equatable, Sendable {
    var early: Int, late: Int, days: Int, gaps: Int, load: Int, weekend: Int
    var dayHits: SIMD8<Int>
    let weekly: WeeklyLoad

    init(dates: Dates, late: Dates, early: Dates, load: Int, gaps: Int, additionalEarly: Int = 0) {
        weekly = WeeklyLoad(mornings: early, evenings: late)
        self.early = early.nonzeroBitCount + additionalEarly
        self.late = late.nonzeroBitCount
        self.days = dates.nonzeroBitCount
        self.gaps = gaps
        self.load = load
        self.weekend = (dates >> 80).nonzeroBitCount
        var byDay = SIMD8<Int>(repeating: 0)
        for d in 0..<7 {
            byDay[d] = UInt16(truncatingIfNeeded: dates >> (16 * d)).nonzeroBitCount
        }
        dayHits = byDay
    }

    var lightest: Int { (0..<5).min { dayHits[$0] < dayHits[$1] }! }
    var freeDays: [Int] { (0..<5).filter { dayHits[$0] == 0 } }
    func restDays(_ rules: Rules) -> [Int] {
        rules.preferredDays + ((rules.freeWeekday ?? 0) > 0 ? [lightest] : [])
    }
    func freeSummary(_ day: Int) -> String {
        dayHits[day] == 0 ? "\(weekNames[day])全空" : "\(weekNames[day])空 \(16-dayHits[day])/16 周"
    }
    func summary(_ rules: Rules) -> String {
        let days = rules.preferredDays.sorted { rules[day: $0] > rules[day: $1] }
        if let d = days.first { return freeSummary(d) + (days.count > 1 ? " 等" : "") }
        if (rules.freeWeekday ?? 0) > 0 { return freeSummary(lightest) }
        if !freeDays.isEmpty { return freeDays.map { weekNames[$0] }.joined(separator: "、") + "全空" }
        return "空档 \(gaps) 节"
    }
    func measure(_ goal: Goal) -> Int {
        switch goal {
        case .early: early
        case .late: late
        case .days: days
        case .gaps: gaps
        case .balance: load
        case .weekend: weekend
        }
    }
    static func measure(_ calendar: [UInt16]) -> Stats {
        var dates = Dates.zero
        var late = Dates.zero
        var early = Dates.zero
        var load = 0
        var gaps = 0
        for (d, p) in calendar.enumerated() where p != 0 {
            dates |= 1 << d
            if p & 1 != 0 { early |= 1 << d }
            if p >= 256 { late |= 1 << d }
            let n = p.nonzeroBitCount
            gaps += GapMask.table[Int(p)].nonzeroBitCount
            load += n * n
        }
        return Stats(dates: dates, late: late, early: early, load: load, gaps: gaps)
    }
}

enum Metric: Hashable, Sendable {
    case goal(Goal)
    case day(Int)
    case anyWeekday
    func value(_ s: Stats) -> Int {
        switch self {
        case .goal(let g): s.measure(g)
        case .day(let day): s.dayHits[day]
        case .anyWeekday: s.dayHits[s.lightest]
        }
    }
    var label: String {
        switch self {
        case .goal(let g): g.rawValue
        case .day(let d): weekNames[d] + "留空"
        case .anyWeekday: "任一固定工作日留空"
        }
    }
}

struct TimeWeights: Sendable {
    let entries: [(Metric, Int)]
    init(_ rules: Rules) {
        var items: [(Metric, Int)] = []
        for g in Goal.allCases where rules[g] > 0 { items.append((.goal(g), rules[g])) }
        for d in rules.preferredDays { items.append((.day(d), rules[day: d])) }
        if let weight = rules.freeWeekday, weight > 0 { items.append((.anyWeekday, weight)) }
        entries = items
    }
    func cost(_ stats: Stats) -> Int {
        var result = 0
        for (metric, weight) in entries { result += metric.value(stats) * weight }
        return result
    }
}
