import CryptoKit
import Foundation

let weekNames = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
let priorityNames = ["必选", "优先", "普通", "备选"]
let rankNames = ["不限", "首选", "次选", "第 3", "第 4", "第 5"]
func rankName(_ value: Int) -> String { value < 0 ? "排除" : rankNames[value] }
func numberText(_ num: Double) -> String {
    num.formatted(.number.precision(.fractionLength(0...2)))
}

enum DataError: LocalizedError {
    case invalid(String)
    var errorDescription: String? {
        switch self {
        case .invalid(let info): return info
        }
    }
}

struct Slot: Decodable, Hashable, Sendable {
    let weeks: String
    let day, start, end: Int
    let room, task, teacher: String
    var timing: String { "\(weekNames[day]) \(start)" + (end > start ? "–\(end)" : "") + " 节" }
    var cells: ClosedRange<Int> { (day * 11 + start - 1)...(day * 11 + end - 1) }
    var periods: UInt16 { (1 << end) - (1 << (start - 1)) }
    var mask: UInt16 { Self.parseWeeks(weeks) ?? 0 }

    // 单双周只修饰对应的片段，例如 6,7-11单周 包括第 6 周。
    static func parseWeeks(_ input: String) -> UInt16? {
        var bits: UInt16 = 0
        for part in input.dropLast(input.hasSuffix("周") ? 1 : 0).split(
            separator: ",", omittingEmptySubsequences: false)
        {
            let parity = part.last == "单" ? 1 : (part.last == "双" ? 0 : -1)
            let pair = part.dropLast(parity < 0 ? 0 : 1).split(
                separator: "-", omittingEmptySubsequences: false)
            guard (1...2).contains(pair.count), let a = Int(pair[0]), let b = Int(pair.last!),
                a >= 1, b <= 16, a <= b
            else { return nil }
            for w in a...b where parity < 0 || w % 2 == parity { bits |= 1 << (w - 1) }
        }
        return bits == 0 ? nil : bits
    }
}

struct Occupancy: Hashable, Sendable {
    let cell: Int
    let weeks: UInt16
}

struct Offering: Decodable, Identifiable, Sendable {
    let code, name, title, level, category, kind: String
    let credits, hours: Double
    let lang, teachers, note, target, limit, dept, english: String
    let capacity, enrolled: Int?
    let parent: Bool
    let slots: [Slot]
    var id = -1
    var people: [String] = []
    var sport: String?
    var warning: String?
    var occupancy: [Occupancy] = []
    var shortTitle = ""
    private enum CodingKeys: String, CodingKey {
        case code, name, title, level, category, kind, credits, hours, lang, teachers, note, target,
            limit, dept,
            english, capacity, enrolled, parent, slots
    }
    var timeText: String {
        var seen: Set<String> = []
        return slots.map(\.timing).filter { seen.insert($0).inserted }.joined(separator: "、")
    }
    var availability: String {
        if let capacity { return "已选 \(enrolled ?? 0) / \(capacity)" }
        return "容量未公布"
    }
    var detailText: String {
        [
            title, teachers, lang, dept, category, kind, availability, warning,
            target.isEmpty ? nil : "面向 \(target)", limit.isEmpty ? nil : "限制 \(limit)", note,
        ]
        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
    mutating func prepare(id: Int) throws {
        self.id = id
        people = teachers.components(separatedBy: "、").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter {
                !$0.isEmpty
            }
        if name.hasPrefix("体育"), let last = title.components(separatedBy: "-").last, last.hasSuffix("班") {
            shortTitle = last
            sport = last.replacingOccurrences(of: "[0-9]*班$", with: "", options: .regularExpression)
        } else {
            let labels = title.components(separatedBy: "-").filter {
                $0.hasSuffix("班") || $0.hasSuffix("组")
            }
            shortTitle =
                labels.isEmpty
                ? (title.hasPrefix(name + "-") ? String(title.dropFirst(name.count + 1)) : code)
                : labels.joined(separator: " · ")
        }
        if parent {
            warning = "仅主课，建议选择含实验的分组"
        } else if let capacity, capacity <= (enrolled ?? 0) {
            warning = "课程库中无余量"
        } else if !target.isEmpty || !limit.isEmpty
            || ["仅向", "仅面向", "限定", "不开放选课", "仅限", "留学生专"].contains(where: { (note + title).contains($0) })
        {
            warning = "需确认选课资格"
        }
        var byCell: [Int: UInt16] = [:]
        for s in slots {
            let m = s.mask
            guard (0..<7).contains(s.day), s.start >= 1, s.end <= 11, s.start <= s.end, m != 0 else {
                throw DataError.invalid("无法解析 \(title) 的时间 \(s.weeks)")
            }
            for cell in s.cells {
                guard byCell[cell, default: 0] & m == 0 else { throw DataError.invalid("\(title) 班内时间重叠") }
                byCell[cell, default: 0] |= m
            }
        }
        occupancy = byCell.keys.sorted().map { Occupancy(cell: $0, weeks: byCell[$0]!) }
    }
    func overlaps(_ other: Offering) -> Bool {
        occupancy.contains { a in
            other.occupancy.contains { $0.cell == a.cell && $0.weeks & a.weeks != 0 }
        }
    }
}

struct Catalog: Sendable {
    let identifier: String
    let sections: [Offering]
    let index: [String: [Int]]
    let codes: [String]
    let search: [String: String]
    init(data: Data) throws {
        var all = try JSONDecoder().decode([Offering].self, from: data)
        guard !all.isEmpty else { throw DataError.invalid("课程库为空。") }
        identifier = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        var ids: [String: [Int]] = [:]
        var terms: [String: String] = [:]
        var ordered: [String] = []
        for i in all.indices {
            try all[i].prepare(id: i)
            let row = all[i]
            let code = row.code
            guard !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, code != "*",
                !row.name.isEmpty, !row.title.isEmpty, row.credits >= 0, row.hours >= 0
            else { throw DataError.invalid("第 \(i + 1) 个教学班的课程信息无效。") }
            if ids[code] == nil {
                ordered.append(code)
                terms[code] = [code, row.name, row.english, row.dept, row.category, row.kind].joined(
                    separator: " "
                )
                .lowercased()
            }
            terms[code, default: ""] +=
                " " + (row.title + " " + row.teachers + " " + row.lang).lowercased()
            ids[code, default: []].append(i)
        }
        sections = all
        index = ids
        codes = ordered
        search = terms
    }
    func course(_ code: String) -> Offering { sections[index[code]![0]] }
    func offerings(_ code: String) -> [Offering] { (index[code] ?? []).map { sections[$0] } }
    func all(_ g: Group) -> [Offering] { g.codes.flatMap(offerings) }
    func find(_ text: String) -> [String] {
        let fields = text.lowercased().split(whereSeparator: \.isWhitespace)
        if fields.isEmpty { return codes }
        return codes.filter { code in fields.allSatisfy { search[code]!.contains($0) } }
    }
}
