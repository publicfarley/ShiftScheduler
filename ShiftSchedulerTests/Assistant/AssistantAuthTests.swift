import Testing
import Foundation
import ClaudeForFoundationModels
@testable import ShiftScheduler

@Suite("Assistant credentials")
struct AssistantAuthTests {
    private static let clientID = "clid_test123"
    private static let key = "sk-ant-test"

    private static func environment(
        clientID: String? = nil,
        apiKey: String? = nil,
        isSimulator: Bool = false,
        isDebug: Bool = false,
        attestationSupported: Bool = true
    ) -> AssistantEnvironment {
        AssistantEnvironment(
            clientID: clientID,
            apiKey: apiKey,
            isSimulator: isSimulator,
            isDebug: isDebug,
            attestationSupported: attestationSupported
        )
    }

    // MARK: - Choosing a credential

    @Test("A device with a client ID uses App Attest")
    func deviceUsesAppAttest() {
        let env = Self.environment(clientID: Self.clientID)
        #expect(AssistantAuth.resolve(env) == .appAttest(clientID: Self.clientID))
    }

    @Test("App Attest wins over an API key on a device, even in Debug")
    func appAttestBeatsKeyOnDevice() {
        let env = Self.environment(clientID: Self.clientID, apiKey: Self.key, isDebug: true)
        #expect(AssistantAuth.resolve(env) == .appAttest(clientID: Self.clientID))
    }

    @Test("A Debug Simulator build uses the API key from the environment")
    func simulatorUsesKey() {
        let env = Self.environment(clientID: Self.clientID, apiKey: Self.key, isSimulator: true, isDebug: true)
        #expect(AssistantAuth.resolve(env) == .apiKey(Self.key))
    }

    @Test("A Debug device build with no client ID falls back to the API key")
    func debugDeviceWithoutClientIDUsesKey() {
        let env = Self.environment(apiKey: Self.key, isDebug: true)
        #expect(AssistantAuth.resolve(env) == .apiKey(Self.key))
    }

    @Test("A Release build never uses an API key")
    func releaseIgnoresKey() {
        #expect(AssistantAuth.resolve(Self.environment(apiKey: Self.key)) == nil)
        #expect(AssistantAuth.resolve(Self.environment(apiKey: Self.key, isSimulator: true)) == nil)
    }

    @Test("A Simulator with no API key has no credential")
    func simulatorWithoutKey() {
        let env = Self.environment(clientID: Self.clientID, isSimulator: true, isDebug: true)
        #expect(AssistantAuth.resolve(env) == nil)
    }

    @Test(
        "A blank, placeholder or unexpanded client ID counts as missing",
        arguments: ["", "  ", "$(CLAUDE_CLIENT_ID)", "REPLACE_ME"]
    )
    func placeholderClientID(_ value: String) {
        #expect(AssistantAuth.resolve(Self.environment(clientID: value)) == nil)
    }

    @Test("A blank API key counts as missing")
    func blankKey() {
        let env = Self.environment(apiKey: "  ", isSimulator: true, isDebug: true)
        #expect(AssistantAuth.resolve(env) == nil)
    }

    // MARK: - Availability

    @Test("Available when a credential resolves and the device can attest")
    func available() {
        #expect(AssistantAuth.availability(Self.environment(clientID: Self.clientID)) == .available)
    }

    @Test("Not set up when no credential resolves")
    func notConfigured() {
        #expect(AssistantAuth.availability(Self.environment()) == .notConfigured)
    }

    @Test("Unsupported when App Attest is needed but the device can't do it")
    func attestationUnsupported() {
        let env = Self.environment(clientID: Self.clientID, attestationSupported: false)
        #expect(AssistantAuth.availability(env) == .attestationUnsupported)
    }

    @Test("An API key doesn't need App Attest support")
    func keyIgnoresAttestationSupport() {
        let env = Self.environment(apiKey: Self.key, isSimulator: true, isDebug: true, attestationSupported: false)
        #expect(AssistantAuth.availability(env) == .available)
    }

    // MARK: - Errors

    @Test("Claude credential errors map to what the user can understand")
    func claudeErrors() {
        #expect(AssistantService.map(ClaudeError.missingCredential) == .unavailable(.notConfigured))
        #expect(AssistantService.map(ClaudeError.attestationUnsupported) == .unavailable(.attestationUnsupported))
        #expect(AssistantService.map(ClaudeError.attestationFailed) == .attestationFailed)
    }

    @Test(
        "Lost connections read as offline",
        arguments: [URLError.Code.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed]
    )
    func offline(_ code: URLError.Code) {
        #expect(AssistantService.map(URLError(code)) == .offline)
    }

    @Test(
        "Raw API errors, such as running out of credit, show a friendly message",
        arguments: [
            "invalid_request_error: Your credit balance is too low to access the Anthropic API. (request_id: req_1)",
            "invalid_request_error: You have reached your specified workspace API usage limits.",
            "permission_error: Your API key does not have permission to use the specified resource.",
            "api_error: Internal server error",
            "not_found_error: model not found"
        ]
    )
    func apiErrorsAreFriendly(_ description: String) {
        let mapped = AssistantService.map(DescribedError(description: description))
        #expect(mapped == .serviceUnavailable(description))
        #expect(mapped.message == "The assistant is temporarily unavailable. Try again later.")
        #expect(!mapped.message.contains("credit"))
    }

    @Test("Errors that aren't from the API keep their description")
    func nonAPIErrorsPassThrough() {
        let mapped = AssistantService.map(DescribedError(description: "The disk is full"))
        #expect(mapped == .other("The disk is full"))
    }
}

private struct DescribedError: LocalizedError {
    let description: String
    var errorDescription: String? { description }
}
