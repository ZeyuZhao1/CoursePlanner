import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum ExportKind { case png, csv, backup }

struct ExportView: View {
    let db: Catalog
    let config: Config
    let plan: Plan
    let week: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                Text("我的课表").font(.title.bold())
                Spacer()
                Text(week == 0 ? "全学期" : "第 \(week) 周").font(.title2)
            }
            WeekGrid(
                events: Meeting.placements(plan, db, week), blocked: config.rules.blocked, week: week,
                restDays: plan.stats.restDays(config.rules)
            ) { _ in }
            HStack {
                Text(
                    "全学期　早八 \(plan.stats.early) 天　晚课 \(plan.stats.late) 天　课间空档 \(plan.stats.gaps) 节　到校 \(plan.stats.days) 天"
                )
                Spacer()
                if let d = plan.stats.restDays(config.rules).first { Text(plan.stats.freeSummary(d)) }
            }.font(.headline)
            Text(
                "\(plan.count)/\(config.groups.count) 门  ·  \(numberText(plan.credits)) 学分"
                    + (plan.incomplete(config) ? "  ·  必选或锁班未满足" : "")
            )
            .foregroundStyle(.secondary)
        }
        .padding(28).frame(width: 1320, height: 1050)
        .background(.white).environment(\.colorScheme, .light)
    }
}

enum Outputs {
    @MainActor static func image(_ view: ExportView) throws -> Data {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let cg = renderer.cgImage,
            let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
        else {
            throw DataError.invalid("生成图片失败")
        }
        return data
    }
    static func csv(_ plan: Plan, _ config: Config, _ db: Catalog) -> Data {
        func format(_ row: [String]) -> String {
            row.map { raw in
                let value = raw.first.map { "=+-@".contains($0) } == true ? "'" + raw : raw
                return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }.joined(separator: ",") + "\r\n"
        }
        var text =
            "\u{feff}"
            + format([
                "申请课程", "优先级", "课程代码", "课程名称", "教学班", "学分", "授课语言", "教学任务", "教师", "周次", "星期", "开始节次", "结束节次", "地点",
                "选课要求", "面向对象", "限制对象", "开课院系", "容量", "已选", "备注",
            ])
        for (g, id) in zip(config.groups, plan.ids) {
            let origin = [db.course(g.code).name, priorityNames[g.priority]]
            guard let id else {
                text += format(origin + [g.code] + Array(repeating: "", count: 17) + ["未排入"])
                continue
            }
            let row = db.sections[id]
            let prefix = origin + [row.code, row.name, row.title, numberText(row.credits), row.lang]
            let end = [
                row.note, row.target, row.limit, row.dept, row.capacity.map(String.init) ?? "",
                row.enrolled.map(String.init) ?? "", row.warning ?? "",
            ]
            for s in row.slots {
                let place = [
                    s.task, s.teacher.isEmpty ? row.teachers : s.teacher, s.weeks, weekNames[s.day], String(s.start),
                    String(s.end), s.room,
                ]
                text += format(prefix + place + end)
            }
        }
        return Data(text.utf8)
    }
}

extension Planner {
    func export(_ format: ExportKind) {
        let dialog = NSSavePanel()
        dialog.canCreateDirectories = true
        switch format {
        case .png:
            dialog.allowedContentTypes = [.png]
            dialog.nameFieldStringValue = "方案\(active+1)-" + (week == 0 ? "全学期" : "第\(week)周") + ".png"
        case .csv:
            dialog.allowedContentTypes = [.commaSeparatedText]
            dialog.nameFieldStringValue = "方案\(active+1)-明细.csv"
        case .backup:
            dialog.allowedContentTypes = [.json]
            dialog.nameFieldStringValue = "排课备份.json"
        }
        guard dialog.runModal() == .OK, let url = dialog.url else { return }
        do {
            let data: Data
            switch format {
            case .png:
                guard let plan else { return }
                data = try Outputs.image(ExportView(db: db, config: config, plan: plan, week: week))
            case .csv:
                guard let plan else { return }
                data = Outputs.csv(plan, config, db)
            case .backup: data = try archive.data()
            }
            try data.write(to: url, options: .atomic)
        } catch { message = "导出失败，\(error.localizedDescription)" }
    }

    func importFile() {
        let dialog = NSOpenPanel()
        dialog.allowedContentTypes = [.json]
        dialog.allowsMultipleSelection = false
        dialog.message = "选择本学期的排课备份。导入后可撤销。"
        guard dialog.runModal() == .OK, let url = dialog.url else { return }
        do {
            replace(try Archive.load(Data(contentsOf: url), catalog: db))
        } catch { message = "未导入备份，\(error.localizedDescription)" }
    }
}
