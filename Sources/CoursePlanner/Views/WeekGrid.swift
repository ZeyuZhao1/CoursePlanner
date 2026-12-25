import SwiftUI

struct Meeting: Identifiable {
    let index: Int
    let row: Offering
    var slots: [Slot]
    var col = 0, columns = 1
    var first: Slot { slots[0] }
    var id: String { "\(index)-\(first.day)-\(first.start)-\(first.end)" }
    var title: String {
        if row.sport != nil { return row.shortTitle }
        if first.task.contains("实验") { return row.code + " 实验" }
        return row.name
    }
    func unique(_ list: [String]) -> String {
        var seen: Set<String> = []
        return list.filter { !$0.isEmpty && seen.insert($0).inserted }.joined(separator: "、")
    }
    var who: String {
        let names = unique(slots.map(\.teacher))
        return names.isEmpty ? row.teachers : names
    }
    var briefTeacher: String {
        if who.count <= 16 || row.people.isEmpty { return who }
        let listed = row.people.prefix(2).joined(separator: "、")
        if listed.count <= 13 && (row.people.count > 2 || who.contains(" ")) { return listed + "等" }
        return who
    }
    var whereText: String { unique(slots.map(\.room)) }
    var weeks: String { slots.reduce(UInt16(0)) { $0 | $1.mask } == UInt16.max ? "" : unique(slots.map(\.weeks)) }
    var tip: String {
        ([row.title] + slots.map { "\($0.weeks)  \($0.timing)  \($0.room)  \($0.teacher)" } + [row.note])
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }
    static func placements(_ plan: Plan, _ db: Catalog, _ week: Int) -> [Meeting] {
        var merged: [String: Meeting] = [:]
        for (i, id) in plan.ids.enumerated() {
            guard let id else { continue }
            let row = db.sections[id]
            for t in row.slots where week == 0 || t.mask & (1 << (week - 1)) != 0 {
                let event = Meeting(index: i, row: row, slots: [t])
                if merged[event.id] != nil { merged[event.id]!.slots.append(t) } else { merged[event.id] = event }
            }
        }
        // Distinct weeks can share some or all periods. Lay out concurrent intervals
        // in parallel lanes only within their connected component in semester view.
        var result: [Meeting] = []
        for day in 0..<7 {
            let sorted = merged.values.filter { $0.first.day == day }.sorted {
                ($0.first.start, $0.first.end, $0.index) < ($1.first.start, $1.first.end, $1.index)
            }
            var ends: [Int] = []
            var begin = result.count
            for var event in sorted {
                if ends.allSatisfy({ $0 < event.first.start }) {
                    for k in begin..<result.count { result[k].columns = ends.count }
                    ends.removeAll()
                    begin = result.count
                }
                let lane = ends.firstIndex { $0 < event.first.start } ?? ends.count
                if lane == ends.count { ends.append(event.first.end) } else { ends[lane] = event.first.end }
                event.col = lane
                result.append(event)
            }
            for k in begin..<result.count { result[k].columns = ends.count }
        }
        return result
    }
}

