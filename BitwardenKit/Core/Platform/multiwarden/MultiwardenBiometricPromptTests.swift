import LocalAuthentication
import Testing

@testable import BitwardenKit

// MARK: - MultiwardenBiometricPromptTests

/// Multiwarden: tests for `MultiwardenBiometricPrompt`.
///
struct MultiwardenBiometricPromptTests {
    /// `queryValues` leaves iOS's own prompt alone outside `run(_:)`.
    @Test
    func queryValues_outside() {
        #expect(MultiwardenBiometricPrompt.queryValues.isEmpty)
    }

    /// `queryValues` gives every read inside `run(_:)` the same answer, also in a second run.
    @Test
    func queryValues_shared() async throws {
        let subject = MultiwardenBiometricPrompt()

        let first = await subject.run {
            MultiwardenBiometricPrompt.queryValues[kSecUseAuthenticationContext] as? LAContext
        }
        let second = await subject.run {
            MultiwardenBiometricPrompt.queryValues[kSecUseAuthenticationContext] as? LAContext
        }

        #expect(try #require(first) === second)
    }
}
