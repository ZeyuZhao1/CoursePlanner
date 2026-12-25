import Foundation

private struct State {
    var dates: Dates = 0, late: Dates = 0
    var early: Dates = 0
    var load = 0, gaps = 0, unavoidableGaps = 0
    var credits = 0.0, subs = 0, penalty = 0
    var stats: Stats { Stats(dates: dates, late: late, early: early, load: load, gaps: gaps) }
}

private struct TimeBound {
    var dates: Dates = 0, late: Dates = 0
    var early = 0, load = 0, subs = 0, penalty = 0
    func minimum(_ s: State) -> Stats {
        Stats(
            dates: dates | s.dates, late: late | s.late, early: s.early, load: s.load + load,
            gaps: s.unavoidableGaps, additionalEarly: early)
    }
}

final class Solver {
    private let graph: Domains
    private let weekly: WeeklyCaps
    private let cap: Double, weights: TimeWeights
    private var calendar = [UInt16](repeating: 0, count: 112)
    private var choices: [Int], scores = [Int](repeating: 0, count: 25)
    private var activePicks: [Int] = []
    private var live: [UInt64], undo: [Removal] = []
    private var best: [Int]?
    private var result = Solutions()
    private var shortlist: Shortlist
    private var deadline: ContinuousClock.Instant?
    private let budget: Duration?
    private let started = ContinuousClock.now
    init(_ config: Config, catalog: Catalog, maxPlans: Int? = nil, seconds: Double? = 2.5) {
        weights = TimeWeights(config.rules)
        weekly = config.rules.weekly
        let limit = max(1, maxPlans ?? config.rules.maxPlans)
        graph = Domains(config, catalog, weights, diversify: config.rules.style == .varied && limit > 1)
        live = graph.initial
        choices = [Int](repeating: -2, count: graph.jobs.count)
        cap = config.rules.cap ?? .infinity
        shortlist = Shortlist(rules: config.rules, weights: weights, limit: limit, pickCount: graph.pickIDs.count)
        budget = seconds.map { .seconds($0) }
    }
    func solve() -> Solutions {
        deadline = budget.map { started + $0 }
        visit(State())
        let selected = shortlist.finish(peers: graph.peers)
        result.plans = selected.plans
        result.timePatterns = selected.patterns
        result.discovered = Set(graph.pickIDs.compactMap { pick, id in shortlist.found(id) ? pick : nil })
        let dt = (ContinuousClock.now - started).components
        result.millis = Int(dt.seconds * 1000 + dt.attoseconds / 1_000_000_000_000_000)
        return result
    }

    private func accept(_ s: State) {
        result.evaluated += 1
        if let best, scores.lexicographicallyPrecedes(best) { return }
        if best != scores {
            best = scores
            shortlist.clear()
        }
        shortlist.offer(
            choices: choices, stats: s.stats, dates: s.dates, calendar: calendar, credits: s.credits, subs: s.subs,
            penalty: s.penalty, picks: activePicks)
    }

    // Non-overlapping period masks allow exact XOR rollback. Any hole that
    // no remaining class (even in the initial unfiltered graph) could fill
    // is a permanent cost. Ordinary gaps can shrink and are never a lower bound.
    private func adding(_ op: Option, to parent: State, commit: Bool) -> State {
        var s = parent
        s.dates |= op.dates
        s.late |= op.late
        s.early |= op.mornings
        s.credits += op.credits
        s.subs += op.other
        s.penalty += op.penalty
        for t in op.periods {
            let a = calendar[t.day]
            let b = a | t.bits
            let x = a.nonzeroBitCount
            let y = b.nonzeroBitCount
            let before = GapMask.table[Int(a)]
            let after = GapMask.table[Int(b)]
            s.load += y * y - x * x
            s.gaps += after.nonzeroBitCount - before.nonzeroBitCount
            if commit {
                let impossible = ~graph.possible[t.day]
                s.unavoidableGaps += (after & impossible).nonzeroBitCount - (before & impossible).nonzeroBitCount
                calendar[t.day] = b
            }
        }
        return s
    }
    private func remove(_ word: Int, _ mask: UInt64) {
        let change = live[word] & mask
        if change == 0 { return }
        undo.append(Removal(word: word, mask: change))
        live[word] ^= change
    }
    private func restore(_ mark: Int) {
        while undo.count > mark {
            let last = undo.removeLast()
            live[last.word] |= last.mask
        }
    }

    // Order values by preference, actual marginal score, then how many
    // currently viable choices they eliminate in other courses.
    private func ordered(_ viable: [Int], _ s: State) -> [Int] {
        if viable.count <= 1 { return viable }
        var entries: [(idx: Int, merit: PreferenceScore, loss: Int, impact: Int, sub: Int)] = []
        for idx in viable {
            let op = graph.options[idx]
            var impact = 0
            for r in graph.removals[idx] { impact += (live[r.word] & r.mask).nonzeroBitCount }
            let loss = weights.cost(adding(op, to: s, commit: false).stats) + op.penalty
            entries.append((idx, op.merit, loss, impact, op.other))
        }
        entries.sort { a, b in
            if a.merit != b.merit { return a.merit > b.merit }
            return (a.loss, a.sub, a.impact, a.idx) < (b.loss, b.sub, b.impact, b.idx)
        }
        return entries.map(\.idx)
    }

