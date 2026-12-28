import AuthenticationServices
import BitwardenKit
import BitwardenSdk
import Combine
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
/// iOS runs autofill in a separate process (the AutoFill extension), where every account starts
/// locked. An account whose vault timeout is "Never" is unlocked here with its never-lock key,
/// exactly as Bitwarden unlocks the active account in the extension. An account that is unlocked
/// with Face ID or Touch ID is unlocked by the prompt that unlocks the active account, or by its own
/// prompt when one of its QuickType suggestions is picked. An account with neither doesn't take
/// part in the extension.
///
final class MultiwardenAccountVaults {
    // MARK: Types

    /// An unlocked account other than the active one.
    struct OtherAccount: Equatable {
        /// The account's user ID.
        let userId: String

        /// The account's email address, shown next to its items.
        let email: String
    }

    // MARK: Static Properties

    /// The instance the app and its extensions use, set up by `ServiceContainer`. It is `nil` in
    /// tests, where every Multiwarden hook keeps Bitwarden's single-account behaviour.
    nonisolated(unsafe) static var shared: MultiwardenAccountVaults?

    // MARK: Properties

    /// The passkey sign-in the AutoFill list was opened for.
    var passkeyRequest: PasskeyCredentialRequestParameters?

    private let biometricsRepository: BiometricsRepository
    private let cipherDataStore: CipherDataStore
    private let clientService: ClientService
    private let credentialIdentityFactory: CredentialIdentityFactory
    private let errorReporter: ErrorReporter
    private let fido2CredentialStore: Fido2CredentialStore
    private let isInExtension: Bool
    private let keychainRepository: KeychainRepository
    private let organizationService: OrganizationService
    private let settings: MultiwardenSettings
    private let stateService: StateService
    private let vaultTimeoutService: VaultTimeoutService

    /// Keeps the QuickType bar up to date while other accounts are unlocked and logged out.
    private var identityUpdateTask: Task<Void, Never>?

    /// Keeps the QuickType bar up to date while other accounts' items change.
    private var itemChangeTask: Task<Void, Never>?

    // MARK: Initialization

    /// Creates the other accounts' vault reader.
    ///
    /// - Parameters:
    ///   - biometricsRepository: Which accounts are unlocked with Face ID or Touch ID.
    ///   - cipherDataStore: The local database of every account's encrypted items.
    ///   - clientService: Bitwarden's SDK clients, one per account.
    ///   - credentialIdentityFactory: Creates the QuickType bar's credential identities.
    ///   - errorReporter: Logs errors.
    ///   - fido2CredentialStore: The passkeys of the account in scope.
    ///   - isInExtension: Whether this runs in one of the app's extensions.
    ///   - keychainRepository: Holds each never-lock account's key.
    ///   - organizationService: Each account's organizations, for their keys.
    ///   - settings: Which accounts are left out of AutoFill, and the user's own names for them.
    ///   - stateService: The accounts.
    ///   - vaultTimeoutService: Which accounts are unlocked.
    ///
    init(
        biometricsRepository: BiometricsRepository,
        cipherDataStore: CipherDataStore,
        clientService: ClientService,
        credentialIdentityFactory: CredentialIdentityFactory,
        errorReporter: ErrorReporter,
        fido2CredentialStore: Fido2CredentialStore,
        isInExtension: Bool,
        keychainRepository: KeychainRepository,
        organizationService: OrganizationService,
        settings: MultiwardenSettings = .shared,
        stateService: StateService,
        vaultTimeoutService: VaultTimeoutService,
    ) {
        self.biometricsRepository = biometricsRepository
        self.cipherDataStore = cipherDataStore
        self.clientService = clientService
        self.credentialIdentityFactory = credentialIdentityFactory
        self.errorReporter = errorReporter
        self.fido2CredentialStore = fido2CredentialStore
        self.isInExtension = isInExtension
        self.keychainRepository = keychainRepository
        self.organizationService = organizationService
        self.settings = settings
        self.stateService = stateService
        self.vaultTimeoutService = vaultTimeoutService
    }

    deinit {
        identityUpdateTask?.cancel()
        itemChangeTask?.cancel()
    }

    // MARK: Accounts

