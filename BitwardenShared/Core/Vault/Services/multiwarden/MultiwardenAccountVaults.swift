import AuthenticationServices
import BitwardenKit
import BitwardenSdk
import Foundation

// MARK: - MultiwardenAccountVaults

/// Multiwarden: reads the vaults of the unlocked accounts other than the active one, so that
/// autofill offers every unlocked account's logins (see multiwarden/README.md).
///
/// Bitwarden keeps one SDK client per account and only ever reads the active account's vault.
/// This reads the other accounts' encrypted items from the local database and decrypts them with
/// that account's own SDK client. Nothing is sent to a server and no keys are copied between
/// accounts.
///
/// iOS runs autofill in a separate process (the AutoFill extension), where only the active
/// account starts unlocked. An account whose vault timeout is "Never" is unlocked here with its
/// never-lock key, exactly as Bitwarden unlocks the active account in the extension, so such
/// accounts always take part. Accounts with another timeout take part in the app while they are
/// unlocked, but not in the extension.
///
final class MultiwardenAccountVaults {
    // MARK: Types

    /// An unlocked account other than the active one.
    struct OtherAccount: Equatable {
        /// The account's user ID.
        let userId: String

        /// The account's email address, shown next to its items.
        let email: String

        /// Whether the account's vault timeout is "Never", so the AutoFill extension can always
        /// unlock it without asking.
        let isNeverLock: Bool
    }

    // MARK: Static Properties

    /// The instance the app and its extensions use, set up by `ServiceContainer`. It is `nil` in
    /// tests, where every Multiwarden hook keeps Bitwarden's single-account behaviour.
    nonisolated(unsafe) static var shared: MultiwardenAccountVaults?

    // MARK: Properties

    private let cipherDataStore: CipherDataStore
    private let cipherMatchingHelperFactory: CipherMatchingHelperFactory
    private let clientService: ClientService
    private let credentialIdentityFactory: CredentialIdentityFactory
    private let errorReporter: ErrorReporter
    private let keychainRepository: KeychainRepository
    private let organizationService: OrganizationService
    private let stateService: StateService
    private let vaultTimeoutService: VaultTimeoutService

    // MARK: Initialization

    /// Creates the other accounts' vault reader.
    ///
    /// - Parameters:
    ///   - cipherDataStore: The local database of every account's encrypted items.
    ///   - cipherMatchingHelperFactory: Matches items to the URI being filled.
    ///   - clientService: Bitwarden's SDK clients, one per account.
    ///   - credentialIdentityFactory: Creates the QuickType bar's credential identities.
    ///   - errorReporter: Logs errors.
    ///   - keychainRepository: Holds each never-lock account's key.
    ///   - organizationService: Each account's organizations, for their keys.
    ///   - stateService: The accounts.
    ///   - vaultTimeoutService: Which accounts are unlocked.
    ///
    init(
        cipherDataStore: CipherDataStore,
        cipherMatchingHelperFactory: CipherMatchingHelperFactory,
        clientService: ClientService,
        credentialIdentityFactory: CredentialIdentityFactory,
        errorReporter: ErrorReporter,
        keychainRepository: KeychainRepository,
        organizationService: OrganizationService,
        stateService: StateService,
        vaultTimeoutService: VaultTimeoutService,
    ) {
        self.cipherDataStore = cipherDataStore
        self.cipherMatchingHelperFactory = cipherMatchingHelperFactory
        self.clientService = clientService
        self.credentialIdentityFactory = credentialIdentityFactory
        self.errorReporter = errorReporter
        self.keychainRepository = keychainRepository
        self.organizationService = organizationService
        self.stateService = stateService
        self.vaultTimeoutService = vaultTimeoutService
    }

    // MARK: Accounts

    /// The unlocked accounts other than the active one, in the account switcher's order. Locked
    /// accounts whose vault timeout is "Never" are unlocked first.
    ///
    func otherUnlockedAccounts() async -> [OtherAccount] {
        guard let activeUserId = try? await stateService.getActiveAccountId(),
              let accounts = try? await stateService.getAccounts() else {
            return []
        }

        var unlocked = [OtherAccount]()
        for account in accounts where account.profile.userId != activeUserId {
            let userId = account.profile.userId
            let isNeverLock = await (try? vaultTimeoutService.sessionTimeoutValue(userId: userId)) == .never
            if await vaultTimeoutService.isLocked(userId: userId) {
                guard isNeverLock, await unlockWithNeverLockKey(account: account) else { continue }
            }
            unlocked.append(OtherAccount(userId: userId, email: account.profile.email, isNeverLock: isNeverLock))
        }
        return unlocked
    }

