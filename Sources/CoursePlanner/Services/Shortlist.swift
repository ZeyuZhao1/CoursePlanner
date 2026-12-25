import Foundation

// The canonical representative is always the best combined score among equally
// preferred, equally complete schedules. Diversity never changes that winner.
private struct Candidate {
    let plan: Plan
    let calendar: [UInt16]
    let dates: Dates
    let units: Int
    let sequence: Int
    let picks: [Int]

    func distance(to b: Candidate) -> Double {
        var changes = 0
        var courses = 0
        for (a, z) in zip(plan.ids, b.plan.ids) {
            if a != z { changes += 1 }
            if a != nil || z != nil { courses += 1 }
        }
        var different = 0
        for d in calendar.indices { different += (calendar[d] ^ b.calendar[d]).nonzeroBitCount }
        let slots = Double(different) / Double(max(1, units + b.units))
        let days = Double((dates ^ b.dates).nonzeroBitCount) / Double(max(1, (dates | b.dates).nonzeroBitCount))
        let sections = Double(changes) / Double(max(1, courses))
        return 0.50 * slots + 0.30 * days + 0.20 * sections
    }
}

struct Shortlist {
    private let capacity: Int, limit: Int
    private let targets: [Metric]
    private var champions: [Candidate?]
    private var representativesByPick: [Candidate?]
    // Matching several independent preferences in one schedule saves slots
    // in small result lists. Retain additional combinations seen during search.
    private var combinations: [[Int]: Candidate] = [:]
    private var pool: [Candidate] = []
    func found(_ id: Int) -> Bool { representativesByPick[id] != nil }
    private var sequence = 0
    private let weights: TimeWeights
    private let rules: Rules

    init(rules: Rules, weights: TimeWeights, limit: Int, pickCount: Int) {
        representativesByPick = Array(repeating: nil, count: pickCount)
        self.rules = rules
        self.limit = limit
        self.weights = weights
        let varied = rules.style == .varied && limit > 1
        capacity = varied ? max(40, limit * 5) : limit
        var aims: [Metric] = []
        if varied {
            // Include a representative that frees each weekday and alternatives
            // for the requested strategies, even when not in the top score pool.
            for m in weights.entries.map(\.0) + (0..<5).map({ Metric.day($0) }) + [.goal(.gaps), .goal(.days)] {
                if !aims.contains(m) { aims.append(m) }
            }
        }
        targets = aims
        champions = Array(repeating: nil, count: aims.count)
    }
    mutating func clear() {
        combinations.removeAll(keepingCapacity: true)
        pool.removeAll(keepingCapacity: true)
        representativesByPick = Array(repeating: nil, count: representativesByPick.count)
        champions = Array(repeating: nil, count: targets.count)
    }
    var full: Bool { pool.count >= capacity }
    // A subtree can only be discarded if it cannot beat the cutoff or any
    // specialized leader. The lower bound is componentwise, even for gaps.
    func canImprove(_ stats: Stats, _ loss: Int, _ subs: Int, _ picks: [Int]) -> Bool {
        guard full, let last = pool.last?.plan else { return true }
        let order = TimeOrder(stats, loss, subs)
        if order < last.order { return true }
        for id in picks {
            guard let best = representativesByPick[id], best.plan.order <= order else { return true }
        }
        for i in targets.indices {
            guard let champion = champions[i]?.plan else { return true }
            let aim = targets[i]
            if (aim.value(stats), order) < (aim.value(champion.stats), champion.order) { return true }
        }
        return false
    }