    /// The unlocked accounts other than the active one, in the account switcher's order. Locked
    /// accounts whose vault timeout is "Never" are unlocked first.
    ///
    func otherUnlockedAccounts() async -> [OtherAccount] {
        var unlocked = [OtherAccount]()
        for account in await otherAccounts() {
            let userId = account.profile.userId
            if await vaultTimeoutService.isLocked(userId: userId) {
                guard await isNeverLock(userId: userId),
                      await unlockWithNeverLockKey(account: account) else { continue }
            }
            unlocked.append(OtherAccount(userId: userId, email: account.profile.email))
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
            try await clientService.multiwardenInitializeUserCrypto(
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
            try await clientService.crypto(for: userId).initializeOrgCrypto(
                req: InitOrgCryptoRequest(organizationKeys: organizationKeys),
            )

            try await vaultTimeoutService.unlockVault(userId: userId, hadUserInteraction: false)
            return true
        } catch {
            errorReporter.log(error: error)
            return false
        }
    }

    /// Acts for an account other than the active one.
    ///
    private func scope(of account: Account) -> MultiwardenAccountScope {
        MultiwardenAccount(account: account, isActiveAccount: false, settings: settings).scope
    }

    /// Whether an account's vault timeout is "Never".
    ///
    private func isNeverLock(userId: String) async -> Bool {
        await (try? vaultTimeoutService.sessionTimeoutValue(userId: userId)) == .never
    }

    /// Whether an account is unlocked with Face ID or Touch ID.
    ///
    private func usesBiometrics(userId: String) async -> Bool {
        await (try? biometricsRepository.getBiometricUnlockStatus(userId: userId))?.isEnabled == true
    }

    /// The accounts other than the active one, unlocked or not.
    ///
    private func otherAccounts() async -> [Account] {
        guard let activeUserId = try? await stateService.getActiveAccountId(),
              let accounts = try? await stateService.getAccounts() else {
            return []
        }
        return accounts.filter { $0.profile.userId != activeUserId }
    }

    // MARK: Unlocking

    /// Unlocks the active account with Face ID or Touch ID. In the AutoFill extension, the other
    /// accounts that are unlocked that way are unlocked too, without asking again.
    ///
    /// - Parameters:
    ///   - isolation: The actor the code runs on: the caller's.
    ///   - unlock: Unlocks the account in scope with Bitwarden's code.
    ///
    static func unlockTogether(
        isolation: isolated (any Actor)? = #isolation,
        _ unlock: () async throws -> Void,
    ) async throws {
        guard let shared, shared.isInExtension, MultiwardenAccountScope.current == nil else {
            return try await unlock()
        }

        let prompt = MultiwardenBiometricPrompt()
        try await prompt.run { try await unlock() }

        for scope in await shared.accountsToUnlockWithBiometrics() {
            do {
                try await MultiwardenAccountScope.run(scope) {
                    try await prompt.run { try await unlock() }
                }
            } catch {
                shared.errorReporter.log(error: error)
            }
        }
    }

    /// The other accounts that the active account's Face ID prompt also unlocks: not one that the
    /// user locked by hand, or whose timeout has passed and logs it out.
    ///
    func accountsToUnlockWithBiometrics() async -> [MultiwardenAccountScope] {
        var scopes = [MultiwardenAccountScope]()
        for account in await otherAccounts() {
            let userId = account.profile.userId
            guard await vaultTimeoutService.isLocked(userId: userId),
                  await usesBiometrics(userId: userId),
                  await (try? stateService.getManuallyLockedAccount(userId: userId)) != true,
                  await (try? stateService.isAuthenticated(userId: userId)) == true else {
                continue
            }
            if await (try? vaultTimeoutService.sessionTimeoutAction(userId: userId)) == .logout,
               await (try? vaultTimeoutService.hasPassedSessionTimeout(userId: userId)) != false {
                continue
            }
            scopes.append(scope(of: account))
        }
        return scopes
    }

    /// Unlocks the account in scope if it still is locked, when the user picked one of its items.
    ///
    /// - Parameter authRepository: Unlocks the account in scope.
    ///
    func unlockOwner(with authRepository: AuthRepository) async throws {
        guard let userId = MultiwardenAccountScope.current?.userId,
              await vaultTimeoutService.isLocked(userId: userId) else {
            return
        }
        if await isNeverLock(userId: userId) {
            try await authRepository.unlockVaultWithNeverlockKey()
        } else {
            try await authRepository.unlockVaultWithBiometrics()
        }
    }

    // MARK: Items

    /// The other account that an item belongs to.
    ///
    /// - Parameter id: The item's ID.
    /// - Returns: Acts for that account, or `nil` if the item is the active account's, nobody's, or
    ///     the code already acts for an account.
    ///
    func owner(ofItem id: String) async -> MultiwardenAccountScope? {
        guard MultiwardenAccountScope.current == nil,
              let activeUserId = try? await stateService.getActiveAccountId(),
              await !hasItem(id: id, userId: activeUserId) else {
            return nil
        }
        for account in await otherAccounts() {
            guard await hasItem(id: id, userId: account.profile.userId) else { continue }
            return scope(of: account)
        }
        return nil
    }

    /// Whether an account has an item.
    ///
    private func hasItem(id: String, userId: String) async -> Bool {
        do {
            return try await cipherDataStore.fetchCipher(withId: id, userId: userId) != nil
        } catch {
            errorReporter.log(error: error)
            return false
        }
    }

    /// The passkeys of the account in scope that the sign-in the AutoFill list was opened for
    /// accepts.
    ///
    /// - Parameter rpID: The site.
    ///
    func passkeys(rpID: String) async -> [CipherView] {
        do {
            let allowed = passkeyRequest?.allowedCredentials ?? []
            return try await fido2CredentialStore.findCredentials(
                ids: allowed.isEmpty ? nil : allowed,
                ripId: rpID,
                userHandle: nil,
            )
        } catch {
            errorReporter.log(error: error)
            return []
        }
    }
}

// MARK: - QuickType bar

extension MultiwardenAccountVaults {
    /// Whether AutoFill suggests the items of the account the code acts for.
    ///
    /// - Parameter stateService: The accounts.
    ///
    static func isSuggested(stateService: StateService) async -> Bool {
        guard let shared else { return true }
        if let scope = MultiwardenAccountScope.current {
            return shared.settings.isSuggested(userId: scope.userId)
        }
        let userId = try? await stateService.getActiveAccountId()
        return shared.settings.isSuggested(userId: userId)
    }

