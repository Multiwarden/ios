import BitwardenKit
import BitwardenKitMocks
import BitwardenResources
import BitwardenSdkMocks
import Combine
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - MultiwardenCombinedVaultTests

/// Multiwarden: tests for `MultiwardenCombinedVault`, with the active account "1"
/// (active@example.com) and another account "2" (other@example.com).
///
@MainActor
class MultiwardenCombinedVaultTests: BitwardenTestCase {
    // MARK: Properties

    var errorReporter: MockErrorReporter!
    var lockStatusSubject: CurrentValueSubject<[String: Bool], Never>!
    var organizationService: MockOrganizationService!
    var settings: MultiwardenSettings!
    var stateService: MockStateService!
    var subject: MultiwardenCombinedVault!
    var vaultTimeoutService: MockVaultTimeoutService!

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()

        errorReporter = MockErrorReporter()
        lockStatusSubject = CurrentValueSubject(["1": false, "2": false])
        organizationService = MockOrganizationService()
        settings = .fixture()
        stateService = MockStateService()
        vaultTimeoutService = MockVaultTimeoutService()

        let activeAccount = Account.fixture(profile: .fixture(email: "active@example.com", userId: "1"))
        let otherAccount = Account.fixture(profile: .fixture(email: "other@example.com", userId: "2"))
        stateService.activeAccount = activeAccount
        stateService.accounts = [activeAccount, otherAccount]
        vaultTimeoutService.isClientLocked["2"] = false

