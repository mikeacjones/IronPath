import Foundation

// MARK: - Equipment Load

/// One Gym Profile's equipment, seen in one unit in effect.
///
/// Answers which weights are loadable on a piece of equipment, how a loadable weight is
/// made up, and how a weight is shown and read. Every `Double` crossing this interface is
/// in `unit`, except the `value` argument of `weight(_:from:)`.
///
/// It is an immutable value that reads no singleton. Build a new one when the profile or
/// workout changes.
struct EquipmentLoad: Sendable {
    /// The unit in effect.
    let unit: WeightUnit

    private let profile: GymProfile
    private let locale: Locale

    /// Weights are judged loadable at the precision they are shown, so a kg plate set
    /// seen in lbs survives a show and read round trip.
    fileprivate static let displayTolerance = 0.005 + 1e-9

    /// The unit in effect is the workout's unit if a workout is given, else the profile's.
    init(profile: GymProfile, workout: Workout? = nil, locale: Locale = .current) {
        self.init(
            profile: profile,
            unit: workout?.weightUnit ?? profile.preferredWeightUnit,
            locale: locale
        )
    }

    init(profile: GymProfile, unit: WeightUnit, locale: Locale = .current) {
        self.profile = profile
        self.unit = unit
        self.locale = locale
    }

    // MARK: - Types

    struct PlateCount: Equatable, Sendable {
        let plate: Double
        /// Positive in a `Breakdown`. In `Station.plateChange`, positive adds plates and negative removes them.
        let count: Int
    }

    enum Breakdown: Equatable, Sendable {
        /// A bar, sled or carriage plus plates on each side (or one side when `singleSided`).
        case plates(base: Double, perSide: [PlateCount], singleSided: Bool)
        /// A weight stack pin plus free weights.
        case stack(pin: Int, pinWeight: Double, freeWeight: Double)
        /// A weight that is simply picked: a dumbbell, a kettlebell, an unconstrained weight.
        case fixed
    }

    // MARK: - Show

    /// "245 lbs", or "245" when `showingUnit` is false. Uses the locale's decimal separator.
    func text(_ weight: Double, showingUnit: Bool = true) -> String {
        let number = formatted(weight, places: Self.decimalPlaces(for: weight))
        return showingUnit ? "\(number) \(unit.abbreviation)" : number
    }

    /// The weight as it is edited in a text field: the locale's decimal separator and no
    /// grouping, so appending a digit never reflows the digits already typed.
    func editableText(_ weight: Double) -> String {
        formatted(weight, places: Self.decimalPlaces(for: weight), grouping: false)
    }

    /// The locale's decimal separator, which `weight(from:)` reads.
    var decimalSeparator: String {
        locale.decimalSeparator ?? "."
    }

    /// "12.5K lbs", "1.2M lbs", or "950 lbs".
    func volume(_ volume: Double, showingUnit: Bool = true) -> String {
        let number: String
        if volume >= 1_000_000 {
            number = formatted(volume / 1_000_000, places: 1, minimumPlaces: 0, grouping: false) + "M"
        } else if volume >= 1000 {
            number = formatted(volume / 1000, places: 1, minimumPlaces: 0, grouping: false) + "K"
        } else {
            number = formatted(volume.rounded(), places: 0, grouping: false)
        }
        return showingUnit ? "\(number) \(unit.abbreviation)" : number
    }

    /// "102.5": always a "." separator and no grouping, for text sent to a language model.
    func promptText(_ weight: Double) -> String {
        String(
            format: "%.\(Self.decimalPlaces(for: weight))f",
            locale: Locale(identifier: "en_US_POSIX"),
            weight
        )
    }

