import Foundation

// Bit w of each 16-bit lane is one actual teaching date. OR combines classes
// on the same date, including separate evening lectures and lab sections.
struct WeeklyLoad: Equatable, Sendable {
    var mornings: Dates = 0
    var evenings: Dates = 0

    init(mornings: Dates = 0, evenings: Dates = 0) {
        self.mornings = mornings
        self.evenings = evenings
    }

    init(_ rows: [Offering]) {
        for row in rows {
            for slot in row.slots {
                let dates = Dates(slot.mask) << (slot.day * 16)
                if slot.start == 1 { mornings |= dates }
                if slot.end >= 9 { evenings |= dates }
            }
        }
    }

    func adding(_ other: WeeklyLoad) -> Self {
        Self(mornings: mornings | other.mornings, evenings: evenings | other.evenings)
    }

    static func count(_ dates: Dates, week: Int) -> Int {
        guard (1...16).contains(week) else { return 0 }
        let mondays: Dates = 0x0001_0001_0001_0001_0001_0001_0001
        return ((dates >> (week - 1)) & mondays).nonzeroBitCount
    }

    // Sum seven weekday masks into three bit planes for 16 independent
    // counters. Test the largest value without allocating a weekly array.
    static func peak(_ dates: Dates) -> Int {
        guard dates != 0 else { return 0 }
        var ones: UInt16 = 0
        var twos: UInt16 = 0
        var fours: UInt16 = 0
        var remaining = dates
        for _ in 0..<7 {
            let day = UInt16(truncatingIfNeeded: remaining)
            let carry = day & ones
            fours |= twos & carry
            twos ^= carry
            ones ^= day
            remaining >>= 16
        }
        if fours != 0 {
            let six = fours & twos
            if six != 0 { return six & ones == 0 ? 6 : 7 }
            return fours & ones == 0 ? 4 : 5
        }
        return twos == 0 ? 1 : (twos & ones == 0 ? 2 : 3)
    }
    var maxEarly: Int { Self.peak(mornings) }
    var maxLate: Int { Self.peak(evenings) }
    func early(_ week: Int) -> Int { Self.count(mornings, week: week) }
    func late(_ week: Int) -> Int { Self.count(evenings, week: week) }
}

struct WeeklyCaps: Sendable, Equatable, Codable {
    var early: Int?
    var late: Int?
    var active: Bool { (early ?? 7) < 7 || (late ?? 7) < 7 }
    var valid: Bool { (0...7).contains(early ?? 7) && (0...7).contains(late ?? 7) }
    var summary: String {
        [early.map { "早八 ≤ \($0) 天" }, late.map { "晚课 ≤ \($0) 天" }].compactMap { $0 }.joined(separator: " · ")
    }
    func allows(_ load: WeeklyLoad) -> Bool {
        if let early, load.maxEarly > early { return false }
        if let late, load.maxLate > late { return false }
        return true
    }
    func violation(_ load: WeeklyLoad) -> String? {
        guard !allows(load) else { return nil }
        for w in 1...16 {
            if let early, load.early(w) > early { return "第 \(w) 周早八超过 \(early) 天上限" }
            if let late, load.late(w) > late { return "第 \(w) 周晚课超过 \(late) 天上限" }
        }
        return nil
    }
}