    mutating func offer(
        choices: [Int], stats: Stats, dates: Dates, calendar: [UInt16], credits: Double, subs: Int, penalty: Int,
        picks: [Int]
    ) {
        let loss = weights.cost(stats) + penalty
        let signature = picks.count > 1 ? picks.sorted() : []
        let improveCombination =
            !signature.isEmpty
            && (combinations[signature].map {
                TimeOrder(stats, loss, subs) < $0.plan.order
            } ?? (combinations.count < 512))
        guard improveCombination || canImprove(stats, loss, subs, picks) else { return }
        let plan = Plan(
            ids: choices.map { $0 < 0 ? nil : $0 }, credits: credits, stats: stats, loss: loss, substitutions: subs,
            preferenceLoss: penalty)
        sequence += 1
        let candidate = Candidate(
            plan: plan, calendar: calendar, dates: dates, units: calendar.reduce(0) { $0 + $1.nonzeroBitCount },
            sequence: sequence, picks: picks)
        if improveCombination { combinations[signature] = candidate }
        for id in picks {
            if let old = representativesByPick[id], old.plan.order <= plan.order { continue }
            representativesByPick[id] = candidate
        }
        for i in targets.indices {
            if let p = champions[i]?.plan {
                let aim = targets[i]
                if (aim.value(p.stats), p.order) <= (aim.value(stats), plan.order) { continue }
            }
            champions[i] = candidate
        }
        if full, let last = pool.last, !plan.ahead(of: last.plan) { return }
        var lo = 0
        var hi = pool.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if plan.ahead(of: pool[mid].plan) { hi = mid } else { lo = mid + 1 }
        }
        pool.insert(candidate, at: lo)
        if pool.count > capacity { pool.removeLast() }
    }
    // A greedy cover can force the last recommendation to be expensive.
    // Recombine pairs without losing any covered choice or moving the winner.
    // This bounded refinement is optional, independent of optimality of plan 1.
    private func improveCover(_ selected: inout [Candidate], _ candidates: [Candidate]) {
        guard representativesByPick.count <= 64, selected.count >= 3 else { return }
        func mask(_ candidate: Candidate) -> UInt64 {
            candidate.picks.reduce(UInt64.zero) { $0 | (UInt64(1) << $1) }
        }
        let wanted = selected.reduce(UInt64.zero) { $0 | mask($1) }
        let ordered = candidates.sorted { ($0.plan.order, $0.sequence) < ($1.plan.order, $1.sequence) }
        var distinct = Set<UInt64>()
        let pool = ordered.compactMap { c -> (UInt64, Candidate)? in
            let bits = mask(c)
            return bits != 0 && distinct.insert(bits).inserted ? (bits, c) : nil
        }
        var budget = 300_000
        for i in 1..<(selected.count - 1) {
            for j in (i + 1)..<selected.count {
                var remaining = wanted
                var fixed = Set<Int>()
                for k in selected.indices where k != i && k != j {
                    remaining &= ~mask(selected[k])
                    fixed.insert(selected[k].sequence)
                }
                var cost = selected[i].plan.loss + selected[j].plan.loss
                for a in pool.indices {
                    let (aMask, first) = pool[a]
                    if first.plan.loss * 2 >= cost { break }
                    if fixed.contains(first.sequence) { continue }
                    for b in (a + 1)..<pool.count {
                        budget -= 1
                        if budget < 0 { return }
                        let (bMask, second) = pool[b]
                        let total = first.plan.loss + second.plan.loss
                        if total >= cost { break }
                        guard remaining & ~(aMask | bMask) == 0, !fixed.contains(second.sequence) else { continue }
                        cost = total
                        selected[i] = first
                        selected[j] = second
                        break
                    }
                }
            }
        }
    }

    private func representatives() -> [Plan] {
        guard let winner = pool.first else { return [] }
        if targets.isEmpty { return pool.map(\.plan) }
        var selected = [winner]
        var used: Set<Int> = [winner.sequence]
        let leaders = champions.compactMap { $0 }.sorted {
            ($0.plan.order, $0.sequence) < ($1.plan.order, $1.sequence)
        }
        // Retain the winner, then cover as many first choices as possible.
        // Each choice has its own best witness, even far beyond the score pool.
        var covered = Set(winner.picks)
        let witnesses = representativesByPick.compactMap { $0 }
        let joint = combinations.values.sorted { $0.sequence < $1.sequence }
        let candidates = witnesses + pool + leaders + joint
        while selected.count < limit && covered.count < witnesses.count {
            var best: Candidate?
            var gain = 0
            for candidate in candidates where !used.contains(candidate.sequence) {
                let n = candidate.picks.reduce(0) { $0 + (covered.contains($1) ? 0 : 1) }
                guard n > 0 else { continue }
                if n > gain
                    || (n == gain
                        && best.map({ (candidate.plan.order, candidate.sequence) < ($0.plan.order, $0.sequence) })
                            == true)
                {
                    gain = n
                    best = candidate
                }
            }
            guard let best else { break }
            selected.append(best)
            used.insert(best.sequence)
            covered.formUnion(best.picks)
        }
        improveCover(&selected, candidates)
        used = Set(selected.map(\.sequence))
        let reserved = selected.count
        // Provide each choice at its individually best score as space allows.
        for candidate in witnesses.sorted(by: {
            ($0.plan.order, $0.sequence) < ($1.plan.order, $1.sequence)
        }) where selected.count < limit && used.insert(candidate.sequence).inserted {
            selected.append(candidate)
        }
        for candidate in leaders where selected.count < limit && used.insert(candidate.sequence).inserted {
            selected.append(candidate)
        }
        let frontier = Tradeoffs.frontier(pool.map(\.plan), rules: rules)
        for idx in frontier where selected.count < limit && used.insert(pool[idx].sequence).inserted {
            selected.append(pool[idx])
        }
        // Maximize distance to the nearest already selected schedule. Penalize
        // large score deviations, so tiny changes cannot crowd out alternatives.
        let expanded = pool + joint
        var frequency = [Int](repeating: 0, count: representativesByPick.count)
        var distance = [Double](repeating: 1, count: expanded.count)
        var seen = 0
        let scale = Double(max(160, (pool.last?.plan.loss ?? 0) - winner.plan.loss))
        while selected.count < limit {
            var index: Int?
            var best = -Double.infinity
            for other in selected[seen...] {
                for id in other.picks { frequency[id] += 1 }
            }
            for (i, c) in expanded.enumerated() where !used.contains(c.sequence) {
                for other in selected[seen...] { distance[i] = min(distance[i], c.distance(to: other)) }
                let penalty = Double(c.plan.loss - winner.plan.loss) / scale
                let novelty = c.picks.reduce(0.0) { $0 + 1.0 / Double(1 + frequency[$1]) }
                let score = distance[i] + 0.68 * novelty - 0.4 * penalty - 0.018 * Double(c.plan.substitutions)
                if score > best {
                    best = score
                    index = i
                }
            }
            guard let index else { break }
            seen = selected.count
            selected.append(expanded[index])
            used.insert(expanded[index].sequence)
        }
        let tail = selected.dropFirst(reserved).sorted {
            ($0.plan.order, $0.sequence) < ($1.plan.order, $1.sequence)
        }
        return (selected.prefix(reserved) + tail).map(\.plan)
    }

    func finish(peers: [Int: [Int]]) -> (plans: [Plan], patterns: Int) {
        var plans = representatives()
        let count = plans.count
        // Only use extra, equal-ranked instructors when unique time patterns
        // run out. Breadth-first expansion includes multi-course combinations.
        var seen = Set(plans.map(\.ids))
        var head = 0
        while head < plans.count && plans.count < limit {
            let p = plans[head]
            head += 1
            for (idx, id) in p.ids.enumerated() where plans.count < limit {
                guard let id, let others = peers[id] else { continue }
                for other in others where plans.count < limit {
                    var variant = p.ids
                    variant[idx] = other
                    if seen.insert(variant).inserted {
                        plans.append(
                            Plan(
                                ids: variant, credits: p.credits, stats: p.stats, loss: p.loss,
                                substitutions: p.substitutions, preferenceLoss: p.preferenceLoss))
                    }
                }
            }
        }
        return (rules.style == .ranked ? plans.sorted { $0.ahead(of: $1) } : plans, count)
    }
}
