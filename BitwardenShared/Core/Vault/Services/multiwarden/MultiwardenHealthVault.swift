import BitwardenKit
import BitwardenSdk

// MARK: - MultiwardenHealthVault

/// Multiwarden: reads the logins that Settings → Health looks at, and merges duplicates.
/// Everything is decrypted and compared on this device.
///
@MainActor
struct MultiwardenHealthVault {
    // MARK: Properties

    /// The unlocked accounts.
    let combinedVault: MultiwardenCombinedVault

    /// Changes the items of the account in scope.
    let vaultRepository: VaultRepository

    // MARK: Methods

    /// The logins of the accounts, without those in the trash.
    ///
    /// - Parameter accounts: The accounts, which are unlocked.
    ///
    func logins(of accounts: [MultiwardenAccount]) async -> [MultiwardenOwnedLogin] {
        var logins = [MultiwardenOwnedLogin]()
        for account in accounts {
            let ciphers = await combinedVault.accountVaults.decryptedLogins(
                includesArchived: true,
                userId: account.scope.userId,
            )
            logins += ciphers.map { MultiwardenOwnedLogin(account: account, cipher: $0) }
        }
        return logins
    }

    /// Carries out merges, until one fails.
    ///
    /// - Parameters:
    ///   - plans: The merges.
    ///   - onRemove: Called for each copy that moved to the trash.
    ///
    func merge(_ plans: [MultiwardenMergePlan], onRemove: () -> Void) async throws {
        for plan in plans {
            try await MultiwardenAccountScope.run(plan.keep.account.scope) {
                // Before any copy is removed, so that no website is lost when it fails.
                if let login = plan.keep.cipher.login, plan.uris != login.uris ?? [] {
                    try await vaultRepository.updateCipher(
                        plan.keep.cipher.update(login: login.multiwardenUpdate(uris: plan.uris)),
                    )
                }
                for login in plan.remove {
                    try await vaultRepository.softDeleteCipher(login.cipher)
                    onRemove()
                }
            }
        }
    }
}

// MARK: - LoginView

private extension BitwardenSdk.LoginView {
    /// Returns a copy with other websites.
    ///
    func multiwardenUpdate(uris: [LoginUriView]) -> BitwardenSdk.LoginView {
        BitwardenSdk.LoginView(
            username: username,
            password: password,
            passwordRevisionDate: passwordRevisionDate,
            uris: uris,
            totp: totp,
            autofillOnPageLoad: autofillOnPageLoad,
            fido2Credentials: fido2Credentials,
        )
    }
}
