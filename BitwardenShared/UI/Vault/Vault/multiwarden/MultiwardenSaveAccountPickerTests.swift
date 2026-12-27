import BitwardenKit
import BitwardenKitMocks
import BitwardenSdkMocks
import Combine
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - MultiwardenSaveAccountPickerTests

/// Multiwarden: tests for "Save to account", with the active account "1" (active@example.com) and
/// another account "2" (other@example.com).
///
@MainActor
class MultiwardenSaveAccountPickerTests: BitwardenTestCase {
    // MARK: Properties

    var appExtensionDelegate: MockAppExtensionDelegate!
    var settings: MultiwardenSettings!
    var stateService: MockStateService!
    var subject: AddEditItemProcessor!
    var vaultRepository: MockVaultRepository!
    var vaultTimeoutService: MockVaultTimeoutService!

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()

        appExtensionDelegate = MockAppExtensionDelegate()
        appExtensionDelegate.isInAppExtension = true
        settings = .fixture()
        stateService = MockStateService()
        vaultRepository = MockVaultRepository()
        vaultTimeoutService = MockVaultTimeoutService()

        let activeAccount = Account.fixture(profile: .fixture(email: "active@example.com", userId: "1"))
        let otherAccount = Account.fixture(profile: .fixture(email: "other@example.com", userId: "2"))
        stateService.activeAccount = activeAccount
        stateService.accounts = [activeAccount, otherAccount]
        vaultTimeoutService.isClientLocked["2"] = false

