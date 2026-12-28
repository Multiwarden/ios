import AuthenticationServices
import BitwardenKit
import BitwardenKitMocks
import BitwardenSdk
import BitwardenSdkMocks
import Combine
import TestHelpers
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - MultiwardenAccountVaultsTests

/// Multiwarden: tests for `MultiwardenAccountVaults`, with the active account "1"
/// (active@example.com) and another account "2" (other@example.com).
///
@MainActor
class MultiwardenAccountVaultsTests: BitwardenTestCase {
    // MARK: Properties

    var authRepository: MockAuthRepository!
    var biometricsRepository: MockBiometricsRepository!
    var cipherDataStore: AccountCipherDataStore!
    var clientService: MockClientService!
    var credentialIdentityFactory: MockCredentialIdentityFactory!
    var errorReporter: MockErrorReporter!
    var fido2CredentialStore: MockFido2CredentialStore!
    var keychainRepository: MockKeychainRepository!
    var organizationService: MockOrganizationService!
    var settings: MultiwardenSettings!
    var stateService: MockStateService!
    var subject: MultiwardenAccountVaults!
    var vaultTimeoutService: MockVaultTimeoutService!

    let activeAccount = Account.fixture(profile: .fixture(email: "active@example.com", userId: "1"))
    let otherAccount = Account.fixture(profile: .fixture(email: "other@example.com", userId: "2"))

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()

        authRepository = MockAuthRepository()
        biometricsRepository = MockBiometricsRepository()
        biometricsRepository.getBiometricUnlockStatusReturnValue = .available(.faceID, enabled: true)
        cipherDataStore = AccountCipherDataStore()
        clientService = MockClientService()
        credentialIdentityFactory = MockCredentialIdentityFactory()
        errorReporter = MockErrorReporter()
        fido2CredentialStore = MockFido2CredentialStore()
        keychainRepository = MockKeychainRepository()
        organizationService = MockOrganizationService()
        settings = .fixture()
        stateService = MockStateService()
        vaultTimeoutService = MockVaultTimeoutService()

        stateService.activeAccount = activeAccount
        stateService.accounts = [activeAccount, otherAccount]
        stateService.isAuthenticated = ["1": true, "2": true]

