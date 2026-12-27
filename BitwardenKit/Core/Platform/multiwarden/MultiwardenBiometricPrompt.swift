import BitwardenResources
import LocalAuthentication

// MARK: - MultiwardenBiometricPrompt

/// Multiwarden: one Face ID or Touch ID prompt that unlocks several accounts (see
/// multiwarden/README.md).
///
/// iOS asks for Face ID when an account's key is read from the keychain. Every key that is read
/// inside the same `run(_:)` prompt is covered by the first answer, so the user isn't asked once per
/// account. The answer is forgotten when this object goes away.
///
public final class MultiwardenBiometricPrompt: @unchecked Sendable {
    // MARK: Static Properties

    /// The prompt that covers the running code, or `nil` for iOS's own prompt per key.
    @TaskLocal static var current: MultiwardenBiometricPrompt?

    /// What to add to a keychain query so that the running code's prompt covers it.
    static var queryValues: [CFString: Any] {
        guard let current else { return [:] }
        return [kSecUseAuthenticationContext: current.context]
    }

    // MARK: Properties

    /// Remembers the user's answer.
    private let context = LAContext()

    // MARK: Initialization

    /// Creates a prompt. It isn't shown until a protected key is read.
    ///
    public init() {
        context.localizedReason = Localizations.useBiometricsToUnlock
    }

    // MARK: Methods

    /// Runs code whose keychain reads are covered by this prompt.
    ///
    /// - Parameters:
    ///   - isolation: The actor the code runs on: the caller's.
    ///   - operation: The code to run.
    /// - Returns: What the code returns.
    ///
    public func run<T>(
        isolation: isolated (any Actor)? = #isolation,
        _ operation: () async throws -> T,
    ) async rethrows -> T {
        try await Self.$current.withValue(self, operation: operation, isolation: isolation)
    }
}
