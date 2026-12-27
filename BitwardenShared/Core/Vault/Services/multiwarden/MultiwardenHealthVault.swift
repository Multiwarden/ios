import BitwardenKit
import BitwardenSdk

// MARK: - MultiwardenHealthVault

/// Multiwarden: reads the logins that Settings → Health looks at, and merges duplicates.
/// Everything is decrypted and compared on this device.
///
@MainActor
struct MultiwardenHealthVault {
    // MARK: Types

    /// Why a merge stops.
    enum MergeError: Error {
        /// A copy was changed elsewhere since the page compared it.
        case itemChanged

        /// The server's copies can't be read.
        case notAvailable
    }

    // MARK: Properties

    /// The unlocked accounts.
    let combinedVault: MultiwardenCombinedVault

    /// Reads an item of the account in scope from the server.
    let fetchItem: @MainActor (String) async throws -> CipherView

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

    /// Carries out merges, until one fails. The copies are read from the server first: another device
    /// may have changed one since the last sync, and then what the plan is based on is no longer true.
    ///
    /// - Parameters:
    ///   - plans: The merges.
    ///   - onRemove: Called for each copy that moved to the trash.
    ///
    func merge(_ plans: [MultiwardenMergePlan], onRemove: () -> Void) async throws {
        for plan in plans {
            try await MultiwardenAccountScope.run(plan.keep.account.scope) {
                let keep = try await fetchUnchanged(plan.keep)
                var remove = [MultiwardenOwnedLogin]()
                for login in plan.remove {
                    let copy = try await fetchUnchanged(login)
                    remove.append(copy)
                }

                // Before any copy is removed, so that nothing is lost when it fails.
                let merged = MultiwardenMergePlan(keep: keep, remove: remove).merged
                if merged != keep.cipher {
                    try await vaultRepository.updateCipher(merged)
                }
                for login in remove {
                    try await vaultRepository.softDeleteCipher(login.cipher)
                    onRemove()
                }
            }
        }
    }

    // MARK: Private Methods

    /// A copy as the server has it, if it still is what the page compared.
    ///
    private func fetchUnchanged(_ login: MultiwardenOwnedLogin) async throws -> MultiwardenOwnedLogin {
        guard let id = login.cipher.id else { throw MergeError.itemChanged }
        let cipher = try await fetchItem(id)
        guard cipher.multiwardenHasSameContent(as: login.cipher),
              cipher.deletedDate == nil,
              cipher.organizationId == login.cipher.organizationId,
              cipher.edit == login.cipher.edit,
              Set((cipher.attachments ?? []).map(\.id)) == Set((login.cipher.attachments ?? []).map(\.id)) else {
            throw MergeError.itemChanged
        }
        return MultiwardenOwnedLogin(account: login.account, cipher: cipher)
    }
}
