import SwiftUI

func courseColor(_ index: Int) -> Color {
    let palette: [Color] = [
        .blue, .teal, .orange, .indigo, .pink, .green, .purple, .brown, .cyan, .mint, .red, .yellow,
    ]
    return palette[index % palette.count]
}

func courseSymbol(_ name: String) -> String {
    let pairs = [
        ("体育", "figure.run"), ("数学", "function"), ("化学", "flask"), ("实验", "testtube.2"), ("物理", "atom"),
        ("计算机", "chevron.left.forwardslash.chevron.right"), ("英语", "character.bubble"), ("编程", "terminal"),
        ("生物", "leaf"),
    ]
    return pairs.first { name.contains($0.0) }?.1 ?? "book.closed"
}

struct CourseIcon: View {
    let name: String, index: Int
    var size: CGFloat = 32
    var body: some View {
        let color = courseColor(index)
        Image(systemName: courseSymbol(name)).font(.system(size: size * 0.47, weight: .medium))
            .foregroundStyle(color).frame(width: size, height: size)
            .background(color.opacity(0.13), in: .rect(cornerRadius: size * 0.29))
    }
}

struct SheetTitle: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.title2.bold()).lineLimit(1)
            Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(2)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SearchField: View {
    let prompt: String
    @Binding var text: String
    @FocusState private var focus: Bool
    var autofocus = false
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text).textFieldStyle(.plain).focused($focus)
            if !text.isEmpty {
                Button {
                    text = ""
                    focus = true
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain).accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, 10).frame(height: 32)
        .background(.quaternary.opacity(0.55), in: .rect(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9).stroke(focus ? Color.accentColor.opacity(0.65) : .clear, lineWidth: 2)
        )
        .onAppear { if autofocus { focus = true } }
    }
}

struct RankPicker: View {
    let name: String
    @Binding var rank: Int
    var body: some View {
        Picker(name, selection: $rank) {
            ForEach(0...5, id: \.self) { Text(rankName($0)).tag($0) }
            Divider()
            Text("排除").tag(-1)
        }
        .labelsHidden().frame(width: 90)
        .tint(rank < 0 ? .red : (rank > 0 ? .accentColor : .secondary))
        .accessibilityLabel("优先级")
        .help("可并列首选。已排序时，不限比末档低一档。选排除可跳过。")
    }
}

func rankBinding<Key: Hashable & Sendable>(_ values: Binding<[Key: Int]>, _ key: Key) -> Binding<Int> {
    Binding(
        get: { values.wrappedValue[key] ?? 0 },
        set: {
            values.wrappedValue[key] = $0 == 0 ? nil : $0
        })
}

struct DoneButton: View {
    let title: String
    var action: () -> Void
    var body: some View {
        Button(title, action: action).accessibilityLabel(title)
            .buttonStyle(.glassProminent).controlSize(.large).keyboardShortcut(.defaultAction)
    }
}

struct CancelButton: View {
    @Environment(\.dismiss) private var dismiss
    var text = "取消"
    var body: some View {
        Button(text) { dismiss() }.accessibilityLabel(text).buttonStyle(.glass).controlSize(.large).keyboardShortcut(
            .cancelAction)
    }
}
