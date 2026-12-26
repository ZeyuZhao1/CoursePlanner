import Foundation

// Equal footprint, code, credits, preference merit, charge and top picks
// were verified in Domains. Changing a peer never changes a plan's score.
struct PeerRotation {
    private let peers: [Int: [Int]]
    private let catalog: Catalog
    private var featureIndex = FeatureIndex()
    private var seenCombinations = Set<[Int]>()
    private var optionUse = [Int: Int]()
    private var sectionUse = [Int: Int]()
    private var projectUse = [Int: [Int: Int]]()

    init(_ peers: [Int: [Int]], _ catalog: Catalog) {
        self.peers = peers
        self.catalog = catalog
    }
    private mutating func leastUsed(_ ids: [Int]) -> Int {
        var best = ids[0]
        var lowest = (Int.max, Int.max, Int.max, Int.max)
        for id in ids {
            let f = featureIndex.features(id, catalog)
            let key = (
                projectUse[f.code, default: [:]][f.sport, default: 0], optionUse[f.option, default: 0],
                sectionUse[id, default: 0], id
            )
            if key < lowest {
                best = id
                lowest = key
            }
        }
        return best
    }
    private mutating func combination(_ ids: [Int?]) -> [Int] {
        ids.map { featureIndex.features($0, catalog).option }
    }
    private mutating func record(_ ids: [Int?]) {
        let identity = combination(ids)
        seenCombinations.insert(identity)
        for case let id? in ids {
            let f = featureIndex.features(id, catalog)
            projectUse[f.code, default: [:]][f.sport, default: 0] += 1
            optionUse[f.option, default: 0] += 1
            sectionUse[id, default: 0] += 1
        }
    }
    private func variant(_ plan: Plan, _ ids: [Int?]) -> Plan {
        Plan(
            ids: ids, credits: plan.credits, stats: plan.stats, loss: plan.loss, substitutions: plan.substitutions,
            preferenceLoss: plan.preferenceLoss)
    }
    // Rotate all independent groups together. A long list of parallel
    // classes in the first group must not hide every option in the second.
    private mutating func rotate(_ plan: Plan) -> Plan {
        var ids = plan.ids
        for (i, id) in plan.ids.enumerated() {
            if let id, let variants = peers[id] { ids[i] = leastUsed([id] + variants) }
        }
        // Independent rotations can fall into the same cycle (A1/B1,
        // A2/B2, A1/B1). A single exchange may yield a new combination.
        var key = combination(ids)
        if seenCombinations.contains(key) {
            for (i, id) in plan.ids.enumerated() {
                guard let id, let variants = peers[id] else { continue }
                let original = key[i]
                var fresh = [Int]()
                for other in [id] + variants {
                    key[i] = featureIndex.features(other, catalog).option
                    if key[i] != original && !seenCombinations.contains(key) { fresh.append(other) }
                }
                key[i] = original
                if !fresh.isEmpty {
                    ids[i] = leastUsed(fresh)
                    break
                }
            }
        }
        return variant(plan, ids)
    }

    // In score order, exhaust the equal-score variants of a cheaper
    // representative before moving on. Stop at K even for enormous products.
    func ranked(_ base: [Plan], limit: Int) -> [Plan] {
        var plans = [Plan]()
        for plan in base {
            var ids = plan.ids
            var counters = Array(repeating: 0, count: ids.count)
            repeat {
                plans.append(variant(plan, ids))
                if plans.count == limit { return plans }
                var advanced = false
                for i in ids.indices {
                    guard let id = plan.ids[i], let variants = peers[id] else { continue }
                    if counters[i] < variants.count {
                        ids[i] = variants[counters[i]]
                        counters[i] += 1
                        advanced = true
                        break
                    }
                    ids[i] = id
                    counters[i] = 0
                }
                if !advanced { break }
            } while true
        }
        return plans
    }