    /// Whether the QuickType bar has the items of the account the code acts for: the user didn't
    /// leave it out, and the AutoFill extension can unlock it.
    ///
    /// - Parameter stateService: The accounts.
    ///
    static func takesPartInQuickType(stateService: StateService) async -> Bool {
        guard await isSuggested(stateService: stateService) else { return false }
        guard let shared, MultiwardenAccountScope.isOtherAccount,
              let userId = MultiwardenAccountScope.current?.userId else {
            return true
        }
        if await shared.isNeverLock(userId: userId) { return true }
        return await shared.usesBiometrics(userId: userId)
    }

    /// Acts for each account other than the active one, unlocked or not.
    ///
    func otherAccountScopes() async -> [MultiwardenAccountScope] {
        await otherAccounts().map(scope(of:))
    }

    /// Updates the QuickType bar whenever another account is unlocked or logged out, or its items
    /// change, while the active account is unlocked. Bitwarden itself updates it for the active
    /// account.
    ///
    /// - Parameters:
    ///   - lockStatusPublisher: Which accounts are locked, for every account.
    ///   - itemChangeDelay: How long to wait for more changes, in seconds.
    ///   - update: Registers every account's items again.
    ///
    func updateIdentities(
        on lockStatusPublisher: AnyPublisher<[String: Bool], Never>,
        itemChangeDelay: Double = 2,
        update: @escaping () async -> Void,
    ) {
        updateIdentitiesOnItemChanges(on: lockStatusPublisher, delay: itemChangeDelay, update: update)
        identityUpdateTask?.cancel()
        identityUpdateTask = Task { [stateService] in
            var previous = [String: Bool]()
            for await status in lockStatusPublisher.values {
                let before = previous
                previous = status
                guard let activeUserId = try? await stateService.getActiveAccountId(),
                      before[activeUserId] == false, status[activeUserId] == false else {
                    continue
                }
                let isUnlocked = status.contains { !$0.value && before[$0.key] != false }
                let isLoggedOut = before.keys.contains { status[$0] == nil }
                if isUnlocked || isLoggedOut {
                    await update()
                }
            }
        }
    }

