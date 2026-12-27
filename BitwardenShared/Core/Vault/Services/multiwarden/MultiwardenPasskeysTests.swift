import BitwardenKit
import BitwardenSdk
import BitwardenSdkMocks
import TestHelpers
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - MultiwardenPasskeysTests

/// Multiwarden: tests for `MultiwardenPasskeys`.
///
@MainActor
class MultiwardenPasskeysTests: BitwardenTestCase {
    // MARK: Properties

    let scope = MultiwardenAccount.fixture(isActiveAccount: false, userId: "2").scope

    // MARK: Tests

    /// `credentialStore(_:)` answers for the account the sign-in was started for, also when the
    /// SDK asks from outside its scope.
    func test_credentialStore() async throws {
        let store = MockFido2CredentialStore()
        var userId: String?
        store.allCredentialsClosure = {
            userId = MultiwardenAccountScope.current?.userId
            return []
        }

        let scopedStore = MultiwardenAccountScope.perform(scope) { MultiwardenPasskeys.credentialStore(store) }
        _ = try await scopedStore.allCredentials()

        XCTAssertEqual(userId, "2")
    }

    /// `credentialStore(_:)` and `userInterface(_:)` are Bitwarden's own for the active account.
    func test_noScope() {
        let store = MockFido2CredentialStore()
        let userInterface = MockFido2UserInterfaceHelper()

        XCTAssertIdentical(MultiwardenPasskeys.credentialStore(store), store)
        XCTAssertIdentical(MultiwardenPasskeys.userInterface(userInterface), userInterface)
    }

    /// `userInterface(_:)` signs in with the passkey that was picked in the AutoFill list.
    func test_userInterface_picked() async throws {
        let userInterface = MultiwardenPasskeys.$pickedItemId.withValue("2") {
            MultiwardenAccountScope.perform(scope) {
                MultiwardenPasskeys.userInterface(MockFido2UserInterfaceHelper())
            }
        }

        let picked = try await userInterface.pickCredentialForAuthentication(
            availableCredentials: [.fixture(id: "1"), .fixture(id: "2")],
        )

        XCTAssertEqual(picked.cipher.id, "2")
    }

    /// `userInterface(_:)` doesn't sign in with another passkey than the picked one.
    func test_userInterface_pickedMissing() async throws {
        let userInterface = MultiwardenPasskeys.$pickedItemId.withValue("2") {
            MultiwardenAccountScope.perform(scope) {
                MultiwardenPasskeys.userInterface(MockFido2UserInterfaceHelper())
            }
        }

        await assertAsyncThrows(error: Fido2Error.invalidOperationError) {
            _ = try await userInterface.pickCredentialForAuthentication(availableCredentials: [.fixture(id: "1")])
        }
    }
}
