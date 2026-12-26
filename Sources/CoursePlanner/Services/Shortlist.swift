import Foundation

struct Candidate {
    let plan: Plan
    let calendar: [UInt16]
    let rhythm: Rhythm
    let sequence: Int
    let picks: [Int]

    func precedes(_ other: Candidate) -> Bool {
        (plan.order, sequence) < (other.plan.order, other.sequence)
    }
}

// Keep the score pool separate from the best witness for each time pattern,
// offering and preferred choice. A crowd of equivalent sections cannot evict them.
struct Shortlist {
    private let capacity: Int, limit: Int
    private let targets: [Metric]
    private var champions: [Candidate?]
    private var representativesByPick: [Candidate?]
    private var combinations: [[Int]: Candidate] = [:]
    private var pool: [Candidate] = []
    private var byRhythm: [Rhythm: Candidate] = [:]
    private var bySection: [Candidate?]
    private var rhythmCutoff: TimeOrder?
    private var extraNodes: Int
    private var jointWitnesses = [Candidate]()
    private var sequence = 0
    private let weights: TimeWeights
    private let rules: Rules

    init(rules: Rules, weights: TimeWeights, limit: Int, pickCount: Int, sectionCount: Int) {
        representativesByPick = Array(repeating: nil, count: pickCount)
        self.rules = rules
        self.limit = limit
        self.weights = weights
        let varied = rules.style == .varied && limit > 1
        capacity = varied ? max(64, limit * 5) : limit
        bySection = Array(repeating: nil, count: varied ? sectionCount : 0)
        extraNodes = varied ? 4_096 + limit * 128 : 0
        var aims: [Metric] = []
        if varied {
            for m in weights.entries.map(\.0) + (0..<5).map({ Metric.day($0) })
                + [.goal(.gaps), .goal(.days), .goal(.early), .goal(.late)]
            {
                if !aims.contains(m) { aims.append(m) }
            }
        }
        targets = aims
        champions = Array(repeating: nil, count: aims.count)
    }
    mutating func clear() {
        combinations.removeAll(keepingCapacity: true)
        pool.removeAll(keepingCapacity: true)
        byRhythm.removeAll(keepingCapacity: true)
        rhythmCutoff = nil
        bySection = Array(repeating: nil, count: bySection.count)
        representativesByPick = Array(repeating: nil, count: representativesByPick.count)
        champions = Array(repeating: nil, count: targets.count)
    }
    var full: Bool { pool.count >= capacity }
    func found(_ id: Int) -> Bool { representativesByPick[id] != nil }

    // This is the ordinary bound for the winner, score pool and first choices.
    // The supplementary exploration below is allowed to keep more subtrees,
    // never to prune one that could improve any of those guarantees.
    func canImprove(_ stats: Stats, _ order: TimeOrder, _ picks: [Int]) -> Bool {
        guard full, let last = pool.last?.plan else { return true }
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

    var trackingAlternatives: Bool { full && extraNodes > 0 }
    mutating func explore(_ floor: TimeOrder, _ fixed: [Int], _ possible: [Int]) -> Bool {
        guard trackingAlternatives else { return false }
        func better(_ id: Int) -> Bool {
            guard let old = bySection[id] else { return true }
            return floor < old.plan.order
        }
        if fixed.contains(where: { $0 >= 0 && better($0) }) || possible.contains(where: better)
            || (byRhythm.count < limit && floor == pool.last?.plan.order)
        {
            extraNodes -= 1
            return true
        }
        return false
    }

    mutating func offer(
        choices: [Int], stats: Stats, rhythm: Rhythm, calendar: [UInt16], credits: Double, subs: Int, penalty: Int,
        picks: [Int]
    ) {
        let loss = weights.cost(stats) + penalty
        let order = TimeOrder(stats, loss, subs)
        let sorted = picks.count > 1 ? picks.sorted() : picks
        let joint =
            sorted.count > 1 && (combinations[sorted].map { order < $0.plan.order } ?? (combinations.count < 768))
        let varied = !targets.isEmpty
        let newRhythm =
            varied && (rhythmCutoff.map { order < $0 } ?? true)
            && (byRhythm[rhythm].map { order < $0.plan.order } ?? true)
        guard
            joint || newRhythm || canImprove(stats, order, picks)
                || (varied
                    && choices.contains { id in id >= 0 && (bySection[id].map { order < $0.plan.order } ?? true) })
        else { return }
        let plan = Plan(
            ids: choices.map { $0 < 0 ? nil : $0 }, credits: credits, stats: stats, loss: loss, substitutions: subs,
            preferenceLoss: penalty)
        sequence += 1
        let candidate = Candidate(plan: plan, calendar: calendar, rhythm: rhythm, sequence: sequence, picks: sorted)
        if joint { combinations[sorted] = candidate }
        if newRhythm {
            byRhythm[rhythm] = candidate
            if byRhythm.count >= capacity * 3 {
                let keep = byRhythm.values.sorted { $0.precedes($1) }.prefix(capacity * 2)
                byRhythm = Dictionary(uniqueKeysWithValues: keep.map { ($0.rhythm, $0) })
                rhythmCutoff = keep.last?.plan.order
            }
        }
        if varied {
            for id in choices where id >= 0 {
                if let old = bySection[id], old.plan.order <= order { continue }
                bySection[id] = candidate
            }
        }
        for id in picks {
            if let old = representativesByPick[id], old.plan.order <= order { continue }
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

    var uncovered: Set<Int> {
        guard !targets.isEmpty, let winner = pool.first else { return [] }
        return Set(representativesByPick.indices.filter { found($0) }).subtracting(winner.picks)
    }
    var remainingSeats: Int { limit - 1 }
    func witness(_ plan: Plan, rhythm: Rhythm, calendar: [UInt16], picks: [Int]) -> Candidate {
        Candidate(plan: plan, calendar: calendar, rhythm: rhythm, sequence: sequence + 1, picks: picks.sorted())
    }
    mutating func remember(_ witness: Candidate) {
        sequence += 1
        jointWitnesses.append(witness)
    }
    func finish(graph: Domains, catalog: Catalog) -> [Plan] {
        if Task.isCancelled { return pool.prefix(limit).map(\.plan) }
        if targets.isEmpty {
            let rotation = PeerRotation(graph.peers, catalog)
            return rotation.ranked(pool.map(\.plan), limit: limit)
        }
        var seen = Set<[Int?]>()
        var candidates = pool
        candidates += representativesByPick.compactMap { $0 }
        candidates += champions.compactMap { $0 }
        candidates += combinations.values
        candidates += byRhythm.values
        candidates += bySection.compactMap { $0 }
        candidates += jointWitnesses
        candidates.sort { $0.precedes($1) }
        candidates = candidates.filter { seen.insert($0.plan.ids).inserted }
        var selector = Portfolio(candidates, catalog: catalog, graph: graph, rules: rules, limit: limit)
        return selector.select()
    }
}