    /// Updates the QuickType bar whenever an item of another unlocked account changes.
    ///
    private func updateIdentitiesOnItemChanges(
        on lockStatusPublisher: AnyPublisher<[String: Bool], Never>,
        delay: Double,
        update: @escaping () async -> Void,
    ) {
        let changedUserIds = lockStatusPublisher
            .map { $0.keys.sorted() }
            .removeDuplicates()
            .map { [cipherDataStore] userIds in
                Publishers.MergeMany(userIds.map { userId in
                    cipherDataStore.cipherPublisher(userId: userId)
                        .dropFirst() // What the account has now.
                        .map { _ in userId }
                        .catch { _ in Empty<String, Never>() }
                        .debounce(for: .seconds(delay), scheduler: DispatchQueue.main)
                })
            }
            .switchToLatest()
            .buffer(size: 10, prefetch: .byRequest, whenFull: .dropOldest)
            .eraseToAnyPublisher()

        itemChangeTask?.cancel()
        itemChangeTask = Task { [stateService, vaultTimeoutService] in
            for await userId in changedUserIds.values {
                guard let activeUserId = try? await stateService.getActiveAccountId(),
                      userId != activeUserId,
                      await !vaultTimeoutService.isLocked(userId: activeUserId),
                      await !vaultTimeoutService.isLocked(userId: userId) else {
                    continue
                }
                await update()
            }
        }
    }

    /// The credential identities for the QuickType bar while the active account is locked: the other
    /// accounts', and those that are registered for the active account already.
    ///
    /// - Parameters:
    ///   - registered: The identities that are registered now.
    ///   - passkeys: Lists the passkeys of the account in scope.
    /// - Returns: The identities to register.
    ///
    @available(iOS 17.0, *)
    func credentialIdentitiesWhileLocked(
        registered: () async -> [ASCredentialIdentity] = MultiwardenAccountVaults.registeredIdentities,
        passkeys: () async throws -> [Fido2CredentialAutofillView],
    ) async -> [ASCredentialIdentity] {
        var identities = [ASCredentialIdentity]()
        if let userId = try? await stateService.getActiveAccountId(), settings.isSuggested(userId: userId) {
            let itemIds = await Set(logins(userId: userId).compactMap(\.id))
            identities = await registered().filter { $0.recordIdentifier.map(itemIds.contains) == true }
        }
        let others = await credentialIdentities(
            excluding: Set(identities.compactMap(\.recordIdentifier)),
            registered: registered,
            passkeys: passkeys,
        )
        return identities + others
    }

    /// The other accounts' credential identities for the QuickType bar: logins, passkeys and
    /// verification codes. Only accounts that the AutoFill extension can unlock take part, and not
    /// those the user left out. A locked account keeps the ones it has, as Bitwarden's active account
    /// does.
    ///
    /// - Parameters:
    ///   - activeItemIds: The active account's items, which are registered already.
    ///   - registered: The identities that are registered now.
    ///   - passkeys: Lists the passkeys of the account in scope.
    /// - Returns: The identities to register next to the active account's.
    ///
    @available(iOS 17.0, *)
    func credentialIdentities(
        excluding activeItemIds: Set<String>,
        registered: () async -> [ASCredentialIdentity] = MultiwardenAccountVaults.registeredIdentities,
        passkeys: () async throws -> [Fido2CredentialAutofillView],
    ) async -> [ASCredentialIdentity] {
        var identities = [ASCredentialIdentity]()
        var seenItemIds = activeItemIds
        for account in await otherAccounts() {
            guard await takesPartInQuickType(account) else { continue }
            let scope = scope(of: account)
            var accountIdentities = [ASCredentialIdentity]()
            if await vaultTimeoutService.isLocked(userId: scope.userId) {
                let itemIds = await Set(logins(userId: scope.userId).compactMap(\.id))
                let registeredIdentities = await registered()
                accountIdentities = registeredIdentities.filter { identity in
                    identity.recordIdentifier.map(itemIds.contains) == true
                }
            } else {
                await MultiwardenAccountScope.run(scope) {
                    let hasPremium = await stateService.doesActiveAccountHavePremium()
                    for login in await decryptedLogins(userId: scope.userId) {
                        let loginIdentities = await credentialIdentityFactory.createCredentialIdentities(
                            from: login,
                            accountHasPremium: hasPremium,
                        )
                        accountIdentities.append(contentsOf: loginIdentities)
                    }
                    do {
                        let passkeyIdentities = try await passkeys().compactMap { $0.toFido2CredentialIdentity() }
                        accountIdentities.append(contentsOf: passkeyIdentities)
                    } catch {
                        errorReporter.log(error: error)
                    }
                }
            }
            accountIdentities.removeAll { $0.recordIdentifier.map(seenItemIds.contains) == true }
            seenItemIds.formUnion(accountIdentities.compactMap(\.recordIdentifier))
            identities.append(contentsOf: accountIdentities)
        }
        return identities
    }

