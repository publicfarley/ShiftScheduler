import Foundation
import DeviceCheck
import ClaudeForFoundationModels

/// Everything that decides how the assistant authenticates to Claude, read
/// once from the bundle, process and device so the choice itself stays pure.
nonisolated struct AssistantEnvironment: Equatable, Sendable {
    /// The App Attest client ID (`clid_...`) from the `ClaudeClientID`
    /// Info.plist key, which the `CLAUDE_CLIENT_ID` build setting fills in.
    let clientID: String?
    /// A Developer API key from `ANTHROPIC_API_KEY` in the scheme's
    /// environment. Only Debug builds ever use it.
    let apiKey: String?
    let isSimulator: Bool
    let isDebug: Bool
    let attestationSupported: Bool

    static var live: AssistantEnvironment {
        #if targetEnvironment(simulator)
        let isSimulator = true
        #else
        let isSimulator = false
        #endif
        #if DEBUG
        let isDebug = true
        #else
        let isDebug = false
        #endif
        return AssistantEnvironment(
            clientID: Bundle.main.object(forInfoDictionaryKey: "ClaudeClientID") as? String,
            apiKey: ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"],
            isSimulator: isSimulator,
            isDebug: isDebug,
            attestationSupported: DCAppAttestService.shared.isSupported
        )
    }
}

/// The credential the assistant sends to Claude.
nonisolated enum AssistantAuth: Equatable, Sendable {
    /// Shipping builds: each install proves it's genuine with App Attest and
    /// gets a short-lived token. No key in the app, no proxy.
    case appAttest(clientID: String)
    /// Development only: App Attest can't run in the Simulator.
    case apiKey(String)

    var mode: AuthMode {
        switch self {
        case .appAttest(let clientID): .appAttest(clientID: clientID)
        case .apiKey(let key): .apiKey(key)
        }
    }

    /// Picks the credential, or nil when there's none to use. A device uses
    /// App Attest whenever a client ID is set; an API key is a Debug-only
    /// fallback, so a Release build never sends one.
    static func resolve(_ env: AssistantEnvironment) -> AssistantAuth? {
        let key = env.isDebug ? nonBlank(env.apiKey) : nil
        if env.isSimulator {
            return key.map(AssistantAuth.apiKey)
        }
        if let clientID = validClientID(env.clientID) {
            return .appAttest(clientID: clientID)
        }
        return key.map(AssistantAuth.apiKey)
    }

    static func availability(_ env: AssistantEnvironment) -> AssistantAvailability {
        switch resolve(env) {
        case nil: .notConfigured
        case .appAttest where !env.attestationSupported: .attestationUnsupported
        case .appAttest, .apiKey: .available
        }
    }

    /// A real client ID starts `clid_`. Anything else is the empty build
    /// setting, an unexpanded `$(CLAUDE_CLIENT_ID)` or a placeholder.
    private static func validClientID(_ value: String?) -> String? {
        guard let id = nonBlank(value), id.hasPrefix("clid_") else { return nil }
        return id
    }

    private static func nonBlank(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
