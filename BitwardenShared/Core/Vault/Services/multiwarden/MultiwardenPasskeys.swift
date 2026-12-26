import BitwardenKit
import BitwardenSdk
import Combine
import Foundation

// MARK: - MultiwardenPasskeys

/// Multiwarden: signing in with a passkey of an account other than the active one.
///
/// Bitwarden's SDK signs in, and asks the app for the passkeys, the user's choice and the user's
/// verification while it does. It asks from its own code, which doesn't know about
/// `MultiwardenAccountScope`, so these wrappers answer in the scope the sign-in was started in.
///
enum MultiwardenPasskeys {
    // MARK: Static Properties

    /// The item that was picked in the AutoFill list, if the user chose before the sign-in started.
    @TaskLocal static var pickedItemId: String?

    // MARK: Methods

    /// The passkeys of another account to show in the AutoFill list. Bitwarden's own list gets the
    /// active account's from the sign-in that is running.
    ///
    /// - Parameter rpID: The site.
    /// - Returns: The passkeys, or `nil` if the code doesn't act for another account.
    ///
    static func availableCredentials(rpID: String?) -> AnyPublisher<[CipherView]?, Error>? {
        guard MultiwardenAccountScope.isOtherAccount,
              let scope = MultiwardenAccountScope.current,
              let vaults = MultiwardenAccountVaults.shared else {
            return nil
        }
        guard let rpID else {
            return Just(nil).setFailureType(to: Error.self).eraseToAnyPublisher()
        }
        return Deferred {
            Future { promise in
                Task {
                    let passkeys = await MultiwardenAccountScope.run(scope) { await vaults.passkeys(rpID: rpID) }
                    promise(.success(passkeys))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    /// The passkeys the SDK may use.
    ///
    /// - Parameter store: Bitwarden's store, which reads the account in scope.
    /// - Returns: The store to give to the SDK.
    ///
    static func credentialStore(_ store: Fido2CredentialStore) -> Fido2CredentialStore {
        guard let scope = MultiwardenAccountScope.current else { return store }
        return ScopedCredentialStore(scope: scope, store: store)
    }

    /// Answers the SDK's questions to the user.
    ///
    /// - Parameter userInterface: Bitwarden's user interface.
    /// - Returns: The user interface to give to the SDK.
    ///
    static func userInterface(_ userInterface: Fido2UserInterface) -> Fido2UserInterface {
        guard let scope = MultiwardenAccountScope.current else { return userInterface }
        return ScopedUserInterface(pickedItemId: pickedItemId, scope: scope, userInterface: userInterface)
    }
}

// MARK: - ScopedCredentialStore

/// A passkey store that reads and writes one account's passkeys.
///
private final class ScopedCredentialStore: Fido2CredentialStore, @unchecked Sendable {
    // MARK: Properties

    private let scope: MultiwardenAccountScope
    private let store: Fido2CredentialStore

    // MARK: Initialization

    /// Creates the store.
    ///
    /// - Parameters:
    ///   - scope: The account.
    ///   - store: Bitwarden's store.
    ///
    init(scope: MultiwardenAccountScope, store: Fido2CredentialStore) {
        self.scope = scope
        self.store = store
    }

    // MARK: Methods

    func allCredentials() async throws -> [CipherListView] {
        try await MultiwardenAccountScope.run(scope) { try await store.allCredentials() }
    }

    func findCredentials(ids: [Data]?, ripId: String, userHandle: Data?) async throws -> [CipherView] {
        try await MultiwardenAccountScope.run(scope) {
            try await store.findCredentials(ids: ids, ripId: ripId, userHandle: userHandle)
        }
    }

    func saveCredential(cred: EncryptionContext) async throws {
        try await MultiwardenAccountScope.run(scope) { try await store.saveCredential(cred: cred) }
    }
}

// MARK: - ScopedUserInterface

/// A passkey user interface that verifies the user for one account.
///
private final class ScopedUserInterface: Fido2UserInterface, @unchecked Sendable {
    // MARK: Properties

    private let pickedItemId: String?
    private let scope: MultiwardenAccountScope
    private let userInterface: Fido2UserInterface

    // MARK: Initialization

    /// Creates the user interface.
    ///
    /// - Parameters:
    ///   - pickedItemId: The item the user already picked.
    ///   - scope: The account.
    ///   - userInterface: Bitwarden's user interface.
    ///
    init(pickedItemId: String?, scope: MultiwardenAccountScope, userInterface: Fido2UserInterface) {
        self.pickedItemId = pickedItemId
        self.scope = scope
        self.userInterface = userInterface
    }

    // MARK: Methods

    func checkUser(options: CheckUserOptions, hint: UiHint) async throws -> CheckUserResult {
        try await MultiwardenAccountScope.run(scope) {
            try await userInterface.checkUser(options: options, hint: hint)
        }
    }

    func checkUserAndPickCredentialForCreation(
        options: CheckUserOptions,
        newCredential: Fido2CredentialNewView,
    ) async throws -> CheckUserAndPickCredentialForCreationResult {
        try await MultiwardenAccountScope.run(scope) {
            try await userInterface.checkUserAndPickCredentialForCreation(
                options: options,
                newCredential: newCredential,
            )
        }
    }

    func isVerificationEnabled() -> Bool {
        userInterface.isVerificationEnabled()
    }

    func pickCredentialForAuthentication(availableCredentials: [CipherView]) async throws -> CipherViewWrapper {
        if let pickedItemId {
            guard let picked = availableCredentials.first(where: { $0.id == pickedItemId }) else {
                throw Fido2Error.invalidOperationError
            }
            return CipherViewWrapper(cipher: picked)
        }
        return try await MultiwardenAccountScope.run(scope) {
            try await userInterface.pickCredentialForAuthentication(availableCredentials: availableCredentials)
        }
    }
}
