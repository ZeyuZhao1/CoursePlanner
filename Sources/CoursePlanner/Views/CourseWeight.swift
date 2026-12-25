import SwiftUI

struct WeightControl: View {
    let name: String
    @Binding var value: Int
    // SwiftUI can echo the initial numeric value when a field receives focus.
    // Only edits should create local overrides or turn off inheritance.
    private func update(_ number: Int) {
        let next = min(100, max(0, number))
        if value != next { value = next }
    }
    var body: some View {
        HStack(spacing: 12) {
            Slider(
                value: Binding(get: { Double(value) }, set: { update(Int($0.rounded())) }),
                in: 0...100
            ) {
                Text(name + "权重")
            }.labelsHidden().accessibilityLabel(name + "权重")
            TextField(
                "0",
                value: Binding(get: { value }, set: { update($0) }),
                format: .number.grouping(.never)
            )
            .monospacedDigit().multilineTextAlignment(.trailing).frame(width: 46)
            .textFieldStyle(.roundedBorder).accessibilityLabel(name + "权重数值")
        }
    }
}

struct CourseWeight: View {
    @Binding var group: Group
    let kind: ChoiceKind
    let rules: Rules
    @State private var selected = "*"
    private var canChooseCode: Bool { !group.alt.isEmpty && kind != .course }
    private var scope: String { canChooseCode && group.codes.contains(selected) ? selected : "*" }
    private var inherited: Int {
        scope == "*" ? rules[choice: kind] : group.weight(kind, for: "*", rules: rules)
    }
    private var custom: Bool { group[weight: kind, scope: scope] != nil }
    private var weight: Binding<Int> {
        Binding(
            get: { group.weight(kind, for: scope, rules: rules) },
            set: { group[weight: kind, scope: scope] = $0 })
    }
    private var source: String {
        scope != "*" && group[weight: kind, scope: "*"] != nil ? "整组" : "全局"
    }

    var body: some View {
        if rules.isStrict || group.lock != nil {
            Label(
                group.lock != nil ? "已锁定教学班，解除锁定后可调整权重。" : "已启用先选班模式。要使用权重，请在排课规则中选择联合加权。",
                systemImage: group.lock == nil ? "info.circle" : "lock"
            )
            .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 14) {
                Text(kind.title + "权重").fontWeight(.medium)
                if canChooseCode {
                    Picker("权重范围", selection: $selected) {
                        Text("整组").tag("*")
                        ForEach(group.codes, id: \.self) { code in Text(code).tag(code) }
                    }.labelsHidden().frame(width: 104)
                }
                WeightControl(name: "本课" + kind.title, value: weight)
                if custom {
                    Button("恢复\(source) \(inherited)") { group[weight: kind, scope: scope] = nil }
                        .buttonStyle(.link).frame(width: 104, alignment: .trailing)
                } else {
                    Text("跟随" + source).foregroundStyle(.secondary).frame(width: 104, alignment: .trailing)
                }
            }.help("设置 0–100，只调整这一项。每降一档增加 \(weight.wrappedValue * 16) 分，需要先给选项设置顺位。")
        }
    }
}