    mutating func expand(_ base: [Plan], limit: Int, deferFrom: Int) -> [Plan] {
        guard !peers.isEmpty else { return base }
        var plans = [Plan]()
        var seen = Set<[Int?]>()
        func append(_ p: Plan) {
            plans.append(p)
            seen.insert(p.ids)
        }
        // Always keep the coverage prefix. An unused teacher/project at
        // equal cost can precede the high-cost tail with no other advantages.
        let deferred = base.dropFirst(deferFrom)
        var seeds = Array(base.prefix(deferFrom))
        for plan in seeds {
            let p = plans.isEmpty ? plan : rotate(plan)
            record(p.ids)
            append(p)
        }
        for onlyNovel in [true, false] {
            if !onlyNovel {
                for plan in deferred where plans.count < limit {
                    let p = rotate(plan)
                    record(p.ids)
                    append(p)
                }
                seeds = base
            }
            while !seeds.isEmpty && plans.count < limit {
                var next = [Plan]()
                for seed in seeds where plans.count < limit {
                    let p = rotate(seed)
                    guard !seen.contains(p.ids) else { continue }
                    if onlyNovel {
                        var fresh = false
                        for case let id? in p.ids {
                            let f = featureIndex.features(id, catalog)
                            if optionUse[f.option] == nil {
                                fresh = true
                                break
                            }
                        }
                        guard fresh else { continue }
                    }
                    record(p.ids)
                    append(p)
                    next.append(seed)
                }
                seeds = next
            }
        }
        guard plans.count < limit else { return plans }
        // A breadth-first expansion over equivalence classes also permits
        // multiple independent peer changes, without listing their product.
        var buckets = [Int: [Int]]()
        for (id, other) in peers {
            let group = [id] + other
            for member in group { buckets[member] = group }
        }
        var head = 0
        while head < plans.count && plans.count < limit {
            let plan = plans[head]
            head += 1
            for (i, id) in plan.ids.enumerated() where plans.count < limit {
                guard let id, var rest = buckets[id] else { continue }
                rest.removeAll { $0 == id }
                while !rest.isEmpty && plans.count < limit {
                    let alternate = leastUsed(rest)
                    rest.removeAll { $0 == alternate }
                    var ids = plan.ids
                    ids[i] = alternate
                    if seen.insert(ids).inserted {
                        record(ids)
                        plans.append(variant(plan, ids))
                    }
                }
            }
        }
        return plans
    }
}

// Re-rank once, in presentation order. The first schedule is never moved.
// Later positions maximize marginal coverage at a cost in the user's own units.
struct Portfolio {
    private let candidates: [Candidate]
    private let limit: Int
    private let scale: Double
    private let profiles: [Fingerprint]
    private let competitive: [Bool]
    private var rotation: PeerRotation
    private var selections = [Int]()
    private var used = Set<Int>()
    private var needed: [Set<Int>]
    private var nearest: [Double]
    private var seenRhythms = Set<Rhythm>()
    private var seenTimes = Set<[UInt16]>()
    private var seenMetrics = Set<[Int]>()
    private var seenLayouts = Set<[Int]>()
    private var seenChoices = Set<[Int]>()
    private var seenCodes = Set<[Int]>()
    private var seenSports = Set<[Int]>()
    private var appearances = [Int: Int]()
    private var pickUses = [Int: Int]()
    private let ties: [[Int]]
    private struct Family: Hashable {
        let group: String
        let kind: ChoiceKind
    }

    init(_ candidates: [Candidate], catalog: Catalog, graph: Domains, rules: Rules, limit: Int) {
        self.candidates = candidates
        self.limit = limit
        rotation = PeerRotation(graph.peers, catalog)
        let reachable = Set(candidates.flatMap(\.picks))
        let families = Dictionary(grouping: graph.pickIDs.filter { reachable.contains($0.value) }) {
            Family(group: $0.key.group, kind: $0.key.kind)
        }
        ties = families.values.filter { $0.count > 1 }.map { $0.map(\.value) }
        var index = FeatureIndex()
        profiles = candidates.map { Fingerprint($0, &index, catalog) }
        needed = FirstChoiceCover.reserve(candidates, seats: limit - 1)
        nearest = Array(repeating: 1, count: candidates.count)
        // One rank of a typical preference, or one recurring weekly event.
        // Unlike a score percentile this will not drift when the pool size changes.
        let weights = (TimeWeights(rules).entries.map(\.1) + ChoiceKind.allCases.map { rules[choice: $0] })
            .filter { $0 > 0 }.sorted()
        let unit = Double(16 * (weights.isEmpty ? 16 : max(10, weights[(weights.count - 1) / 2])))
        scale = unit
        let metrics = TimeWeights(rules).entries.map(\.0) + [.goal(.early), .goal(.late), .goal(.days), .goal(.gaps)]
        competitive = candidates.map { c in
            guard let best = candidates.first?.plan else { return true }
            let p = c.plan
            return Double(p.loss - best.loss) <= 1.5 * unit || p.preferenceLoss < best.preferenceLoss
                || p.timeLoss < best.timeLoss || p.stats.weekly.maxEarly < best.stats.weekly.maxEarly
                || p.stats.weekly.maxLate < best.stats.weekly.maxLate
                || metrics.contains { $0.value(p.stats) < $0.value(best.stats) }
        }
    }