        subject = MultiwardenCombinedVault(
            accountVaults: MultiwardenAccountVaults(
                biometricsRepository: MockBiometricsRepository(),
                cipherDataStore: MockCipherDataStore(),
                clientService: MockClientService(),
                credentialIdentityFactory: MockCredentialIdentityFactory(),
                errorReporter: errorReporter,
                fido2CredentialStore: MockFido2CredentialStore(),
                isInExtension: false,
                keychainRepository: MockKeychainRepository(),
                organizationService: organizationService,
                stateService: stateService,
                vaultTimeoutService: vaultTimeoutService,
            ),
            errorReporter: errorReporter,
            lockStatusPublisher: lockStatusSubject.eraseToAnyPublisher(),
            organizationService: organizationService,
            settings: settings,
            stateService: stateService,
        )
    }

    override func tearDown() async throws {
        try await super.tearDown()

        MultiwardenCombinedVault.shared = nil
        errorReporter = nil
        lockStatusSubject = nil
        organizationService = nil
        settings = nil
        stateService = nil
        subject = nil
        vaultTimeoutService = nil
    }

    // MARK: Tests

    /// `chooseAccount` asks which account while accounts are
    /// combined, and makes the item for the chosen one.
    func test_chooseAccount() async throws {
        MultiwardenCombinedVault.shared = subject
        subject.isOn = true
        await subject.updateAccounts()

        var alert: Alert?
        var userId: String?
        XCTAssertTrue(MultiwardenCombinedVault.chooseAccount(
            showAlert: { alert = $0 },
            action: { userId = MultiwardenAccountScope.current?.userId },
        ))
        try await waitForAsync { alert != nil }

        let shownAlert = try XCTUnwrap(alert)
        XCTAssertEqual(shownAlert.title, "Save to which vault?")
        XCTAssertEqual(
            shownAlert.alertActions.map(\.title),
            ["active@example.com", "other@example.com", Localizations.cancel],
        )
        try await shownAlert.tapAction(title: "other@example.com")
        XCTAssertEqual(userId, "2")
    }

    /// `chooseAccount` can ask about something else than a new item, such as which account to delete.
    func test_chooseAccount_title() async throws {
        MultiwardenCombinedVault.shared = subject
        subject.isOn = true
        await subject.updateAccounts()

        var alert: Alert?
        XCTAssertTrue(MultiwardenCombinedVault.chooseAccount(
            title: Localizations.deleteAccount,
            message: nil,
            showAlert: { alert = $0 },
            action: {},
        ))
        try await waitForAsync { alert != nil }

        XCTAssertEqual(alert?.title, Localizations.deleteAccount)
        XCTAssertNil(alert?.message)
    }

    /// `chooseAccount` leaves it to Bitwarden's code with one
    /// account.
    func test_chooseAccount_off() async {
        MultiwardenCombinedVault.shared = subject
        await subject.updateAccounts()

        XCTAssertFalse(MultiwardenCombinedVault.chooseAccount(
            showAlert: { _ in XCTFail("There is nothing to ask.") },
            action: { XCTFail("Bitwarden's code makes the item.") },
        ))
    }

    /// `combine(_:merge:)` publishes the active account's list, or every account's while Combined
    /// is on, and changes along with the setting and the locked accounts.
    func test_combine() async throws {
        var shown = [String]()
        let list = subject.combine {
            Just(MultiwardenAccountScope.current?.userId ?? "active")
                .setFailureType(to: Error.self)
                .append(Empty(completeImmediately: false))
                .eraseToAnyPublisher()
                .values
        } merge: { lists in
            lists.map { $0.list }.joined(separator: "+")
        }
        let task = Task { @MainActor in
            for try await value in list {
                shown.append(value)
            }
        }
        defer { task.cancel() }

        try await waitForAsync { shown == ["active"] }

        subject.isOn = true
        try await waitForAsync { shown == ["active", "1+2"] }
        XCTAssertTrue(subject.isCombining)

        vaultTimeoutService.isClientLocked["2"] = true
        lockStatusSubject.value["2"] = true
        try await waitForAsync { shown == ["active", "1+2", "active"] }
        XCTAssertFalse(subject.isCombining)
    }

    /// `hasPremiumAccount()` tells whether any combined account has Premium, and leaves it to
    /// Bitwarden's code while Combined is off.
    func test_hasPremiumAccount() async {
        MultiwardenCombinedVault.shared = subject
        stateService.doesAccountHavePremiumByUserId = ["1": false, "2": true]
        var hasPremium = await MultiwardenCombinedVault.hasPremiumAccount()
        XCTAssertFalse(hasPremium)

        subject.isOn = true
        hasPremium = await MultiwardenCombinedVault.hasPremiumAccount()
        XCTAssertTrue(hasPremium)
        XCTAssertEqual(subject.accounts.map(\.hasPremium), [false, true])

        stateService.doesAccountHavePremiumByUserId = ["1": false, "2": false]
        hasPremium = await MultiwardenCombinedVault.hasPremiumAccount()
        XCTAssertFalse(hasPremium)
    }

    /// `switcherState()` offers Combined with more than one unlocked account.
    func test_switcherState() async {
        var state = await subject.switcherState()
        XCTAssertEqual(state, false)

        subject.isOn = true
        state = await subject.switcherState()
        XCTAssertEqual(state, true)

        vaultTimeoutService.isClientLocked["2"] = true
        state = await subject.switcherState()
        XCTAssertNil(state)
    }

    /// `syncOtherAccounts(_:)` syncs the combined accounts, except the active one.
    func test_syncOtherAccounts() async {
        MultiwardenCombinedVault.shared = subject
        subject.isOn = true

        var synced = [String?]()
        await MultiwardenCombinedVault.syncOtherAccounts {
            synced.append(MultiwardenAccountScope.current?.userId)
        }

        XCTAssertEqual(synced, ["2"])
    }

    /// `unlockedAccounts()` has the user's own names, with the email address when two are the same.
    func test_unlockedAccounts_ownNames() async {
        settings.setAccountOptions(MultiwardenAccountOptions(name: "Work"), userId: "2")
        var accounts = await subject.unlockedAccounts()
        XCTAssertEqual(accounts.map(\.scope.name), ["active@example.com", "Work"])
        XCTAssertEqual(accounts.last?.initials, "WO")

        settings.setAccountOptions(MultiwardenAccountOptions(name: "Work"), userId: "1")
        accounts = await subject.unlockedAccounts()
        XCTAssertEqual(accounts.map(\.scope.name), ["Work (active@example.com)", "Work (other@example.com)"])
    }

    /// `unlockedAccounts()` names the server too when two accounts have the same email address.
    func test_unlockedAccounts_sameEmail() async {
        stateService.accounts = [
            stateService.activeAccount!,
            .fixture(profile: .fixture(email: "active@example.com", userId: "2")),
        ]

        let names = await subject.unlockedAccounts().map(\.scope.name)

        XCTAssertEqual(names.count, 2)
        XCTAssertTrue(names.allSatisfy { $0.hasPrefix("active@example.com (") })
    }
}
