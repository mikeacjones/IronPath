import Foundation

// MARK: - AI Model

/// A specific model offered by an AI provider
struct AIModel: Identifiable, Hashable, Codable {
    let id: String
    let displayName: String
    let description: String
    let costTier: CostTier
    let providerId: String

    enum CostTier: String, Codable {
        case low = "$"
        case medium = "$$"
        case high = "$$$"
        case veryHigh = "$$$$"
    }
}

// MARK: - AI Provider Type

/// The supported AI providers, with the display data the settings screens show.
enum AIProviderType: String, CaseIterable, Codable {
    case anthropic = "anthropic"
    case openai = "openai"

    var displayName: String {
        switch self {
        case .anthropic: return "Anthropic (Claude)"
        case .openai: return "OpenAI (GPT)"
        }
    }

    /// The provider's company name, without the model family.
    var shortName: String {
        switch self {
        case .anthropic: return "Anthropic"
        case .openai: return "OpenAI"
        }
    }

    var iconName: String {
        switch self {
        case .anthropic: return "brain.head.profile"
        case .openai: return "sparkles"
        }
    }

    /// The models the lifter can choose from; the first is the default.
    var models: [AIModel] {
        switch self {
        case .anthropic:
            return [
                AIModel(
                    id: "claude-haiku-4-5-20251001",
                    displayName: "Claude 4.5 Haiku",
                    description: "Fastest & cheapest - Good for most workouts",
                    costTier: .low,
                    providerId: rawValue
                ),
                AIModel(
                    id: "claude-sonnet-4-20250514",
                    displayName: "Claude 4 Sonnet",
                    description: "Balanced - Better reasoning",
                    costTier: .medium,
                    providerId: rawValue
                ),
                AIModel(
                    id: "claude-opus-4-20250514",
                    displayName: "Claude 4 Opus",
                    description: "Most capable - Best for complex requests",
                    costTier: .high,
                    providerId: rawValue
                )
            ]
        case .openai:
            return [
                AIModel(
                    id: "gpt-4o-mini",
                    displayName: "GPT-4o Mini",
                    description: "Fast & affordable - Good for most workouts",
                    costTier: .low,
                    providerId: rawValue
                ),
                AIModel(
                    id: "gpt-4o",
                    displayName: "GPT-4o",
                    description: "Balanced - Great reasoning and speed",
                    costTier: .medium,
                    providerId: rawValue
                ),
                AIModel(
                    id: "gpt-4-turbo",
                    displayName: "GPT-4 Turbo",
                    description: "Most capable - Best for complex requests",
                    costTier: .high,
                    providerId: rawValue
                )
            ]
        }
    }

    /// Where the lifter gets an API key.
    var apiKeyURL: URL? {
        switch self {
        case .anthropic: return URL(string: "https://console.anthropic.com")
        case .openai: return URL(string: "https://platform.openai.com/api-keys")
        }
    }

    var setupInstructions: String {
        switch self {
        case .anthropic:
            return "Get your API key from console.anthropic.com. Claude is excellent at understanding workout context and creating personalized training programs."
        case .openai:
            return "Get your API key from platform.openai.com. GPT models offer strong general reasoning and are widely trusted."
        }
    }
}
