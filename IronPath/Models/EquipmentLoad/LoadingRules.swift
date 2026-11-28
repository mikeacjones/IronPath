import Foundation

// MARK: - Loading Rule

/// The seam under Equipment Load: one way a piece of equipment is loaded.
///
/// A rule is built from plain numbers that are all in one unit (the Gym Profile's unit)
/// and answers in that same unit. Tie-breaking, display tolerance, stepping and unit
/// conversion live above the rules, in `EquipmentLoad.Station`.
protocol LoadingRule: Sendable {
    /// The largest total this rule can make. Always finite.
    var maximumTotal: Double { get }

    /// A typical gap between neighbouring totals, used to size search windows. Always > 0.
    var typicalStep: Double { get }

    /// Every total this rule can make that is <= `bound`, ascending.
    func totals(upTo bound: Double) -> [Double]

    /// How `total` is made up, in the rule's unit. Nil when the rule cannot make it.
    func breakdown(ofTotal total: Double) -> EquipmentLoad.Breakdown?
}

/// Removes binary floating point noise from sums of decimal weights.
private func normalized(_ value: Double) -> Double {
    (value * 1_000_000).rounded() / 1_000_000
}

// MARK: - Plate-Loaded

/// A bar, sled or carriage with a base weight and plates added to each side
/// (or to one side only), where each plate size may have a limited count.
struct PlateLoadedRule: LoadingRule {
    struct Plate: Equatable, Sendable {
        let weight: Double
        let ticks: Int
        /// Plates of this size available per side. Nil means unlimited.
        let limit: Int?
    }

    /// Plate weights are searched in whole thousandths so sums are exact.
    private static let ticksPerUnit = 1000
    /// Plates lighter than this are ignored.
    private static let minimumPlateTicks = 10
    /// Upper bound on any total, so searches over unlimited plates stay finite.
    private static let hardCapTotal = 2000.0

    let base: Double
    let singleSided: Bool
    /// Distinct plate sizes, heaviest first.
    let plates: [Plate]
    let maximumTotal: Double

    private var sides: Double { singleSided ? 1 : 2 }

    var typicalStep: Double {
        let heaviest = plates.first?.weight ?? 1
        return max(heaviest * sides, 1)
    }

    init(base: Double, plates available: [AvailablePlate], singleSided: Bool) {
        self.base = max(0, base)
        self.singleSided = singleSided

        // Same-size entries merge; one unlimited entry makes the size unlimited.
        var merging: [Int: (unlimited: Bool, count: Int)] = [:]
        for plate in available {
            let ticks = Int((plate.weight * Double(Self.ticksPerUnit)).rounded())
            guard ticks >= Self.minimumPlateTicks else { continue }
            var entry = merging[ticks] ?? (unlimited: false, count: 0)
            if plate.hasLimit {
                entry.count += plate.count
            } else {
                entry.unlimited = true
            }
            merging[ticks] = entry
        }
        let merged = merging.keys.sorted(by: >).map { ticks -> Plate in
            let entry = merging[ticks]!
            return Plate(
                weight: Double(ticks) / Double(Self.ticksPerUnit),
                ticks: ticks,
                limit: entry.unlimited ? nil : entry.count
            )
        }
        self.plates = merged

        let sides = singleSided ? 1.0 : 2.0
        let capacity: Double
        if merged.contains(where: { $0.limit == nil }) {
            capacity = Self.hardCapTotal
        } else {
            let perSide = merged.reduce(0.0) { $0 + $1.weight * Double($1.limit ?? 0) }
            capacity = self.base + sides * perSide
        }
        self.maximumTotal = max(self.base, min(capacity, Self.hardCapTotal))
    }

    func totals(upTo bound: Double) -> [Double] {
        let clipped = min(bound, maximumTotal)
        guard clipped >= base else { return [] }
        let perSideBound = (clipped - base) / sides
        let boundTicks = Int((perSideBound * Double(Self.ticksPerUnit) + 1e-6).rounded(.down))

        var sums: Set<Int> = [0]
        for plate in plates {
            let maxCount = min(plate.limit ?? Int.max, boundTicks / plate.ticks)
            guard maxCount > 0 else { continue }
            var extended = sums
            for sum in sums {
                for count in 1...maxCount {
                    let value = sum + count * plate.ticks
                    if value > boundTicks { break }
                    extended.insert(value)
                }
            }
            sums = extended
        }

        return sums.sorted().map {
            normalized(base + sides * Double($0) / Double(Self.ticksPerUnit))
        }
    }

    func breakdown(ofTotal total: Double) -> EquipmentLoad.Breakdown? {
        guard let counts = counts(ofTotal: total) else { return nil }
        let perSide = zip(plates, counts)
            .filter { $0.1 > 0 }
            .map { EquipmentLoad.PlateCount(plate: $0.0.weight, count: $0.1) }
        return .plates(base: base, perSide: perSide, singleSided: singleSided)
    }