    /// The password credential identities of the other unlocked accounts, for iOS versions before
    /// passkeys.
    ///
    /// - Parameter activeItemIds: The active account's items, which are registered already.
    /// - Returns: The identities to register next to the active account's.
    ///
    func passwordCredentialIdentities(excluding activeItemIds: Set<String>) async -> [ASPasswordCredentialIdentity] {
        var identities = [ASPasswordCredentialIdentity]()
        for account in await otherAccounts() {
            guard await takesPartInQuickType(account) else { continue }
            let userId = account.profile.userId
            guard await !vaultTimeoutService.isLocked(userId: userId) else { continue }
            for login in await decryptedLogins(userId: userId) {
                guard let id = login.id, !activeItemIds.contains(id),
                      let identity = credentialIdentityFactory.tryCreatePasswordCredentialIdentity(from: login) else {
                    continue
                }
                identities.append(identity)
            }
        }
        return identities
    }

    /// Tells when the items of accounts change, and once at the start.
    ///
    /// - Parameter userIds: The accounts.
    ///
    func itemChanges(userIds: [String]) -> AnyPublisher<Void, Never> {
        Publishers.MergeMany(userIds.map { userId in
            cipherDataStore.cipherPublisher(userId: userId)
                .map { _ in () }
                .replaceError(with: ())
        })
        .prepend(())
        .eraseToAnyPublisher()
    }

    /// An unlocked account's logins, without those that can't be decrypted or are in the trash.
    ///
    /// - Parameters:
    ///   - includesArchived: Whether archived logins are included.
    ///   - userId: The account's user ID.
    ///
    func decryptedLogins(includesArchived: Bool = false, userId: String) async -> [CipherView] {
        guard let ciphersClient = try? await clientService.vault(for: userId).ciphers() else { return [] }
        var ciphers = [CipherView]()
        for login in await logins(includesArchived: includesArchived, userId: userId) {
            guard let cipher = try? await ciphersClient.decrypt(cipher: login) else { continue }
            ciphers.append(cipher)
        }
        return ciphers
    }

    // MARK: Private Methods

    /// Whether an account takes part in the QuickType bar: the user didn't leave it out, and the
    /// AutoFill extension can unlock it.
    ///
    private func takesPartInQuickType(_ account: Account) async -> Bool {
        guard settings.isSuggested(userId: account.profile.userId) else { return false }
        return await canBeUnlockedInExtension(account)
    }

    /// Whether the AutoFill extension can unlock an account. An account with the vault timeout
    /// "Never" is unlocked here if it wasn't yet.
    ///
    private func canBeUnlockedInExtension(_ account: Account) async -> Bool {
        let userId = account.profile.userId
        guard await isNeverLock(userId: userId) else { return await usesBiometrics(userId: userId) }
        if await vaultTimeoutService.isLocked(userId: userId) {
            _ = await unlockWithNeverLockKey(account: account)
        }
        return true
    }

    /// An account's encrypted logins that are not in the trash.
    ///
    private func logins(includesArchived: Bool = false, userId: String) async -> [Cipher] {
        do {
            return try await cipherDataStore.fetchAllCiphers(userId: userId)
                .filter { cipher in
                    cipher.type == .login
                        && cipher.deletedDate == nil
                        && (includesArchived || cipher.archivedDate == nil)
                }
        } catch {
            errorReporter.log(error: error)
            return []
        }
    }

    /// The identities that the QuickType bar has now, if this iOS version tells.
    ///
    @available(iOS 17.0, *)
    private static func registeredIdentities() async -> [ASCredentialIdentity] {
        guard #available(iOS 17.4, *) else { return [] }
        return await ASCredentialIdentityStore.shared.credentialIdentities(
            forService: nil,
            credentialIdentityTypes: [],
        )
    }
}