        let errorReporter = MockErrorReporter()
        let organizationService = MockOrganizationService()
        MultiwardenCombinedVault.shared = MultiwardenCombinedVault(
            accountVaults: MultiwardenAccountVaults(
                biometricsRepository: MockBiometricsRepository(),
                cipherDataStore: MockCipherDataStore(),
                clientService: MockClientService(),
                credentialIdentityFactory: MockCredentialIdentityFactory(),
                errorReporter: errorReporter,
                fido2CredentialStore: MockFido2CredentialStore(),
                isInExtension: true,
                keychainRepository: MockKeychainRepository(),
                organizationService: organizationService,
                settings: settings,
                stateService: stateService,
                vaultTimeoutService: vaultTimeoutService,
            ),
            errorReporter: errorReporter,
            isAlwaysOn: true,
            lockStatusPublisher: Just([:]).eraseToAnyPublisher(),
            organizationService: organizationService,
            settings: settings,
            stateService: stateService,
        )
        subject = AddEditItemProcessor(
            appExtensionDelegate: appExtensionDelegate,
            coordinator: MockCoordinator<VaultItemRoute, VaultItemEvent>().asAnyCoordinator(),
            delegate: nil,
            services: ServiceContainer.withMocks(
                errorReporter: errorReporter,
                stateService: stateService,
                vaultRepository: vaultRepository,
            ),
            state: CipherItemState(addItem: .login, hasPremium: true, uri: "https://example.com"),
            vaultItemActionHelper: MockVaultItemActionHelper(),
        )
    }

    override func tearDown() async throws {
        try await super.tearDown()

        MultiwardenAccountVaults.shared = nil
        MultiwardenCombinedVault.shared = nil
        appExtensionDelegate = nil
        settings = nil
        stateService = nil
        subject = nil
        vaultRepository = nil
        vaultTimeoutService = nil
    }

    // MARK: Tests

    /// The form offers the unlocked accounts, starting at the active one.
    func test_appeared() async {
        await subject.perform(.appeared)

        let picker = subject.state.multiwardenSaveAccounts
        XCTAssertEqual(picker.options.map(\.localizedName), ["active@example.com", "other@example.com"])
        XCTAssertEqual(picker.selection?.userId, "1")
        XCTAssertNil(subject.multiwardenChosenScope)
    }

    /// The form is Bitwarden's in the app, and with one unlocked account.
    func test_appeared_noChoice() async {
        appExtensionDelegate.isInAppExtension = false
        await subject.perform(.appeared)
        XCTAssertNil(subject.state.multiwardenSaveAccounts.selection)

        appExtensionDelegate.isInAppExtension = true
        vaultTimeoutService.isClientLocked["2"] = true
        await subject.perform(.appeared)
        XCTAssertNil(subject.state.multiwardenSaveAccounts.selection)
    }

    /// The form starts at the account last used on the website.
    func test_appeared_remembered() async {
        MultiwardenSaveAccounts(settings: settings)
            .remember(userId: "2", for: "https://example.com", knownUserIds: ["1", "2"])

        await subject.perform(.appeared)

        XCTAssertEqual(subject.multiwardenChosenScope?.userId, "2")
        XCTAssertEqual(subject.state.multiwardenSaveAccounts.selection?.userId, "2")
    }

    /// Several unlocked accounts need the user's choice.
    func test_asksForSaveAccount() async {
        var asks = await MultiwardenCombinedVault.asksForSaveAccount()
        XCTAssertTrue(asks)

        vaultTimeoutService.isClientLocked["2"] = true
        asks = await MultiwardenCombinedVault.asksForSaveAccount()
        XCTAssertFalse(asks)
    }

    /// The AutoFill list leaves out an account the user left out, and starts with the last used one.
    func test_autofillList() async throws {
        func shownAccounts() async throws -> [String] {
            let list = try await MultiwardenCombinedVault.autofillList(mode: .passwords, uri: "https://example.com") {
                Just(VaultListData(sections: [VaultListSection(
                    id: "Passwords",
                    items: [.fixture(cipherListView: .fixture(id: MultiwardenAccountScope.current?.userId))],
                    name: "",
                )]))
                .setFailureType(to: Error.self)
                .eraseToAnyPublisher()
                .values
            }
            for try await data in list {
                return data.sections.map(\.name)
            }
            return []
        }
        MultiwardenSaveAccounts(settings: settings)
            .remember(userId: "2", for: "https://example.com", knownUserIds: ["1", "2"])

        var accounts = try await shownAccounts()
        XCTAssertEqual(accounts, ["other@example.com", "active@example.com"])

        settings.setAccountOptions(MultiwardenAccountOptions(isSuggested: false), userId: "1")
        MultiwardenAccountVaults.shared = MultiwardenCombinedVault.shared?.accountVaults
        accounts = try await shownAccounts()
        XCTAssertEqual(accounts, ["other@example.com"])
    }

    /// `isInOtherAccount(_:)` looks in the accounts other than the active one.
    func test_isInOtherAccount() async {
        var checked = [String?]()
        let isFound = await MultiwardenCombinedVault.isInOtherAccount {
            checked.append(MultiwardenAccountScope.current?.userId)
            return true
        }

        XCTAssertTrue(isFound)
        XCTAssertEqual(checked, ["2"])
    }

    /// Choosing an account clears what belongs to the account before, and the store acts for the
    /// chosen one.
    func test_multiwardenSaveAccountChanged() async throws {
        let store = Store(processor: subject)
        await store.perform(.appeared)
        subject.state.folderId = "folder"
        subject.state.collectionIds = ["collection"]
        vaultRepository.fetchCipherOwnershipOptions = [.personal(displayName: "other@example.com")]
        let option = try XCTUnwrap(subject.state.multiwardenSaveAccounts.options.last)

        store.send(.multiwardenSaveAccountChanged(option))
        await store.perform(.fetchCipherOptions)

        XCTAssertEqual(subject.multiwardenChosenScope?.userId, "2")
        XCTAssertNil(subject.state.folderId)
        XCTAssertEqual(subject.state.collectionIds, [])
        XCTAssertEqual(subject.state.ownershipOptions, [.personal(displayName: "other@example.com")])
    }

    /// The account in scope is remembered for the website.
    func test_rememberSaveAccount() async {
        await MultiwardenCombinedVault.rememberAccount(uri: "https://example.com")

        XCTAssertEqual(MultiwardenSaveAccounts(settings: settings).userId(for: "https://example.com"), "1")
    }
}
