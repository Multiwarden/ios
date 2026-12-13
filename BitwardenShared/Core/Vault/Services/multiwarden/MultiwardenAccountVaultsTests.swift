import AuthenticationServices
import BitwardenKit
import BitwardenKitMocks
import BitwardenSdk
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

    var cipherDataStore: MockCipherDataStore!
    var cipherMatchingHelper: MockCipherMatchingHelper!
    var clientService: MockClientService!
    var credentialIdentityFactory: MockCredentialIdentityFactory!
    var errorReporter: MockErrorReporter!
    var keychainRepository: MockKeychainRepository!
    var organizationService: MockOrganizationService!
    var stateService: MockStateService!
    var subject: MultiwardenAccountVaults!
    var vaultTimeoutService: MockVaultTimeoutService!

    let activeAccount = Account.fixture(profile: .fixture(email: "active@example.com", userId: "1"))
    let otherAccount = Account.fixture(profile: .fixture(email: "other@example.com", userId: "2"))

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()

        cipherDataStore = MockCipherDataStore()
        cipherMatchingHelper = MockCipherMatchingHelper()
        cipherMatchingHelper.doesCipherMatchReturnValue = .exact
        clientService = MockClientService()
        credentialIdentityFactory = MockCredentialIdentityFactory()
        errorReporter = MockErrorReporter()
        keychainRepository = MockKeychainRepository()
        organizationService = MockOrganizationService()
        stateService = MockStateService()
        vaultTimeoutService = MockVaultTimeoutService()

        stateService.activeAccount = activeAccount
        stateService.accounts = [activeAccount, otherAccount]

        subject = MultiwardenAccountVaults(
            cipherDataStore: cipherDataStore,
            cipherMatchingHelperFactory: DefaultCipherMatchingHelperFactory(
                settingsService: MockSettingsService(),
                stateService: stateService,
                testCipherMatchingHelper: cipherMatchingHelper,
            ),
            clientService: clientService,
            credentialIdentityFactory: credentialIdentityFactory,
            errorReporter: errorReporter,
            keychainRepository: keychainRepository,
            organizationService: organizationService,
            stateService: stateService,
            vaultTimeoutService: vaultTimeoutService,
        )
    }

    override func tearDown() async throws {
        try await super.tearDown()

        cipherDataStore = nil
        cipherMatchingHelper = nil
        clientService = nil
        credentialIdentityFactory = nil
        errorReporter = nil
        keychainRepository = nil
        organizationService = nil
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

    /// `autofillSections(uri:)` returns the other account's matching logins in a section named
    /// with its email address.
    func test_autofillSections() async {
        vaultTimeoutService.isClientLocked["2"] = false
        cipherDataStore.fetchAllCiphersResult = .success([
            .fixture(id: "login-1", name: "Example", type: .login),
            .fixture(id: "note-1", name: "Note", type: .secureNote),
        ])

        let sections = await subject.autofillSections(uri: "https://example.com")

        XCTAssertEqual(cipherDataStore.fetchAllCiphersUserId, "2")
        XCTAssertEqual(cipherMatchingHelper.prepareReceivedUri, "https://example.com")
        XCTAssertEqual(sections.count, 1)
        XCTAssertEqual(sections.first?.name, "other@example.com")
        XCTAssertEqual(sections.first?.items.map(\.id), ["login-1"])
    }

    /// `autofillSections(uri:)` leaves out logins that don't match the URI.
    func test_autofillSections_noMatch() async {
        vaultTimeoutService.isClientLocked["2"] = false
        cipherMatchingHelper.doesCipherMatchReturnValue = CipherMatchResult.none
        cipherDataStore.fetchAllCiphersResult = .success([.fixture(id: "login-1", type: .login)])

        let sections = await subject.autofillSections(uri: "https://example.com")

        XCTAssertTrue(sections.isEmpty)
    }

    /// `autofillSections(uri:)` leaves out deleted logins.
    func test_autofillSections_deleted() async {
        vaultTimeoutService.isClientLocked["2"] = false
        cipherDataStore.fetchAllCiphersResult = .success([
            .fixture(deletedDate: Date(), id: "login-1", type: .login),
        ])

        let sections = await subject.autofillSections(uri: "https://example.com")

        XCTAssertTrue(sections.isEmpty)
    }

    /// `autofillSections(uri:)` is empty when the other account is locked.
    func test_autofillSections_otherAccountLocked() async {
        vaultTimeoutService.isClientLocked["2"] = true
        cipherDataStore.fetchAllCiphersResult = .success([.fixture(id: "login-1", type: .login)])

        let sections = await subject.autofillSections(uri: "https://example.com")

        XCTAssertTrue(sections.isEmpty)
        XCTAssertNil(cipherDataStore.fetchAllCiphersUserId)
    }

    /// `cipherView(id:)` decrypts an item of another unlocked account.
    func test_cipherView() async {
        vaultTimeoutService.isClientLocked["2"] = false
        cipherDataStore.fetchCipherResult = .fixture(id: "login-1", type: .login)

        let cipherView = await subject.cipherView(id: "login-1")

        XCTAssertEqual(cipherDataStore.fetchCipherId, "login-1")
        XCTAssertEqual(cipherDataStore.fetchCipherUserId, "2")
        XCTAssertEqual(cipherView?.id, "login-1")
    }

    /// `cipherView(id:)` returns `nil` when no other unlocked account has the item.
    func test_cipherView_notFound() async {
        vaultTimeoutService.isClientLocked["2"] = false
        cipherDataStore.fetchCipherResult = nil

        let cipherView = await subject.cipherView(id: "login-1")

        XCTAssertNil(cipherView)
    }

    /// `passwordCredentialIdentities()` includes the logins of a never-lock account.
    func test_passwordCredentialIdentities_neverLock() async {
        vaultTimeoutService.isClientLocked["2"] = false
        vaultTimeoutService.vaultTimeout["2"] = .never
        cipherDataStore.fetchAllCiphersResult = .success([.fixture(id: "login-1", type: .login)])
        credentialIdentityFactory.tryCreatePasswordCredentialIdentityResult = ASPasswordCredentialIdentity(
            serviceIdentifier: ASCredentialServiceIdentifier(identifier: "https://example.com", type: .URL),
            user: "user",
            recordIdentifier: "login-1",
        )

        let identities = await subject.passwordCredentialIdentities()

        XCTAssertEqual(identities.map(\.recordIdentifier), ["login-1"])
    }

    /// `passwordCredentialIdentities()` leaves out accounts that the AutoFill extension can't
    /// unlock by itself.
    func test_passwordCredentialIdentities_notNeverLock() async {
        vaultTimeoutService.isClientLocked["2"] = false
        vaultTimeoutService.vaultTimeout["2"] = .fifteenMinutes
        cipherDataStore.fetchAllCiphersResult = .success([.fixture(id: "login-1", type: .login)])
        credentialIdentityFactory.tryCreatePasswordCredentialIdentityResult = ASPasswordCredentialIdentity(
            serviceIdentifier: ASCredentialServiceIdentifier(identifier: "https://example.com", type: .URL),
            user: "user",
            recordIdentifier: "login-1",
        )

        let identities = await subject.passwordCredentialIdentities()

        XCTAssertTrue(identities.isEmpty)
    }
}