    /// Plates to add (positive counts) or remove (negative counts) to go from one total to another.
    /// Nil when either total is not loadable. Empty when the plates do not change.
    func change(fromTotal previous: Double, toTotal total: Double) -> [EquipmentLoad.PlateCount]? {
        guard let before = counts(ofTotal: previous),
              let after = counts(ofTotal: total),
              let beforeTicks = sideTicks(ofTotal: previous),
              let afterTicks = sideTicks(ofTotal: total) else { return nil }

        // Going up, prefer adding plates to what is already on the bar, using only
        // what is left of each size, so the lifter does not take plates off first.
        if afterTicks > beforeTicks {
            let remaining = zip(plates, before).map { plate, used in
                plate.limit.map { max(0, $0 - used) } ?? Int.max
            }
            if let added = decompose(afterTicks - beforeTicks, caps: remaining) {
                return zip(plates, added)
                    .filter { $0.1 > 0 }
                    .map { EquipmentLoad.PlateCount(plate: $0.0.weight, count: $0.1) }
            }
        }

        return zip(plates, zip(before, after))
            .filter { $0.1.0 != $0.1.1 }
            .map { EquipmentLoad.PlateCount(plate: $0.0.weight, count: $0.1.1 - $0.1.0) }
    }

    // MARK: Exact search

    private func sideTicks(ofTotal total: Double) -> Int? {
        let ticks = Int(((total - base) / sides * Double(Self.ticksPerUnit)).rounded())
        return ticks >= 0 ? ticks : nil
    }

    private func counts(ofTotal total: Double) -> [Int]? {
        guard let ticks = sideTicks(ofTotal: total) else { return nil }
        return decompose(ticks, caps: plates.map { $0.limit ?? Int.max })
    }

    /// Finds plate counts (aligned with `plates`) that sum to `ticks` without exceeding `caps`.
    /// Tries the heaviest plates first, so where a greedy fill works it gives the same answer.
    /// Dead ends are remembered, so the search is bounded by plates x ticks.
    private func decompose(_ ticks: Int, caps: [Int]) -> [Int]? {
        var deadEnds = Set<Int>()

        func search(_ index: Int, _ remaining: Int) -> [Int]? {
            if remaining == 0 {
                return [Int](repeating: 0, count: plates.count - index)
            }
            guard index < plates.count else { return nil }
            let key = index * (ticks + 1) + remaining
            if deadEnds.contains(key) { return nil }

            let plate = plates[index]
            var count = min(caps[index], remaining / plate.ticks)
            while count >= 0 {
                if let rest = search(index + 1, remaining - count * plate.ticks) {
                    return [count] + rest
                }
                count -= 1
            }
            deadEnds.insert(key)
            return nil
        }

        return search(0, ticks)
    }
}

// MARK: - Weight Stack

/// A selectorized stack with an optional set of add-on free weights.
struct WeightStackRule: LoadingRule {
    let config: CableMachineConfig
    private let weights: [Double]

    init(config: CableMachineConfig) {
        self.config = config
        self.weights = Array(Set(config.availableWeights.map(normalized))).sorted()
    }

    var maximumTotal: Double { weights.last ?? 0 }

    var typicalStep: Double {
        let smallestTier = config.plateTiers.map(\.plateWeight).filter { $0 > 0 }.min()
        return max(smallestTier ?? 1, 1)
    }

    func totals(upTo bound: Double) -> [Double] {
        weights.filter { $0 <= bound }
    }

    func breakdown(ofTotal total: Double) -> EquipmentLoad.Breakdown? {
        guard let parts = config.weightBreakdown(for: total) else { return nil }
        return .stack(pin: parts.pin, pinWeight: parts.pinWeight, freeWeight: parts.freeWeight)
    }
}

// MARK: - Fixed Set

/// A fixed list of weights: dumbbells, kettlebells.
struct FixedSetRule: LoadingRule {
    private let weights: [Double]

    /// Nil when the list is empty, since a rule with nothing loadable would reject everything.
    init?(weights: [Double]) {
        let cleaned = Array(Set(weights.filter { $0.isFinite && $0 >= 0 }.map(normalized))).sorted()
        guard !cleaned.isEmpty else { return nil }
        self.weights = cleaned
    }

    var maximumTotal: Double { weights.last ?? 0 }

    var typicalStep: Double { 1 }

    func totals(upTo bound: Double) -> [Double] {
        weights.filter { $0 <= bound }
    }

    func breakdown(ofTotal total: Double) -> EquipmentLoad.Breakdown? {
        weights.contains { abs($0 - total) < 0.005 } ? .fixed : nil
    }
}
