import Foundation

/// String-backed enums that decode unknown raw values to a fallback instead of throwing.
///
/// Data written by a newer app version (e.g. a new `Equipment` case synced from another
/// device) must not make an entire workout or profile undecodable.
protocol LenientDecodableEnum: RawRepresentable, Decodable where RawValue == String {
    static var decodingFallback: Self { get }
}

extension LenientDecodableEnum {
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: raw) ?? Self.decodingFallback
    }
}

extension KeyedDecodingContainer {
    /// Decodes a set of string-backed enum values, dropping values this build doesn't know.
    func decodeLenientSet<T: RawRepresentable & Hashable>(
        _ type: T.Type,
        forKey key: Key
    ) throws -> Set<T>? where T.RawValue == String {
        guard let raw = try decodeIfPresent([String].self, forKey: key) else { return nil }
        return Set(raw.compactMap(T.init(rawValue:)))
    }

    /// Decodes an optional string-backed enum, treating unknown values as absent.
    func decodeLenientIfPresent<T: RawRepresentable>(
        _ type: T.Type,
        forKey key: Key
    ) throws -> T? where T.RawValue == String {
        guard let raw = try decodeIfPresent(String.self, forKey: key) else { return nil }
        return T(rawValue: raw)
    }
}

/// Decodes an array element-by-element, skipping elements that fail to decode.
struct LossyArray<Element: Decodable>: Decodable {
    var elements: [Element]
    var failedCount: Int

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var elements: [Element] = []
        var failed = 0
        while !container.isAtEnd {
            if let element = try? container.decode(Element.self) {
                elements.append(element)
            } else {
                failed += 1
                _ = try? container.decode(AnyDecodable.self)
            }
        }
        self.elements = elements
        self.failedCount = failed
    }
}

/// Consumes any JSON value so an unkeyed container can advance past a bad element.
private struct AnyDecodable: Decodable {
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { return }
        if (try? container.decode(Bool.self)) != nil { return }
        if (try? container.decode(Double.self)) != nil { return }
        if (try? container.decode(String.self)) != nil { return }
        if (try? container.decode([AnyDecodable].self)) != nil { return }
        if (try? container.decode([String: AnyDecodable].self)) != nil { return }
    }
}

// MARK: - Fallbacks for persisted enums

extension Equipment: LenientDecodableEnum {
    static var decodingFallback: Equipment { .bodyweightOnly }
}

extension SetType: LenientDecodableEnum {
    static var decodingFallback: SetType { .standard }
}

extension ExerciseGroupType: LenientDecodableEnum {
    static var decodingFallback: ExerciseGroupType { .superset }
}

extension WeightUnit: LenientDecodableEnum {
    static var decodingFallback: WeightUnit { .pounds }
}

extension ExerciseDifficulty: LenientDecodableEnum {
    static var decodingFallback: ExerciseDifficulty { .intermediate }
}

extension FitnessLevel: LenientDecodableEnum {
    static var decodingFallback: FitnessLevel { .intermediate }
}

extension TrainingStyle: LenientDecodableEnum {
    static var decodingFallback: TrainingStyle { .hypertrophy }
}

extension WorkoutSplit: LenientDecodableEnum {
    static var decodingFallback: WorkoutSplit { .pushPullLegs }
}

extension TechniqueRequirementMode: LenientDecodableEnum {
    static var decodingFallback: TechniqueRequirementMode { .allowed }
}

extension ExerciseSuggestionPreference: LenientDecodableEnum {
    static var decodingFallback: ExerciseSuggestionPreference { .normal }
}

extension CustomEquipment.CustomEquipmentType: LenientDecodableEnum {
    static var decodingFallback: CustomEquipment.CustomEquipmentType { .equipmentCategory }
}

extension CustomEquipment.WeightConfiguration: LenientDecodableEnum {
    static var decodingFallback: CustomEquipment.WeightConfiguration { .fixedWeight }
}