    /// The profile's loadable equipment as plain text for a language model, in `unit`.
    func promptEquipmentSummary() -> String {
        var lines = ["Weight unit: \(unit.abbreviation)"]

        for equipment in Equipment.allCases where profile.availableEquipment.contains(equipment) {
            let station = on(equipment)
            switch equipment {
            case .barbell, .trapBar, .squat, .smithMachine, .legPress:
                let plates = profile.defaultAvailablePlates
                    .map { promptText(weight($0.weight, from: profile.preferredWeightUnit)) }
                    .joined(separator: ", ")
                lines.append("\(equipment.rawValue): base weight \(promptText(station.baseWeight ?? 0)), plates per side \(plates)")
            case .dumbbells, .kettlebells:
                let weights = Self.loadable(on: station, limit: 200)
                if !weights.isEmpty {
                    lines.append("\(equipment.rawValue): \(weights.map(promptText).joined(separator: ", "))")
                }
            case .cables:
                let weights = Self.loadable(on: station, limit: 200)
                if let first = weights.first, let last = weights.last {
                    lines.append("\(equipment.rawValue): \(weights.count) weights from \(promptText(first)) to \(promptText(last))")
                }
            default:
                continue
            }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Read

    /// Reads a weight the way it is typed: the locale's decimal separator, tolerating grouping.
    /// Nil for empty, negative or non-numeric text.
    func weight(from text: String) -> Double? {
        let decimal = locale.decimalSeparator ?? "."
        let grouping = locale.groupingSeparator ?? ","

        var cleaned = text.unicodeScalars
            .filter { !CharacterSet.whitespacesAndNewlines.contains($0) }
            .map(String.init)
            .joined()
        guard !cleaned.isEmpty else { return nil }

        if grouping != decimal {
            cleaned = cleaned.replacingOccurrences(of: grouping, with: "")
        }
        if decimal != "." {
            cleaned = cleaned.replacingOccurrences(of: decimal, with: ".")
        }

        // Digits and at most one ".": rejects signs, exponents, "inf" and "nan".
        var seenPoint = false
        var seenDigit = false
        for character in cleaned {
            if character == "." {
                if seenPoint { return nil }
                seenPoint = true
            } else if character.isASCII, character.isNumber {
                seenDigit = true
            } else {
                return nil
            }
        }
        guard seenDigit, let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }

    // MARK: - Cross-unit input

    /// A value given in another unit (history, agent tools), in `unit`.
    func weight(_ value: Double, from other: WeightUnit) -> Double {
        WeightUnit.convert(value, from: other, to: unit)
    }

    // MARK: - Equipment

    /// The loadable weights of one piece of equipment. `exercise` selects per-exercise
    /// plates, bar or sled weight, single-sided flag and cable stack.
    func on(_ equipment: Equipment, exercise: String? = nil) -> Station {
        let native = profile.preferredWeightUnit
        let rule: (any LoadingRule)?
        var nativeUnit = native
        var base: Double?

        switch equipment {
        case .barbell, .squat, .trapBar, .smithMachine, .legPress:
            let baseWeight = Self.baseWeight(of: profile, for: equipment, exercise: exercise)
            let plates = exercise.flatMap { profile.exercisePlateConfigs[$0] } ?? profile.defaultAvailablePlates
            let singleSided = exercise.flatMap { profile.exerciseSingleSided[$0] } ?? false
            rule = PlateLoadedRule(base: baseWeight, plates: plates, singleSided: singleSided)
            base = baseWeight

        case .cables:
            let config = exercise.flatMap { profile.cableMachineConfigs[$0] } ?? profile.defaultCableConfig
            rule = WeightStackRule(config: config)

        case .dumbbells:
            if let specific = profile.availableDumbbells {
                rule = FixedSetRule(weights: Array(specific))
            } else if profile.dumbbellIncrement > 0, profile.dumbbellMinWeight <= profile.dumbbellMaxWeight {
                let steps = ((profile.dumbbellMaxWeight - profile.dumbbellMinWeight) / profile.dumbbellIncrement + 1e-9).rounded(.down)
                let capped = Int(min(steps, 10_000))
                rule = FixedSetRule(weights: (0...capped).map { profile.dumbbellMinWeight + Double($0) * profile.dumbbellIncrement })
            } else {
                rule = FixedSetRule(weights: [profile.dumbbellMinWeight])
            }

        case .kettlebells:
            if let configured = profile.availableKettlebells, !configured.isEmpty {
                // The profile's own list, in the profile's unit like dumbbells.
                rule = FixedSetRule(weights: configured)
            } else {
                // Nothing configured (nil or empty): the built-in standard set in the unit
                // in effect, used as it is rather than converted.
                nativeUnit = unit
                rule = FixedSetRule(weights: GymProfile.standardKettlebells(for: unit))
            }

        default:
            rule = nil
        }

        return Station(
            rule: rule,
            ruleUnit: nativeUnit,
            unit: unit,
            baseWeight: base.map { WeightUnit.convert($0, from: native, to: unit) }
        )
    }

    // MARK: - Gym Profile unit change

    /// Rewrites every stored equipment number in `profile` into `unit` and sets its
    /// preferred unit. Converted equipment sizes round to 2.5 lbs or 1.25 kg, so plates and
    /// stack weights stay sizes a gym really has.
    static func convertEquipment(in profile: inout GymProfile, to unit: WeightUnit) {
        let source = profile.preferredWeightUnit
        guard source != unit else { return }

        func convertWeight(_ weight: Double) -> Double {
            let converted = WeightUnit.convert(weight, from: source, to: unit)
            let increment = unit == .kilograms ? 1.25 : 2.5
            return (converted / increment).rounded() * increment
        }
        func convertConfig(_ config: CableMachineConfig) -> CableMachineConfig {
            var converted = config
            converted.plateTiers = config.plateTiers.map { tier in
                var tier = tier
                tier.plateWeight = convertWeight(tier.plateWeight)
                return tier
            }
            converted.freeWeights = config.freeWeights.map { freeWeight in
                var freeWeight = freeWeight
                freeWeight.weight = convertWeight(freeWeight.weight)
                return freeWeight
            }
            return converted
        }
        func convertPlates(_ plates: [AvailablePlate]) -> [AvailablePlate] {
            // A plate set still equal to the source unit's standard set becomes the
            // target unit's standard set: converting 35 lb plates gives 16.25 kg
            // plates, which do not exist.
            if Set(plates) == Set(GymProfile.standardPlates(for: source)) {
                return GymProfile.standardPlates(for: unit)
            }
            return plates.map { AvailablePlate(weight: convertWeight($0.weight), count: $0.count) }
        }
        func convertDumbbells(_ weights: Set<Double>) -> Set<Double> {
            let standard = { (u: WeightUnit) in Set(GymProfile.standardDumbbells(for: u)) }
            if weights == standard(source) { return standard(unit) }
            return Set(weights.map { convertWeight($0) })
        }

        func convertKettlebells(_ weights: [Double]) -> [Double] {
            // Same rule as dumbbells: a list still equal to the source unit's standard set
            // becomes the target unit's standard set, since 8 kg does not convert to 17.5 lbs.
            if Set(weights) == Set(GymProfile.standardKettlebells(for: source)) {
                return GymProfile.standardKettlebells(for: unit)
            }
            return Array(Set(weights.map { convertWeight($0) })).sorted()
        }

        profile.defaultCableConfig = convertConfig(profile.defaultCableConfig)
        profile.cableMachineConfigs = profile.cableMachineConfigs.mapValues(convertConfig)

        profile.dumbbellIncrement = convertWeight(profile.dumbbellIncrement)
        profile.dumbbellMinWeight = convertWeight(profile.dumbbellMinWeight)
        profile.dumbbellMaxWeight = convertWeight(profile.dumbbellMaxWeight)
        profile.availableDumbbells = profile.availableDumbbells.map(convertDumbbells)

        profile.availableKettlebells = profile.availableKettlebells.map(convertKettlebells)

        profile.defaultAvailablePlates = convertPlates(profile.defaultAvailablePlates)
        profile.exercisePlateConfigs = profile.exercisePlateConfigs.mapValues(convertPlates)

        if profile.selectedBarWeight != GymProfile.customBarWeightTag {
            profile.selectedBarWeight = convertWeight(profile.selectedBarWeight)
        }
        if profile.customBarWeight > 0 {
            profile.customBarWeight = convertWeight(profile.customBarWeight)
        }
        profile.exerciseMachineWeights = profile.exerciseMachineWeights.mapValues { convertWeight($0) }

        profile.preferredWeightUnit = unit
    }

    // MARK: - Station

    /// The loadable weights of one piece of equipment, in the unit in effect.
    struct Station: Sendable {
        /// False when every weight >= 0 is loadable.
        let isConstrained: Bool

        /// The weight of the empty bar, sled or carriage for plate-loaded equipment; nil otherwise.
        let baseWeight: Double?

        private let rule: (any LoadingRule)?
        private let ruleUnit: WeightUnit
        private let unit: WeightUnit

        fileprivate init(rule: (any LoadingRule)?, ruleUnit: WeightUnit, unit: WeightUnit, baseWeight: Double?) {
            self.rule = rule
            self.ruleUnit = ruleUnit
            self.unit = unit
            self.baseWeight = baseWeight
            self.isConstrained = rule != nil
        }

        func isLoadable(_ weight: Double) -> Bool {
            guard weight.isFinite, weight >= 0 else { return false }
            guard rule != nil else { return true }
            let candidates = window(around: weight, above: 1)
            return candidates.effective.contains { abs($0 - weight) <= EquipmentLoad.displayTolerance }
        }

        /// The loadable weight closest to `weight`; the lower one on a tie.
        func nearest(to weight: Double) -> Double {
            guard weight.isFinite else { return weight }
            let target = max(0, weight)
            guard rule != nil else { return target }

            var lower: Double?
            var upper: Double?
            for candidate in window(around: target, above: 1).effective {
                if candidate <= target {
                    lower = candidate
                } else {
                    upper = candidate
                    break
                }
            }
            switch (lower, upper) {
            case let (lower?, upper?):
                return target - lower <= upper - target + 1e-9 ? lower : upper
            case let (lower?, nil):
                return lower
            case let (nil, upper?):
                return upper
            case (nil, nil):
                return target
            }
        }

        /// The next loadable weight above `weight`. Nil at the top, and for unconstrained equipment.
        func next(above weight: Double) -> Double? {
            guard rule != nil, weight.isFinite else { return nil }
            return window(around: weight + 0.01, above: 1).effective
                .first { $0 > weight + EquipmentLoad.displayTolerance }
        }

        /// The next loadable weight below `weight`. Nil at the bottom, and for unconstrained equipment.
        func next(below weight: Double) -> Double? {
            guard rule != nil, weight.isFinite else { return nil }
            return window(around: weight, above: 0).effective
                .last { $0 < weight - EquipmentLoad.displayTolerance }
        }

        /// Up to `count` loadable weights around `weight`, ascending, including the nearest.
        func nearby(_ weight: Double, count: Int = 7) -> [Double] {
            guard count > 0, weight.isFinite else { return [] }
            guard rule != nil else { return [max(0, weight)] }

            let center = nearest(to: weight)
            let candidates = window(around: max(0, weight), above: count).effective
            guard let centerIndex = candidates.indices.min(by: {
                abs(candidates[$0] - center) < abs(candidates[$1] - center)
            }) else { return [] }

            let end = min(candidates.count, max(0, centerIndex - count / 2) + count)
            let start = max(0, end - count)
            return Array(candidates[start..<end])
        }

        /// How a loadable weight is made up. Nil when the weight is not loadable, or
        /// (for cable stacks) when it needs only free weights and no pin.
        func breakdown(of weight: Double) -> Breakdown? {
            guard weight.isFinite, weight >= 0 else { return nil }
            guard let rule else { return .fixed }

            let candidates = window(around: weight, above: 1)
            guard let index = candidates.effective.indices.first(where: {
                abs(candidates.effective[$0] - weight) <= EquipmentLoad.displayTolerance
            }), let native = rule.breakdown(ofTotal: candidates.native[index]) else { return nil }

            switch native {
            case let .plates(base, perSide, singleSided):
                return .plates(
                    base: toUnit(base),
                    perSide: perSide.map { PlateCount(plate: toUnit($0.plate), count: $0.count) },
                    singleSided: singleSided
                )
            case let .stack(pin, pinWeight, freeWeight):
                return .stack(pin: pin, pinWeight: toUnit(pinWeight), freeWeight: toUnit(freeWeight))
            case .fixed:
                return .fixed
            }
        }

        /// Plates to add (positive counts) or take off (negative counts), heaviest first, when
        /// going from one loadable weight to another on plate-loaded equipment. Nil when
        /// the equipment is not plate-loaded, either weight is not loadable, or nothing changes.
        func plateChange(from previous: Double, to weight: Double) -> [PlateCount]? {
            guard let plateRule = rule as? PlateLoadedRule,
                  let from = nativeTotal(of: previous),
                  let to = nativeTotal(of: weight),
                  let change = plateRule.change(fromTotal: from, toTotal: to),
                  !change.isEmpty else { return nil }
            return change.map { PlateCount(plate: toUnit($0.plate), count: $0.count) }
        }

        // MARK: Search window

        private func toUnit(_ weight: Double) -> Double {
            WeightUnit.convert(weight, from: ruleUnit, to: unit)
        }

        private func toRule(_ weight: Double) -> Double {
            WeightUnit.convert(weight, from: unit, to: ruleUnit)
        }

        /// The rule's native total that `weight` matches at display precision.
        private func nativeTotal(of weight: Double) -> Double? {
            guard weight.isFinite, weight >= 0 else { return nil }
            let candidates = window(around: weight, above: 1)
            return candidates.effective.indices.first(where: {
                abs(candidates.effective[$0] - weight) <= EquipmentLoad.displayTolerance
            }).map { candidates.native[$0] }
        }

        /// Loadable totals, ascending, from the lowest up to at least `above` totals that are
        /// at or above `target` (or the rule's maximum). Native and effective values pair by index.
        private func window(around target: Double, above needed: Int) -> (native: [Double], effective: [Double]) {
            guard let rule else { return ([], []) }

            let nativeTarget = toRule(target)
            var step = max(rule.typicalStep, 1)
            var native: [Double] = []
            var effective: [Double] = []

            // Doubling reaches the rule's finite maximum in a bounded number of rounds.
            for _ in 0..<40 {
                let bound = nativeTarget + step
                native = rule.totals(upTo: bound)
                effective = native.map(toUnit)
                let enough = effective.filter { $0 >= target - 1e-9 }.count >= needed
                if enough || bound >= rule.maximumTotal { break }
                step *= 2
            }
            return (native, effective)
        }
    }

    // MARK: - Private helpers

    /// The empty bar, sled or carriage weight in the profile's unit.
    private static func baseWeight(of profile: GymProfile, for equipment: Equipment, exercise: String?) -> Double {
        if let exercise, let weight = profile.exerciseMachineWeights[exercise] {
            return weight
        }
        switch equipment {
        case .barbell, .squat, .trapBar:
            return profile.barWeight
        case .smithMachine:
            return profile.preferredWeightUnit == .kilograms ? 10 : 20
        default:
            return 0
        }
    }

    /// Whole-number decimal places to show: none, one or two, so 2.5 and 1.25 stay readable.
    private static func decimalPlaces(for weight: Double) -> Int {
        let hundredths = (weight * 100).rounded() / 100
        if hundredths.truncatingRemainder(dividingBy: 1) == 0 { return 0 }
        if hundredths * 10 == (hundredths * 10).rounded() { return 1 }
        return 2
    }

    private func formatted(_ value: Double, places: Int, minimumPlaces: Int? = nil, grouping: Bool = true) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = grouping
        formatter.minimumFractionDigits = minimumPlaces ?? places
        formatter.maximumFractionDigits = places
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// Loadable weights in ascending order, at most `limit` of them.
    private static func loadable(on station: Station, limit: Int) -> [Double] {
        guard station.isConstrained else { return [] }
        var weights = [station.nearest(to: 0)]
        while weights.count < limit, let next = station.next(above: weights[weights.count - 1]) {
            weights.append(next)
        }
        return weights
    }
}
