import Foundation

// MARK: - Exercise Suggestion Preference

/// User preference for how often an exercise should be suggested
enum ExerciseSuggestionPreference: String, Codable, CaseIterable, Equatable {
    case normal = "Normal"
    case preferMore = "Suggest More"
    case preferLess = "Suggest Less"
    case doNotSuggest = "Do Not Suggest"

    var displayName: String { rawValue }

    var description: String {
        switch self {
        case .normal:
            return "Suggested normally in generated workouts"
        case .preferMore:
            return "Prioritized when building workouts"
        case .preferLess:
            return "Only used when no better option exists"
        case .doNotSuggest:
            return "Never included in generated workouts"
        }
    }

    var iconName: String {
        switch self {
        case .normal: return "equal.circle"
        case .preferMore: return "arrow.up.circle.fill"
        case .preferLess: return "arrow.down.circle"
        case .doNotSuggest: return "xmark.circle.fill"
        }
    }

    var color: String {
        switch self {
        case .normal: return "gray"
        case .preferMore: return "green"
        case .preferLess: return "orange"
        case .doNotSuggest: return "red"
        }
    }
}

// MARK: - Exercise Preference Entry

/// A single exercise preference entry
struct ExercisePreferenceEntry: Codable, Identifiable, Equatable {
    let id: UUID
    let exerciseName: String
    var preference: ExerciseSuggestionPreference
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        exerciseName: String,
        preference: ExerciseSuggestionPreference,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.exerciseName = exerciseName
        self.preference = preference
        self.updatedAt = updatedAt
    }
}

