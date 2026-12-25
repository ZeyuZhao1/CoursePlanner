import Foundation

extension Group {
    subscript(weight kind: ChoiceKind, scope code: String) -> Int? {
        get { localWeights?[code]?[kind.rawValue] }
        set {
            var all = localWeights ?? [:]
            var values = all[code] ?? [:]
            values[kind.rawValue] = newValue.map { min(100, max(0, $0)) }
            all[code] = values.isEmpty ? nil : values
            localWeights = all.isEmpty ? nil : all
        }
    }
    func weight(_ kind: ChoiceKind, for code: String, rules: Rules) -> Int {
        self[weight: kind, scope: code] ?? self[weight: kind, scope: "*"] ?? rules[choice: kind]
    }
    var validWeights: Bool {
        (localWeights ?? [:]).allSatisfy { key, entries in
            (key == "*" || codes.contains(key))
                && entries.allSatisfy { name, value in
                    ChoiceKind(rawValue: name) != nil && (0...100).contains(value)
                        && (key == "*" || name != ChoiceKind.course.rawValue)
                }
        }
    }
    mutating func tidyWeights(hasSports: Bool) {
        guard var values = localWeights else { return }
        values = values.filter { key, _ in key == "*" || codes.contains(key) }
        if alt.isEmpty {
            let course = values.removeValue(forKey: code) ?? [:]
            values["*", default: [:]].merge(course) { _, specific in specific }
            values["*"]?[ChoiceKind.course.rawValue] = nil
        }
        if !hasSports {
            for key in Array(values.keys) { values[key]?[ChoiceKind.sport.rawValue] = nil }
        }
        values = values.filter { !$0.value.isEmpty }
        localWeights = values.isEmpty ? nil : values
    }
}