    private func visit(_ s: State) {
        result.nodes += 1
        if result.nodes & 127 == 0, best != nil,
            Task.isCancelled || (deadline.map { ContinuousClock.now >= $0 } ?? false)
        {
            result.limited = true
            return
        }
        var upper = scores
        var reachable = activePicks
        var picked = -1
        var tier = 6
        var fewest = Int.max
        var required = TimeBound()
        var viable: [Int] = []
        var costs = cap.isFinite ? [[Double]](repeating: [], count: 5) : []
        let budget = cap - s.credits
        for i in graph.jobs.indices where choices[i] == -2 {
            let job = graph.jobs[i]
            var candidates: [Int] = []
            var cheapest = Double.infinity
            var minEarly = Int.max
            var minLoad = Int.max
            var minPenalty = Int.max
            var minSub = 1
            var common = Dates.max
            var commonLate = Dates.max
            var firstMerit: PreferenceScore?
            for word in job.words {
                var bits = live[word]
                let base = graph.offset[word]
                while bits != 0 {
                    let index = base + bits.trailingZeroBitCount
                    bits &= bits - 1
                    let option = graph.options[index]
                    if job.maxCredit > budget && option.credits > budget { continue }
                    // A date can only be added, never removed, further down the tree.
                    // Check before computing domains, branching and the score bound.
                    if weekly.active
                        && !weekly.allows(
                            WeeklyLoad(mornings: s.early | option.mornings, evenings: s.late | option.late))
                    {
                        continue
                    }
                    candidates.append(index)
                    if cap.isFinite { cheapest = min(cheapest, option.credits) }
                    if firstMerit == nil { firstMerit = option.merit }
                    if firstMerit == option.merit {
                        // Conditional bound: if the preference upper bound is
                        // tight, every such group must take one of its best options.
                        common &= option.dates
                        commonLate &= option.late
                        minEarly = min(minEarly, option.early)
                        minLoad = min(minLoad, option.load)
                        minSub = min(minSub, option.other)
                        minPenalty = min(minPenalty, option.penalty)
                        if !option.picks.isEmpty { reachable.append(contentsOf: option.picks) }
                    }
                }
            }
            guard let firstMerit else { continue }
            firstMerit.add(to: &upper, tier: job.tier)
            if cap.isFinite { costs[job.tier].append(cheapest) }
            required.dates |= common
            required.late |= commonLate
            required.early += minEarly
            required.load += minLoad
            required.subs += minSub
            required.penalty += minPenalty
            if (job.tier, candidates.count) < (tier, fewest) {
                picked = i
                tier = job.tier
                fewest = candidates.count
                viable = candidates
            }
        }
        guard picked >= 0 else {
            accept(s)
            return
        }

        if let best {
            if upper.lexicographicallyPrecedes(best) {
                result.cut += 1
                return
            }
            if cap.isFinite {
                // Fraction-free upper bound on achievable counts per tier.
                var left = budget
                var counts = Array(scores.prefix(5))
                for t in 0..<5 {
                    for c in costs[t].sorted() where c <= left {
                        left -= c
                        counts[t] += 1
                    }
                }
                if counts.lexicographicallyPrecedes(best.prefix(5)) {
                    result.cut += 1
                    return
                }
            }
            if upper == best {
                if shortlist.full {
                    let floor = required.minimum(s)
                    let minLoss = weights.cost(floor) + s.penalty + required.penalty
                    if !shortlist.canImprove(floor, minLoss, s.subs + required.subs, reachable) {
                        result.cut += 1
                        return
                    }
                }
                let merit = graph.options[viable[0]].merit
                viable.removeAll { graph.options[$0].merit != merit }
            }
        }

        let before = undo.count
        for w in graph.jobs[picked].words { remove(w, .max) }
        let branch = undo.count
        for index in ordered(viable, s) {
            let option = graph.options[index]
            if let best, upper == best && option.merit != graph.options[viable[0]].merit { continue }
            for conflict in graph.removals[index] { remove(conflict.word, conflict.mask) }
            choices[picked] = option.id
            option.merit.add(to: &scores, tier: tier)
            let child = adding(option, to: s, commit: true)
            activePicks.append(contentsOf: option.picks)
            visit(child)
            activePicks.removeLast(option.picks.count)
            for t in option.periods { calendar[t.day] ^= t.bits }
            option.merit.add(to: &scores, tier: tier, sign: -1)
            restore(branch)
            if result.limited { break }
        }
        graph.options[viable[0]].merit.add(to: &upper, tier: tier, sign: -1)
        if !result.limited && (best == nil || !upper.lexicographicallyPrecedes(best!)) {
            choices[picked] = -1
            visit(s)
        }
        choices[picked] = -2
        restore(before)
    }
}
