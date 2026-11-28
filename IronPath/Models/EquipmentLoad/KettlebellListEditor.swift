import Foundation

// MARK: - Kettlebell List Editor

/// The edits to a Gym Profile's kettlebell weights, kept apart from SwiftUI so the
/// validation can be tested without a view.
///
/// The list starts as the profile's configured weights, or the unit's standard set when
/// none are configured. It is always sorted, free of duplicates and never empty: removing
/// the last kettlebell puts the standard set back, which is also what Equipment Load uses
/// for a profile with none configured. `profileValue` is what to store on the profile.
struct KettlebellListEditor: Equatable, Sendable {
    let unit: WeightUnit
    private(set) var weights: [Double]

    enum Rejection: Equatable, Sendable {
        /// Empty, zero, negative or not a number.
        case notAWeight
        /// Heavier than `GymProfile.kettlebellMaxWeight(for:)`.
        case tooHeavy
        case duplicate
        case tooMany
    }

    /// Most kettlebells a profile can hold; a real set is well under this.
    static let maximumCount = 50

    /// `configured` is the profile's `availableKettlebells`, in `unit`.
    init(configured: [Double]?, unit: WeightUnit) {
        self.unit = unit
        let cleaned = Self.cleaned(configured ?? [], unit: unit)
        self.weights = cleaned.isEmpty ? GymProfile.standardKettlebells(for: unit) : cleaned
    }

    /// What to store in `GymProfile.availableKettlebells`: nil while the list is the
    /// standard set, since nil follows the built-in set and behaves the same.
    var profileValue: [Double]? {
        weights == GymProfile.standardKettlebells(for: unit) ? nil : weights
    }

    /// Adds a kettlebell, keeping the list sorted. A rejected weight changes nothing.
    @discardableResult
    mutating func add(_ weight: Double?) -> Rejection? {
        guard let weight, weight.isFinite, weight > 0 else { return .notAWeight }
        let rounded = Self.round(weight)
        guard rounded > 0 else { return .notAWeight }
        guard rounded <= GymProfile.kettlebellMaxWeight(for: unit) else { return .tooHeavy }
        guard !weights.contains(rounded) else { return .duplicate }
        guard weights.count < Self.maximumCount else { return .tooMany }
        weights.append(rounded)
        weights.sort()
        return nil
    }

    /// Removes a kettlebell. Removing the last one puts the standard set back.
    mutating func remove(_ weight: Double) {
        weights.removeAll { $0 == weight }
        if weights.isEmpty { weights = GymProfile.standardKettlebells(for: unit) }
    }

    mutating func resetToStandard() {
        weights = GymProfile.standardKettlebells(for: unit)
    }

    /// Hundredths: finer than any real kettlebell, and it makes equal weights compare equal.
    private static func round(_ weight: Double) -> Double {
        (weight * 100).rounded() / 100
    }

    private static func cleaned(_ weights: [Double], unit: WeightUnit) -> [Double] {
        let limit = GymProfile.kettlebellMaxWeight(for: unit)
        let valid = weights.filter { $0.isFinite && round($0) > 0 && round($0) <= limit }.map(round)
        return Array(Set(valid)).sorted().prefix(maximumCount).map { $0 }
    }
}