        subject = MultiwardenAccountVaults(
            biometricsRepository: biometricsRepository,
            cipherDataStore: cipherDataStore,
            clientService: clientService,
            credentialIdentityFactory: credentialIdentityFactory,
            errorReporter: errorReporter,
            fido2CredentialStore: fido2CredentialStore,
            isInExtension: true,
            keychainRepository: keychainRepository,
            organizationService: organizationService,
            settings: settings,
            stateService: stateService,
            vaultTimeoutService: vaultTimeoutService,
        )
    }

    override func tearDown() async throws {
        try await super.tearDown()

        MultiwardenAccountVaults.shared = nil
        authRepository = nil
        biometricsRepository = nil
        cipherDataStore = nil
        clientService = nil
        credentialIdentityFactory = nil
        errorReporter = nil
        fido2CredentialStore = nil
        keychainRepository = nil
        organizationService = nil
        settings = nil
        stateService = nil
        subject = nil
        vaultTimeoutService = nil
    }

    // MARK: Tests

    /// `otherUnlockedAccounts()` lists the unlocked accounts other than the active one.
    func test_otherUnlockedAccounts() async {
        vaultTimeoutService.isClientLocked["2"] = false

        let accounts = await subject.otherUnlockedAccounts()

        XCTAssertEqual(accounts.map(\.userId), ["2"])
        XCTAssertEqual(accounts.map(\.email), ["other@example.com"])
    }

    /// `otherUnlockedAccounts()` leaves out a locked account whose vault timeout is not "Never".
    func test_otherUnlockedAccounts_locked() async {
        vaultTimeoutService.isClientLocked["2"] = true
        vaultTimeoutService.vaultTimeout["2"] = .fifteenMinutes

        let accounts = await subject.otherUnlockedAccounts()

        XCTAssertTrue(accounts.isEmpty)
    }

    /// `otherUnlockedAccounts()` leaves out a never-lock account that the user locked by hand.
    func test_otherUnlockedAccounts_manuallyLocked() async {
        vaultTimeoutService.isClientLocked["2"] = true
        vaultTimeoutService.vaultTimeout["2"] = .never
        stateService.manuallyLockedAccounts["2"] = true

        let accounts = await subject.otherUnlockedAccounts()

        XCTAssertTrue(accounts.isEmpty)
    }

    /// `otherUnlockedAccounts()` is empty with only one account.
    func test_otherUnlockedAccounts_singleAccount() async {
        stateService.accounts = [activeAccount]

        let accounts = await subject.otherUnlockedAccounts()

        XCTAssertTrue(accounts.isEmpty)
    }

    /// `accountsToUnlockWithBiometrics()` lists the locked accounts that use Face ID.
    func test_accountsToUnlockWithBiometrics() async {
        vaultTimeoutService.isClientLocked["2"] = true

        let scopes = await subject.accountsToUnlockWithBiometrics()

        XCTAssertEqual(scopes.map(\.userId), ["2"])
    }

    /// `accountsToUnlockWithBiometrics()` leaves out an account that doesn't use Face ID, one that
    /// the user locked, one that is logged out and one that its timeout logs out.
    func test_accountsToUnlockWithBiometrics_none() async {
        vaultTimeoutService.isClientLocked["2"] = true

        biometricsRepository.getBiometricUnlockStatusReturnValue = .available(.faceID, enabled: false)
        var scopes = await subject.accountsToUnlockWithBiometrics()
        XCTAssertTrue(scopes.isEmpty)
        biometricsRepository.getBiometricUnlockStatusReturnValue = .available(.faceID, enabled: true)

        stateService.manuallyLockedAccounts["2"] = true
        scopes = await subject.accountsToUnlockWithBiometrics()
        XCTAssertTrue(scopes.isEmpty)
        stateService.manuallyLockedAccounts["2"] = false

        stateService.isAuthenticated["2"] = false
        scopes = await subject.accountsToUnlockWithBiometrics()
        XCTAssertTrue(scopes.isEmpty)
        stateService.isAuthenticated["2"] = true

        vaultTimeoutService.sessionTimeoutAction["2"] = .logout
        vaultTimeoutService.shouldSessionTimeout["2"] = true
        scopes = await subject.accountsToUnlockWithBiometrics()
        XCTAssertTrue(scopes.isEmpty)
    }

    /// `credentialIdentities(excluding:registered:passkeys:)` has an unlocked account's logins and
    /// passkeys, made for that account, without the items the active account has too.
    @available(iOS 17.0, *)
    func test_credentialIdentities() async {
        vaultTimeoutService.isClientLocked["2"] = false
        cipherDataStore.fetchAllCiphersResult = .success([
            .fixture(id: "login-1", type: .login),
            .fixture(id: "shared", type: .login),
            .fixture(id: "note-1", type: .secureNote),
        ])
        credentialIdentityFactory.createCredentialIdentitiesMocker.withResult { cipher in
            [.password(PasswordCredentialIdentity(id: cipher.id ?? "", uri: "example.com", username: "user"))]
        }
        var passkeysUserId: String?

        let identities = await subject.credentialIdentities(excluding: ["shared"], registered: { [] }, passkeys: {
            passkeysUserId = MultiwardenAccountScope.current?.userId
            return []
        })

        XCTAssertEqual(identities.map(\.recordIdentifier), ["login-1"])
        XCTAssertEqual(passkeysUserId, "2")
    }

    /// `credentialIdentities(excluding:registered:passkeys:)` keeps what is registered for a locked
    /// account that uses Face ID.
    @available(iOS 17.0, *)
    func test_credentialIdentities_locked() async {
        vaultTimeoutService.isClientLocked["2"] = true
        vaultTimeoutService.vaultTimeout["2"] = .fifteenMinutes
        cipherDataStore.fetchAllCiphersResult = .success([.fixture(id: "login-1", type: .login)])

        let identities = await subject.credentialIdentities(
            excluding: [],
            registered: { [self.identity(id: "login-1"), self.identity(id: "removed")] },
            passkeys: { [] },
        )

        XCTAssertEqual(identities.map(\.recordIdentifier), ["login-1"])
    }

    /// `credentialIdentities(excluding:registered:passkeys:)` leaves out an account that the
    /// AutoFill extension can't unlock.
    @available(iOS 17.0, *)
    func test_credentialIdentities_noBiometrics() async {
        vaultTimeoutService.isClientLocked["2"] = false
        vaultTimeoutService.vaultTimeout["2"] = .fifteenMinutes
        biometricsRepository.getBiometricUnlockStatusReturnValue = .notAvailable
        cipherDataStore.fetchAllCiphersResult = .success([.fixture(id: "login-1", type: .login)])

        let identities = await subject.credentialIdentities(
            excluding: [],
            registered: { [self.identity(id: "login-1")] },
            passkeys: { [] },
        )

        XCTAssertTrue(identities.isEmpty)
    }

    /// `credentialIdentities(excluding:registered:passkeys:)` leaves out an account that the user left
    /// out of AutoFill, also what is registered for it.
    @available(iOS 17.0, *)
    func test_credentialIdentities_notSuggested() async {
        settings.setAccountOptions(MultiwardenAccountOptions(isSuggested: false), userId: "2")
        cipherDataStore.fetchAllCiphersResult = .success([.fixture(id: "login-1", type: .login)])
        credentialIdentityFactory.createCredentialIdentitiesMocker.withResult { cipher in
            [.password(PasswordCredentialIdentity(id: cipher.id ?? "", uri: "example.com", username: "user"))]
        }

        for isLocked in [true, false] {
            vaultTimeoutService.isClientLocked["2"] = isLocked
            let identities = await subject.credentialIdentities(
                excluding: [],
                registered: { [self.identity(id: "login-1")] },
                passkeys: { [] },
            )
            XCTAssertTrue(identities.isEmpty)
        }
    }

    /// `isSuggested(stateService:)` is about the account in scope.
    func test_isSuggested() async {
        settings.setAccountOptions(MultiwardenAccountOptions(isSuggested: false), userId: "1")
        var isSuggested = await MultiwardenAccountVaults.isSuggested(stateService: stateService)
        XCTAssertTrue(isSuggested)

        MultiwardenAccountVaults.shared = subject
        isSuggested = await MultiwardenAccountVaults.isSuggested(stateService: stateService)
        XCTAssertFalse(isSuggested)

        stateService.activeAccount = otherAccount
        isSuggested = await MultiwardenAccountVaults.isSuggested(stateService: stateService)
        XCTAssertTrue(isSuggested)
    }

    /// `owner(ofItem:)` finds the other account that has an item.
    func test_owner() async {
        cipherDataStore.itemIds = ["1": ["active", "shared"], "2": ["other", "shared"]]

        let owner = await subject.owner(ofItem: "other")
        XCTAssertEqual(owner?.userId, "2")
        XCTAssertEqual(owner?.isActiveAccount, false)

        for id in ["active", "shared", "unknown"] {
            let owner = await subject.owner(ofItem: id)
            XCTAssertNil(owner)
        }

        let ownerInScope = await MultiwardenAccountScope.run(owner) { await subject.owner(ofItem: "other") }
        XCTAssertNil(ownerInScope)
    }

    /// `passkeys(rpID:)` only has the passkeys that the sign-in accepts.
    func test_passkeys() async {
        fido2CredentialStore.findCredentialsReturnValue = [.fixture(id: "passkey-1")]
        let request = MockPasskeyCredentialRequestParameters(allowedCredentials: [Data([1])])
        subject.passkeyRequest = request

        let passkeys = await subject.passkeys(rpID: "example.com")

        XCTAssertEqual(passkeys.map(\.id), ["passkey-1"])
        XCTAssertEqual(fido2CredentialStore.findCredentialsReceivedArguments?.ids, [Data([1])])
        XCTAssertEqual(fido2CredentialStore.findCredentialsReceivedArguments?.ripId, "example.com")
    }

    /// `passwordCredentialIdentities(excluding:)` includes the logins of an unlocked account.
    func test_passwordCredentialIdentities() async {
        vaultTimeoutService.isClientLocked["2"] = false
        cipherDataStore.fetchAllCiphersResult = .success([.fixture(id: "login-1", type: .login)])
        credentialIdentityFactory.tryCreatePasswordCredentialIdentityResult = identity(id: "login-1")

        var identities = await subject.passwordCredentialIdentities(excluding: [])
        XCTAssertEqual(identities.map(\.recordIdentifier), ["login-1"])

        identities = await subject.passwordCredentialIdentities(excluding: ["login-1"])
        XCTAssertTrue(identities.isEmpty)
    }

    /// `unlockOwner(with:)` unlocks the account in scope the way that account is unlocked, once.
    func test_unlockOwner() async throws {
        let scope = MultiwardenAccount.fixture(isActiveAccount: false, userId: "2").scope
        vaultTimeoutService.isClientLocked["2"] = true

        try await MultiwardenAccountScope.run(scope) { try await subject.unlockOwner(with: authRepository) }
        XCTAssertTrue(authRepository.unlockVaultWithBiometricsCalled)
        XCTAssertFalse(authRepository.unlockVaultWithNeverlockKeyCalled)

        vaultTimeoutService.vaultTimeout["2"] = .never
        try await MultiwardenAccountScope.run(scope) { try await subject.unlockOwner(with: authRepository) }
        XCTAssertTrue(authRepository.unlockVaultWithNeverlockKeyCalled)

        authRepository.unlockVaultWithNeverlockKeyCalled = false
        vaultTimeoutService.isClientLocked["2"] = false
        try await MultiwardenAccountScope.run(scope) { try await subject.unlockOwner(with: authRepository) }
        XCTAssertFalse(authRepository.unlockVaultWithNeverlockKeyCalled)
    }

    /// `unlockTogether(_:)` also unlocks the other accounts, and an account that fails doesn't
    /// matter to the active one.
    func test_unlockTogether() async throws {
        MultiwardenAccountVaults.shared = subject
        vaultTimeoutService.isClientLocked["2"] = true

        var unlocked = [String?]()
        try await MultiwardenAccountVaults.unlockTogether {
            unlocked.append(MultiwardenAccountScope.current?.userId)
            if MultiwardenAccountScope.isOtherAccount { throw BitwardenTestError.example }
        }

        XCTAssertEqual(unlocked, [nil, "2"])
        XCTAssertEqual(errorReporter.errors as? [BitwardenTestError], [.example])
    }

    /// `unlockTogether(_:)` leaves the other accounts locked when the user cancels.
    func test_unlockTogether_cancelled() async {
        MultiwardenAccountVaults.shared = subject
        vaultTimeoutService.isClientLocked["2"] = true

        var count = 0
        await assertAsyncThrows(error: BitwardenTestError.example) {
            try await MultiwardenAccountVaults.unlockTogether {
                count += 1
                throw BitwardenTestError.example
            }
        }

        XCTAssertEqual(count, 1)
    }

    /// `updateIdentities(on:update:)` updates when another account is unlocked or logged out while
    /// the active account stays unlocked.
    func test_updateIdentities() async throws {
        let lockStatus = CurrentValueSubject<[String: Bool], Never>(["1": false, "2": true])
        var count = 0
        subject.updateIdentities(on: lockStatus.eraseToAnyPublisher()) { @MainActor in count += 1 }

        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(count, 0)

        lockStatus.value["2"] = false
        try await waitForAsync { count == 1 }

        lockStatus.value["2"] = nil
        try await waitForAsync { count == 2 }
    }

    /// `updateIdentities(on:itemChangeDelay:update:)` updates when an item of another unlocked account
    /// changes, and leaves the active account's to Bitwarden.
    func test_updateIdentities_itemChanges() async throws {
        vaultTimeoutService.isClientLocked = ["1": false, "2": false]
        let lockStatus = CurrentValueSubject<[String: Bool], Never>(["1": false, "2": false])
        var count = 0
        subject.updateIdentities(
            on: lockStatus.eraseToAnyPublisher(),
            itemChangeDelay: 0.01,
        ) { @MainActor in count += 1 }
        try await waitForAsync { self.cipherDataStore.cipherSubjectByUserId.count == 2 }
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(count, 0)

        cipherDataStore.cipherSubjectByUserId["1"]?.send([.fixture(id: "active")])
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(count, 0)

        cipherDataStore.cipherSubjectByUserId["2"]?.send([.fixture(id: "other")])
        try await waitForAsync { count == 1 }
    }

    /// `credentialIdentitiesWhileLocked(registered:passkeys:)` keeps what is registered for the
    /// accounts, but not for one that was logged out.
    @available(iOS 17.0, *)
    func test_credentialIdentitiesWhileLocked() async {
        vaultTimeoutService.isClientLocked = ["1": true, "2": true]
        vaultTimeoutService.vaultTimeout["2"] = .fifteenMinutes
        cipherDataStore.fetchAllCiphersResult = .success([.fixture(id: "login-1", type: .login)])

        let identities = await subject.credentialIdentitiesWhileLocked(
            registered: { [self.identity(id: "login-1"), self.identity(id: "logged-out")] },
            passkeys: { [] },
        )

        XCTAssertEqual(identities.map(\.recordIdentifier), ["login-1"])
    }

    /// `takesPartInQuickType(stateService:)` is `false` for another account that the AutoFill
    /// extension can't unlock.
    func test_takesPartInQuickType() async throws {
        MultiwardenAccountVaults.shared = subject
        vaultTimeoutService.vaultTimeout["2"] = .fifteenMinutes
        let scopes = await subject.otherAccountScopes()
        XCTAssertEqual(scopes.map(\.userId), ["2"])
        let scope = try XCTUnwrap(scopes.first)

        var takesPart = await MultiwardenAccountScope.run(scope) {
            await MultiwardenAccountVaults.takesPartInQuickType(stateService: stateService)
        }
        XCTAssertTrue(takesPart)

        biometricsRepository.getBiometricUnlockStatusReturnValue = .notAvailable
        takesPart = await MultiwardenAccountScope.run(scope) {
            await MultiwardenAccountVaults.takesPartInQuickType(stateService: stateService)
        }
        XCTAssertFalse(takesPart)

        takesPart = await MultiwardenAccountVaults.takesPartInQuickType(stateService: stateService)
        XCTAssertTrue(takesPart)
    }

    // MARK: Private Methods

    /// A login of the QuickType bar.
    private func identity(id: String) -> ASPasswordCredentialIdentity {
        ASPasswordCredentialIdentity(
            serviceIdentifier: ASCredentialServiceIdentifier(identifier: "https://example.com", type: .URL),
            user: "user",
            recordIdentifier: id,
        )
    }
}

// MARK: - AccountCipherDataStore

/// A database in which each account has its own items.
///
class AccountCipherDataStore: MockCipherDataStore {
    /// The items' IDs by user ID.
    var itemIds = [String: Set<String>]()

    override func fetchCipher(withId id: String, userId: String) async -> Cipher? {
        itemIds[userId]?.contains(id) == true ? .fixture(id: id) : nil
    }
}
