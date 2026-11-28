import Foundation

// MARK: - AI Provider Manager

/// Stores which AI provider and model the lifter selected, and their API keys.
/// `WorkoutAI` reads the connection from here; it performs no requests itself.
@Observable
@MainActor
final class AIProviderManager {
    static let shared = AIProviderManager()

    // MARK: - Properties

    var selectedProviderType: AIProviderType {
        didSet {
            UserDefaults.standard.set(selectedProviderType.rawValue, forKey: Keys.selectedProvider)
        }
    }

    var selectedModelId: String {
        didSet {
            UserDefaults.standard.set(selectedModelId, forKey: Keys.selectedModel)
        }
    }

    // MARK: - Private Properties

    private enum Keys {
        static let selectedProvider = "ai_selected_provider"
        static let selectedModel = "ai_selected_model"
        static let anthropicAPIKey = "anthropic_api_key"
        static let openaiAPIKey = "openai_api_key"
    }

    // MARK: - Initialization

    private init() {
        // Load saved provider selection
        if let savedProvider = UserDefaults.standard.string(forKey: Keys.selectedProvider),
           let providerType = AIProviderType(rawValue: savedProvider) {
            self.selectedProviderType = providerType
        } else {
            self.selectedProviderType = .anthropic // Default
        }

        // Load saved model selection
        self.selectedModelId = UserDefaults.standard.string(forKey: Keys.selectedModel) ?? ""

        // If no model selected, use default for the provider
        if selectedModelId.isEmpty {
            selectedModelId = selectedProviderType.models.first?.id ?? ""
        }
    }

    // MARK: - Model Access

    /// Currently selected model
    var selectedModel: AIModel? {
        selectedProviderType.models.first { $0.id == selectedModelId }
            ?? selectedProviderType.models.first
    }

    // MARK: - Configuration Status

    /// Check if the current provider is configured
    var isConfigured: Bool {
        hasAPIKey(for: selectedProviderType)
    }

    /// Check if a specific provider is configured
    func isConfigured(_ providerType: AIProviderType) -> Bool {
        hasAPIKey(for: providerType)
    }

    // MARK: - API Key Management

    /// Save API key for a provider
    func saveAPIKey(_ key: String, for providerType: AIProviderType) {
        let storageKey = apiKeyStorageKey(for: providerType)
        KeychainStore.save(key, forKey: storageKey)
        removeLegacyAPIKey(forKey: storageKey)
    }

    /// Get API key for a provider
    func getAPIKey(for providerType: AIProviderType) -> String? {
        let storageKey = apiKeyStorageKey(for: providerType)

        if let key = KeychainStore.load(forKey: storageKey) {
            return key
        }

        if let legacyKey = legacyAPIKey(forKey: storageKey) {
            KeychainStore.save(legacyKey, forKey: storageKey)
            removeLegacyAPIKey(forKey: storageKey)
            return legacyKey
        }

        if providerType == .anthropic, let legacyKey = CloudSyncManager.shared.loadAPIKey() {
            KeychainStore.save(legacyKey, forKey: storageKey)
            return legacyKey
        }

        // Fallback to environment variable
        let envVar = environmentVariable(for: providerType)
        if let envKey = ProcessInfo.processInfo.environment[envVar], !envKey.isEmpty {
            return envKey
        }

        return nil
    }

    /// Check if a provider has an API key
    func hasAPIKey(for providerType: AIProviderType) -> Bool {
        getAPIKey(for: providerType) != nil
    }

    /// Clear API key for a provider
    func clearAPIKey(for providerType: AIProviderType) {
        let storageKey = apiKeyStorageKey(for: providerType)
        KeychainStore.delete(forKey: storageKey)
        removeLegacyAPIKey(forKey: storageKey)
    }

    private func apiKeyStorageKey(for providerType: AIProviderType) -> String {
        switch providerType {
        case .anthropic: return Keys.anthropicAPIKey
        case .openai: return Keys.openaiAPIKey
        }
    }

    private func environmentVariable(for providerType: AIProviderType) -> String {
        switch providerType {
        case .anthropic: return "ANTHROPIC_API_KEY"
        case .openai: return "OPENAI_API_KEY"
        }
    }

    private func legacyAPIKey(forKey key: String) -> String? {
        if let value = NSUbiquitousKeyValueStore.default.string(forKey: key), !value.isEmpty {
            return value
        }

        if let value = UserDefaults.standard.string(forKey: key), !value.isEmpty {
            return value
        }

        return nil
    }

    private func removeLegacyAPIKey(forKey key: String) {
        NSUbiquitousKeyValueStore.default.removeObject(forKey: key)
        if key == Keys.anthropicAPIKey {
            NSUbiquitousKeyValueStore.default.removeObject(forKey: "cloud_api_key")
        }
        NSUbiquitousKeyValueStore.default.synchronize()
        UserDefaults.standard.removeObject(forKey: key)
    }

    // MARK: - Model Selection

    /// Select a model (validates it belongs to current provider)
    func selectModel(_ model: AIModel) {
        guard model.providerId == selectedProviderType.rawValue else { return }
        selectedModelId = model.id
    }

    /// Get the model ID for API calls
    var currentModelId: String {
        selectedModel?.id ?? selectedProviderType.models.first?.id ?? ""
    }
}
