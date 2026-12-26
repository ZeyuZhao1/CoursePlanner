import Foundation

/// Describe differences from the original first recommendation, even after sorting or selecting another plan.
struct PlanDifference {
    let brief: String
    let details: String

    init(_ plan: Plan, from first: Plan?, catalog: Catalog) {
        guard let first, first.ids != plan.ids else {
            brief = "首套推荐"
            details = "其他方案都与方案 1 比较，天数和节数按全学期统计。"
            return
        }
        var courses: [String] = []
        var projects: [String] = []
        var options: [String] = []
        var classes: [String] = []
        for (before, after) in zip(first.ids, plan.ids) where before != after {
            switch (before.map { catalog.sections[$0] }, after.map { catalog.sections[$0] }) {
            case (nil, let row?):
                courses.append("新增 \(row.name)")
            case (let row?, nil):
                courses.append("未排 \(row.name)")
            case (let old?, let new?):
                if old.code != new.code {
                    courses.append("\(old.code) 改选 \(new.code)")
                } else if let sport = new.sport, !sport.isEmpty, sport != old.sport {
                    projects.append("改选\(sport)")
                } else if Set(old.people) != Set(new.people) {
                    options.append(new.people.isEmpty ? "\(new.code) 教师待定" : "\(new.code) 改由\(new.teachers)授课")
                }
                if old.occupancy != new.occupancy {
                    if let slot = new.slots.first(where: { slot in !old.slots.contains { $0.timing == slot.timing } }) {
                        classes.append("\(new.code) 改到\(slot.timing)")
                    } else {
                        classes.append("\(new.code) 调整上课时间")
                    }
                } else if old.code == new.code && old.sport == new.sport && Set(old.people) == Set(new.people) {
                    classes.append("\(new.code) 改选 \(new.shortTitle)")
                }
            case (nil, nil): break
            }
        }

        let a = first.stats
        let b = plan.stats
        let metrics = [
            ("早八", b.early - a.early, "天"), ("晚课", b.late - a.late, "天"),
            ("到校", b.days - a.days, "天"), ("空档", b.gaps - a.gaps, "节"),
            ("周末上课", b.weekend - a.weekend, "天"),
        ]
        let time = metrics.filter { $0.1 < 0 }.map { "\($0.0)少\(-$0.1)\($0.2)" }
        let costs = metrics.filter { $0.1 > 0 }.map { "\($0.0)多\($0.1)\($0.2)" }
        let free = b.freeDays.filter { !a.freeDays.contains($0) }.map { weekNames[$0] + "全空" }
        let choices = projects + courses + options
        let changes = free + time + choices + classes + costs
        let lead = changes.first ?? "班级有变化"
        let secondary = costs.first ?? (free + time + choices).dropFirst().first
        if let secondary, secondary != lead, lead.count + secondary.count + 3 <= 18 {
            brief = "\(lead) · \(secondary)"
        } else {
            brief = lead.count > 18 ? String(lead.prefix(17)) + "…" : lead
        }
        details = "与方案 1 相比（全学期）\n" + changes.joined(separator: "\n")
    }
}
