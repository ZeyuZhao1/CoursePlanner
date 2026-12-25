import SwiftUI

struct CatalogSheet: View {
    let store: Planner
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var selected: [String] = []
    @State private var category = ""
    @State private var availableOnly = false

    private var results: [String] {
        let db = store.db
        return db.find(text).filter { c in
            (category.isEmpty || db.course(c).category == category)
                && (!availableOnly || db.offerings(c).contains { $0.warning == nil && !$0.slots.isEmpty })
        }
    }
    var body: some View {
        let db = store.db
        let codes = results
        let added = store.config.codes
        VStack(spacing: 14) {
            SheetTitle(title: "添加课程", subtitle: "\(db.codes.count) 门课程 · \(db.sections.count) 个教学班")
            HStack {
                SearchField(prompt: "搜课程名、代码、老师、院系或体育项目", text: $text, autofocus: true)
                Picker("类别", selection: $category) {
                    Text("所有类别").tag("")
                    ForEach(Set(db.sections.map(\.category)).filter { !$0.isEmpty }.sorted(), id: \.self) {
                        Text($0).tag($0)
                    }
                }.labelsHidden().frame(width: 132)
                Toggle("可自动排课", isOn: $availableOnly)
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(codes, id: \.self) { code in
                        let included = added.contains(code)
                        let checked = selected.contains(code)
                        Button {
                            if checked { selected.removeAll { $0 == code } } else { selected.append(code) }
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: (included || checked) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3).foregroundStyle(checked ? Color.accentColor : Color.secondary)
                                CatalogLabel(db: db, code: code, text: text)
                                if included { Text("已添加").foregroundStyle(.secondary) }
                            }.padding(11).background(
                                checked ? Color.accentColor.opacity(0.1) : .clear, in: .rect(cornerRadius: 10)
                            )
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(included)
                        Divider().padding(.leading, 42)
                    }
                    if codes.isEmpty { ContentUnavailableView.search(text: text) }
                }
            }
            HStack {
                Text("\(codes.count) 门匹配  ·  已选 \(selected.count) 门").foregroundStyle(.secondary).monospacedDigit()
                if !selected.isEmpty { Button("清除选择") { selected = [] }.buttonStyle(.link) }
                Spacer()
                CancelButton()
                DoneButton(title: selected.isEmpty ? "添加课程" : "添加 \(selected.count) 门") {
                    var c = store.config
                    c.groups += selected.map { Group(code: $0) }
                    store.apply(c)
                    dismiss()
                }.disabled(selected.isEmpty)
            }
        }.padding(22).frame(width: 760, height: 570)
    }
}

struct CatalogLabel: View {
    let db: Catalog
    let code, text: String
    var body: some View {
        let course = db.course(code)
        let options = db.offerings(code)
        let usable = options.filter { $0.warning == nil && !$0.slots.isEmpty }.count
        let match = options.first {
            !$0.title.isEmpty && !$0.name.localizedCaseInsensitiveContains(text)
                && ($0.title + $0.teachers).localizedCaseInsensitiveContains(text)
        }
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(course.name).font(.headline).lineLimit(1)
                    Text(code).font(.callout).foregroundStyle(.secondary)
                }
                Text(
                    [course.dept, course.category, match?.shortTitle ?? "", match?.teachers ?? ""].filter {
                        !$0.isEmpty
                    }.joined(separator: " · ")
                )
                .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text("\(numberText(course.credits)) 学分 · \(options.count) 班")
                Text(usable > 0 ? "\(usable) 班可自动排" : (options.allSatisfy { $0.slots.isEmpty } ? "时间待定" : "需手动核对"))
                    .font(.caption).foregroundStyle(usable > 0 ? Color.secondary : Color.orange)
            }
        }
    }
}