struct WeekGrid: View {
    let events: [Meeting]
    let blocked: Set<Int>
    let week: Int
    var alwaysWeekend = false
    var restDays: [Int] = []
    var choose: (Int) -> Void
    private var days: Int {
        alwaysWeekend || events.contains { $0.first.day >= 5 } || restDays.contains { $0 >= 5 }
            ? 7 : 5
    }
    private var spans: [ClosedRange<Int>] {
        var runs: [ClosedRange<Int>] = []
        for cell in blocked.sorted() where cell < days * 11 {
            if let prev = runs.last, prev.upperBound + 1 == cell, cell % 11 != 0 {
                runs[runs.count - 1] = prev.lowerBound...cell
            } else {
                runs.append(cell...cell)
            }
        }
        return runs
    }
    var body: some View {
        GeometryReader { reader in
            let inset: CGFloat = 42
            let header: CGFloat = 34
            let w = max(8, (reader.size.width - inset) / CGFloat(days))
            let h = max(8, (reader.size.height - header) / 11)
            ZStack(alignment: .topLeading) {
                gridBody(w, h, inset, header)
                ForEach(events) { event in
                    let width = w / CGFloat(event.columns)
                    let height = CGFloat(event.first.end - event.first.start + 1) * h
                    Button {
                        choose(event.index)
                    } label: {
                        CourseBlock(event: event, week: week, width: max(1, width - 6), height: max(1, height - 6))
                    }.buttonStyle(.plain).help(event.tip)
                        .accessibilityLabel(event.tip).accessibilityHint("打开偏好和教学班选择")
                        .offset(
                            x: inset + w * CGFloat(event.first.day) + width * CGFloat(event.col) + 3,
                            y: header + CGFloat(event.first.start - 1) * h + 3)
                }
            }.frame(width: reader.size.width, height: reader.size.height, alignment: .topLeading)
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.48), in: .rect(cornerRadius: 14))
        .clipShape(.rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.quaternary, lineWidth: 1))
    }
    @ViewBuilder private func gridBody(_ w: CGFloat, _ h: CGFloat, _ inset: CGFloat, _ header: CGFloat) -> some View {
        Text("节").font(.caption).foregroundStyle(.tertiary).frame(width: inset, height: header)
        ForEach(0..<days, id: \.self) { d in
            HStack(spacing: 4) {
                Text(weekNames[d])
                if restDays.contains(d) {
                    let free = !events.contains { $0.first.day == d }
                    Image(systemName: free ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(free ? Color.green : Color.secondary)
                        .help(free ? "已按偏好留空" : "尽量留空，当天仍有课程")
                }
            }.font(.callout.weight(.semibold)).foregroundStyle(d < 5 ? Color.primary : Color.secondary)
                .frame(width: w, height: header).offset(x: inset + CGFloat(d) * w)
            Rectangle().fill(.quaternary.opacity(0.68)).frame(width: 0.65).offset(x: inset + CGFloat(d) * w, y: header)
        }
        ForEach(0..<11, id: \.self) { r in
            let y = header + CGFloat(r) * h
            let strong = r == 0 || r == 4 || r == 8
            Text(String(format: "%02d", r + 1)).font(.system(.callout, design: .rounded).weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: inset, height: h).offset(y: y)
            Rectangle().fill(.quaternary.opacity(strong ? 1 : 0.62)).frame(height: strong ? 1.2 : 0.6).offset(y: y)
        }
        ForEach(spans, id: \.self) { span in
            let cell = span.lowerBound
            Label(span.count == 11 ? "全天禁排" : "禁排", systemImage: "minus.circle").font(.caption).foregroundStyle(
                .secondary
            )
            .frame(width: w - 6, height: h * CGFloat(span.count) - 6).background(
                .quaternary.opacity(0.45), in: .rect(cornerRadius: 6)
            )
            .offset(x: inset + w * CGFloat(cell / 11) + 3, y: header + h * CGFloat(cell % 11) + 3)
        }
    }
}

private struct CourseBlock: View {
    let event: Meeting
    let week: Int
    let width, height: CGFloat
    @State private var hovering = false
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let color = courseColor(event.index)
        let compact = width < 117
        let detail = week == 0 ? event.weeks : ""
        let line2 = (detail.isEmpty ? "" : detail + "  ") + event.briefTeacher
        let separate =
            week == 0 && height >= 120 && event.slots.count > 1 && event.slots.count <= 3
            && Set(event.slots.map(\.room)).count > 1
        let fontSize: CGFloat = width > 205 ? 15.5 : (compact ? 12 : 13.5)
        VStack(alignment: .leading, spacing: height > 78 ? 4 : 2) {
            Text(event.title).font(.system(size: fontSize, weight: .semibold))
                .lineLimit(height >= 85 ? 2 : 1).minimumScaleFactor(0.76)
            if height >= 42 {
                Text(line2).font(.system(size: fontSize - 1.5)).foregroundStyle(.primary.opacity(0.80)).lineLimit(1)
            }
            if separate {
                ForEach(event.slots, id: \.self) { slot in
                    Text(slot.weeks + "  " + slot.room).font(.system(size: fontSize - 2))
                        .foregroundStyle(.primary.opacity(0.76)).lineLimit(2)
                }
            } else if height >= 59 {
                Text(event.whereText.isEmpty ? "地点待定" : event.whereText).font(.system(size: fontSize - 2))
                    .foregroundStyle(.primary.opacity(0.68)).lineLimit(height > 105 ? 3 : 1)
            }
        }
        .padding(.leading, compact ? 8 : 12).padding(.trailing, 5).padding(.vertical, 4)
        .frame(width: width, height: height, alignment: .leading)
        .background(color.opacity(hovering ? 0.25 : (scheme == .dark ? 0.21 : 0.13)))
        .overlay(alignment: .leading) {
            Capsule().fill(color).frame(width: 3.5).padding(.vertical, 6).padding(.leading, 2)
        }
        .clipShape(.rect(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(color.opacity(hovering ? 0.66 : 0.17), lineWidth: 1))
        .contentShape(.rect(cornerRadius: 9)).onHover { hovering = $0 }
    }
}
