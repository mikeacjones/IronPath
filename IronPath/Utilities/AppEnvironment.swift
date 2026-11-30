import Foundation

/// Process-level configuration, mainly to keep tests away from the user's real data.
nonisolated enum AppEnvironment {
    /// Hosted unit tests run inside the app process with this variable set.
    static let isRunningUnitTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    /// UI tests launch the app with this argument.
    static let isUITesting = ProcessInfo.processInfo.arguments.contains("-uiTesting")

    /// When true, nothing is read from or written to persistent storage or iCloud.
    static var usesEphemeralStorage: Bool { isRunningUnitTests || isUITesting }

    private static let ephemeralSuiteName = "com.kotrs.IronPath.ephemeral"

    /// User defaults for app state. Tests get a throwaway suite that starts empty.
    static let defaults: UserDefaults = {
        guard usesEphemeralStorage, let suite = UserDefaults(suiteName: ephemeralSuiteName) else {
            return .standard
        }
        suite.removePersistentDomain(forName: ephemeralSuiteName)
        return suite
    }()
}
