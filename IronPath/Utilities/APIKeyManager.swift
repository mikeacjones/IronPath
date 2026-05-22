import Foundation

/// Manages storage and retrieval of the Anthropic API key
class APIKeyManager {
    static let shared = APIKeyManager()

    private let apiKeyKey = "anthropic_api_key"

    private init() {}

    /// Save the API key securely on this device.
    func saveAPIKey(_ key: String) {
        CloudSyncManager.shared.saveAPIKey(key)
    }

    /// Retrieve the stored API key
    func getAPIKey() -> String? {
        // First try secure local storage, with legacy migration handled by CloudSyncManager.
        if let storedKey = CloudSyncManager.shared.loadAPIKey(), !storedKey.isEmpty {
            return storedKey
        }

        // Fallback to environment variable
        if let envKey = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"], !envKey.isEmpty {
            return envKey
        }

        return nil
    }

    /// Check if an API key is configured
    var hasAPIKey: Bool {
        return getAPIKey() != nil
    }

    /// Clear the stored API key
    func clearAPIKey() {
        KeychainStore.delete(forKey: apiKeyKey)
        UserDefaults.standard.removeObject(forKey: apiKeyKey)
        NSUbiquitousKeyValueStore.default.removeObject(forKey: apiKeyKey)
        NSUbiquitousKeyValueStore.default.removeObject(forKey: "cloud_api_key")
        NSUbiquitousKeyValueStore.default.synchronize()
    }
}