    private mutating func include(_ i: Int) {
        let c = candidates[i]
        let f = profiles[i]
        selections.append(i)
        used.insert(i)
        seenRhythms.insert(c.rhythm)
        seenTimes.insert(c.calendar)
        seenMetrics.insert(f.metrics)
        seenLayouts.insert(f.layout)
        seenChoices.insert(f.options)
        seenCodes.insert(f.courses)
        seenSports.insert(f.sports)
        for token in f.options where token >= 0 { appearances[token, default: 0] += 1 }
        for pick in c.picks { pickUses[pick, default: 0] += 1 }
        for k in needed.indices { needed[k].subtract(c.picks) }
        needed.removeAll { $0.isEmpty }
    }

    private mutating func next() -> Int? {
        guard let last = selections.last else { return nil }
        let missing = needed.reduce(into: Set<Int>()) { $0.formUnion($1) }
        let tight = needed.count == limit - selections.count
        var best: Int?
        var value = -Double.infinity
        var canImproveAny = false
        // Once each tied option has appeared, still reward underexposed
        // options within the same course and preference type. Damped for
        // short lists and capped so it cannot overwhelm the score.
        var bonus = [Int: Double]()
        for family in ties {
            let peak = family.map { pickUses[$0, default: 0] }.max() ?? 0
            for pick in family {
                let lag = max(0, Double(peak) * 0.85 - Double(pickUses[pick, default: 0]))
                bonus[pick] = lag / Double(peak + 2)
            }
        }
        for (i, c) in candidates.enumerated() where !used.contains(i) {
            let f = profiles[i]
            nearest[i] = min(nearest[i], f.distance(from: c, to: candidates[last], profiles[last]))
            let gain = c.picks.reduce(0) { $0 + (missing.contains($1) ? 1 : 0) }
            if !missing.isEmpty {
                guard gain > 0 else { continue }
                // When every seat is spoken for, retire at least one entire
                // promise. This leaves a feasible cover for the remaining seats.
                if tight && !needed.contains(where: { $0.isSubset(of: c.picks) }) { continue }
            }
            let extra = Double(c.plan.loss - candidates[0].plan.loss) / scale
            // Diminishing value of one more variation. A recurring weekly
            // concession matters much more than changing a few isolated dates.
            let regret = 0.50 * extra + 0.55 * max(0, extra - 1)
            var utility = 0.36 * Double(gain) + 1.35 * nearest[i] - regret
            if !seenRhythms.contains(c.rhythm) { utility += 0.45 + 0.22 * min(1, 4 / Double(seenRhythms.count)) }
            if !seenTimes.contains(c.calendar) { utility += 0.16 }
            if !seenMetrics.contains(f.metrics) { utility += 0.22 }
            if !seenLayouts.contains(f.layout) { utility += 0.23 }
            if !seenChoices.contains(f.options) { utility += 0.15 }
            if !seenCodes.contains(f.courses) { utility += 0.22 }
            if !seenSports.contains(f.sports) { utility += 0.15 }
            for option in f.options where option >= 0 {
                utility += 0.10 / Double(1 + appearances[option, default: 0])
            }
            for pick in c.picks {
                utility += 0.12 / Double(1 + pickUses[pick, default: 0])
            }
            let balance = c.picks.reduce(0.0) { $0 + bonus[$1, default: 0] }
            utility += min(0.80, balance)
            // Order ties favor the lower loss, then the stable search sequence.
            // When there is no first choice to recover, prefer a competitive
            // option to a large concession with no compensating benefit.
            let attractive = !missing.isEmpty || competitive[i]
            if (attractive && !canImproveAny) || (attractive == canImproveAny && utility > value) {
                best = i
                value = utility
                canImproveAny = attractive
            }
        }
        return best
    }

    mutating func select() -> [Plan] {
        guard !candidates.isEmpty else { return [] }
        include(0)
        var protected = 1
        while selections.count < limit && !Task.isCancelled {
            guard let i = next() else { break }
            if !needed.isEmpty { protected = selections.count + 1 }
            include(i)
        }
        let start = selections.indices.first { $0 >= protected && !competitive[selections[$0]] } ?? selections.count
        return rotation.expand(selections.map { candidates[$0].plan }, limit: limit, deferFrom: start)
    }
}
