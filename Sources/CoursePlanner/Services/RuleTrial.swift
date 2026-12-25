import Foundation

// A short, read-only search for the draft in the rule editor. Partial
// schedules are labeled, and any suggested relaxation is tested first.
struct RuleTrial: Sendable {
    var plan: Plan
    var limited: Bool
    struct Adjustment: Identifiable, Sendable {
        let morning: Bool
        let days: Int
        let count: Int
        var id: Bool { morning }
        var label: String { (morning ? "早八" : "晚课") + "放宽至 \(days) 天 · 可排 \(count) 门" }
        func apply(to rules: inout Rules) {
            if morning { rules.weekly.early = days } else { rules.weekly.late = days }
        }
    }
    var suggestions: [Adjustment] = []

    static func run(_ config: Config, db: Catalog) -> RuleTrial? {
        guard !config.groups.isEmpty, !Task.isCancelled else { return nil }
        let result = Solver(config, catalog: db, maxPlans: 1, seconds: 0.65).solve()
        guard let winner = result.plans.first, !Task.isCancelled else { return nil }
        var trial = RuleTrial(plan: winner, limited: result.limited)
        guard !result.limited, winner.count < config.groups.count else { return trial }
        let caps = config.rules.weekly
        for morning in [true, false] {
            guard let old = morning ? caps.early : caps.late, old < 7, !Task.isCancelled else { continue }
            var candidate = config
            if morning { candidate.rules.weekly.early = old + 1 } else { candidate.rules.weekly.late = old + 1 }
            let relaxed = Solver(candidate, catalog: db, maxPlans: 1, seconds: 0.2).solve()
            if let plan = relaxed.plans.first, plan.count > winner.count {
                trial.suggestions.append(Adjustment(morning: morning, days: old + 1, count: plan.count))
            }
        }
        return trial
    }
}