    /// Unlocks another account's vault with its never-lock key, the way Bitwarden unlocks the
    /// active account in the AutoFill extension. A vault the user locked by hand stays locked.
    ///
    /// - Parameter account: The account to unlock.
    /// - Returns: Whether the vault is now unlocked.
    ///
    private func unlockWithNeverLockKey(account: Account) async -> Bool {
        let userId = account.profile.userId
        do {
            guard try await stateService.getManuallyLockedAccount(userId: userId) == false else { return false }

            let neverLockKey = try await keychainRepository.getUserAuthKeyValue(for: .neverLock(userId: userId))
            let cryptographicState = try await stateService.getAccountCryptographicState(userId: userId)
            let upgradeToken = await stateService.getV2UpgradeToken(userId: userId)
            let crypto = try await clientService.crypto(for: userId)
            try await crypto.initializeUserCrypto(
                account: account,
                cryptographicState: cryptographicState,
                method: .decryptedKey(decryptedUserKey: neverLockKey),
                upgradeToken: upgradeToken,
            )

            let organizationKeys = try await organizationService.fetchAllOrganizations(userId: userId)
                .reduce(into: [String: String]()) { keys, organization in
                    guard let key = organization.key else { return }
                    keys[organization.id] = key
                }
            try await crypto.initializeOrgCrypto(req: InitOrgCryptoRequest(organizationKeys: organizationKeys))

            try await vaultTimeoutService.unlockVault(userId: userId, hadUserInteraction: false)
            return true
        } catch {
            errorReporter.log(error: error)
            return false
        }
    }

    // MARK: Items

    /// The logins of the other unlocked accounts that match `uri`, one section per account, named
    /// with the account's email address. Without a URI, every login is listed.
    ///
    /// - Parameter uri: The URI being filled.
    /// - Returns: The sections to show below the active account's items.
    ///
    func autofillSections(uri: String?) async -> [VaultListSection] {
        let accounts = await otherUnlockedAccounts()
        guard !accounts.isEmpty else { return [] }

        var matcher: CipherMatchingHelper?
        if let uri {
            matcher = await cipherMatchingHelperFactory.make(uri: uri)
        }

        var sections = [VaultListSection]()
        for account in accounts {
            do {
                let ciphers = try await cipherDataStore.fetchAllCiphers(userId: account.userId)
                    .filter { $0.type == .login && !$0.isHidden }
                guard !ciphers.isEmpty else { continue }

                let listViews = try await clientService.vault(for: account.userId).ciphers()
                    .decryptListWithFailures(ciphers: ciphers)
                    .successes
                let items = listViews
                    .filter { listView in
                        guard let matcher else { return true }
                        return matcher.doesCipherMatch(cipher: listView) != .none
                    }
                    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                    .compactMap { VaultListItem(cipherListView: $0) }
                guard !items.isEmpty else { continue }

                sections.append(VaultListSection(
                    id: "multiwarden-account-\(account.userId)",
                    items: items,
                    name: account.email,
                ))
            } catch {
                errorReporter.log(error: error)
            }
        }
        return sections
    }

    /// Finds and decrypts an item of another unlocked account.
    ///
    /// - Parameter id: The item's ID.
    /// - Returns: The decrypted item, or `nil` if no other unlocked account has it.
    ///
    func cipherView(id: String) async -> CipherView? {
        for account in await otherUnlockedAccounts() {
            do {
                guard let cipher = try await cipherDataStore.fetchCipher(withId: id, userId: account.userId) else {
                    continue
                }
                return try await clientService.vault(for: account.userId).ciphers().decrypt(cipher: cipher)
            } catch {
                errorReporter.log(error: error)
            }
        }
        return nil
    }

    // MARK: QuickType bar

    /// The password credential identities of the other unlocked accounts, for the QuickType bar.
    /// Only accounts with the vault timeout "Never" take part, because only those can be unlocked
    /// by the AutoFill extension when one of their suggestions is picked.
    ///
    /// - Returns: The identities to register next to the active account's.
    ///
    func passwordCredentialIdentities() async -> [ASPasswordCredentialIdentity] {
        var identities = [ASPasswordCredentialIdentity]()
        for account in await otherUnlockedAccounts() where account.isNeverLock {
            do {
                let ciphers = try await cipherDataStore.fetchAllCiphers(userId: account.userId)
                    .filter { $0.type == .login && !$0.isHidden }
                let ciphersClient = try await clientService.vault(for: account.userId).ciphers()
                for cipher in ciphers {
                    guard let cipherView = try? await ciphersClient.decrypt(cipher: cipher),
                          let identity = credentialIdentityFactory.tryCreatePasswordCredentialIdentity(
                              from: cipherView,
                          ) else {
                        continue
                    }
                    identities.append(identity)
                }
            } catch {
                errorReporter.log(error: error)
            }
        }
        return identities
    }
}
