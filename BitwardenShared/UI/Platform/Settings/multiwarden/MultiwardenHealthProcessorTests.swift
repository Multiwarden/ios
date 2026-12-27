import BitwardenKit
import BitwardenKitMocks
import BitwardenResources
import BitwardenSdk
import BitwardenSdkMocks
import Combine
import SwiftUI
import TestHelpers
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - MultiwardenHealthProcessorTests

/// Multiwarden: tests for `MultiwardenHealthProcessor` and `MultiwardenHealthState`.
///
@MainActor
class MultiwardenHealthProcessorTests: BitwardenTestCase {
    // MARK: Properties

    var authRepository: MockAuthRepository!
    var cipherDataStore: MockCipherDataStore!
    var client: MockHTTPClient!
    var clientService: MockClientService!
    var coordinator: MockCoordinator<SettingsRoute, SettingsEvent>!
    var stateService: MockStateService!
    var vaultRepository: MockVaultRepository!

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()

        authRepository = MockAuthRepository()
        cipherDataStore = MockCipherDataStore()
        client = MockHTTPClient()
        clientService = MockClientService()
        clientService.mockVault.clientCiphers.decryptClosure = { CipherView(cipher: $0) }
        coordinator = MockCoordinator<SettingsRoute, SettingsEvent>()
        stateService = MockStateService()
        stateService.activeAccount = .fixture()
        stateService.accounts = [.fixture()]
        vaultRepository = MockVaultRepository()
    }

    override func tearDown() async throws {
        try await super.tearDown()

        authRepository = nil
        cipherDataStore = nil
        client = nil
        clientService = nil
        coordinator = nil
        stateService = nil
        vaultRepository = nil
    }

    // MARK: Tests

    /// The Health row in Settings opens the page.
    func test_healthRow() throws {
        let stackNavigator = MockStackNavigator()
        let settingsCoordinator = SettingsCoordinator(
            delegate: MockSettingsCoordinatorDelegate(),
            module: MockAppModule(),
            services: ServiceContainer.withMocks(),
            stackNavigator: stackNavigator,
        )

        settingsCoordinator.navigate(to: .multiwardenHealth(nil))

        let action = try XCTUnwrap(stackNavigator.actions.last)
        XCTAssertEqual(action.type, .pushed)
        XCTAssertTrue(action.view is UIHostingController<MultiwardenHealthView>)
    }

    /// The page stops loading when there are no accounts to look at.
    func test_perform_streamLogins_noAccounts() async {
        let subject = makeSubject(combinedVault: nil)
        XCTAssertTrue(subject.state.isLoading)

        await subject.perform(.streamLogins)

        XCTAssertFalse(subject.state.isLoading)
    }

    /// The page lists the passwords at risk and the duplicates, and merges those.
    func test_perform_streamLogins_merge() async throws {
        authRepository.passwordStrengthResult = .success(1)
        client.result = .httpSuccess(testData: .hibpLeakedPasswords)
        cipherDataStore.fetchAllCiphersResult = .success([
            cipher(id: "new", day: 2, password: "not in the breach"),
            cipher(id: "old", day: 1, password: nil),
        ])
        let subject = makeSubject(combinedVault: makeCombinedVault())

        let task = Task { await subject.perform(.streamLogins) }
        defer { task.cancel() }
        try await waitForAsync { subject.state.passwords != .checking }

        guard case let .checked(atRisk, totalCount) = subject.state.passwords else {
            return XCTFail("The passwords should be checked.")
        }
        XCTAssertEqual(totalCount, 1)
        XCTAssertEqual(atRisk[.weak]?.map(\.id), ["new"])
        XCTAssertEqual(subject.state.readyGroups.first?.items.map(\.outcome), [.keep, .trash])
        XCTAssertTrue(subject.state.manualGroups.isEmpty)

        subject.receive(.mergeAllTapped)
        let alert = try XCTUnwrap(coordinator.alertShown.last)
        try await alert.tapAction(title: MultiwardenStrings.merge)

        XCTAssertEqual(vaultRepository.softDeletedCipher.map(\.id), ["old"])
        XCTAssertEqual(subject.state.toast?.title, MultiwardenStrings.merged(1))
    }

    /// The page says so when the passwords can't be checked, and tries again when asked.
    func test_perform_streamLogins_error() async throws {
        authRepository.passwordStrengthResult = .failure(BitwardenTestError.example)
        cipherDataStore.fetchAllCiphersResult = .success([cipher(id: "1", day: 1, password: "not in the breach")])
        let subject = makeSubject(combinedVault: makeCombinedVault())

        let task = Task { await subject.perform(.streamLogins) }
        defer { task.cancel() }
        try await waitForAsync { subject.state.passwords == .failed }

        authRepository.passwordStrengthResult = .success(4)
        client.result = .httpSuccess(testData: .hibpLeakedPasswords)
        await subject.perform(.tryAgainTapped)
        try await waitForAsync { subject.state.passwords == .checked(atRisk: [:], totalCount: 1) }
    }

    /// Tapping a duplicate shows its copies, and tapping it again hides them.
    func test_receive_groupTapped() {
        let subject = makeSubject(combinedVault: nil)

        subject.receive(.groupTapped(id: "group"))
        XCTAssertEqual(subject.state.openGroupIds, ["group"])

        subject.receive(.groupTapped(id: "group"))
        XCTAssertTrue(subject.state.openGroupIds.isEmpty)
    }

    /// Tapping an item opens it.
    func test_receive_itemTapped() {
        let subject = makeSubject(combinedVault: nil)

        subject.receive(.itemTapped(MultiwardenHealthState.Item(
            account: .fixture(isActiveAccount: false, userId: "2"),
            details: "",
            id: "item",
            name: "Item",
        )))

        XCTAssertEqual(coordinator.routes, [.multiwardenItem(id: "item")])
    }

    /// Nothing is asked when there is nothing to merge.
    func test_receive_mergeAllTapped_nothingToMerge() {
        makeSubject(combinedVault: nil).receive(.mergeAllTapped)

        XCTAssertTrue(coordinator.alertShown.isEmpty)
    }

    /// Tapping a row of the overview opens its list.
    func test_receive_sectionTapped() {
        makeSubject(combinedVault: nil).receive(.sectionTapped(.duplicates))

        XCTAssertEqual(coordinator.routes, [.multiwardenHealth(.duplicates)])
    }

    /// Accounts are shown only when there are several.
    func test_state_badges() {
        let account = MultiwardenAccount.fixture()
        var state = MultiwardenHealthState(accounts: [account])
        XCTAssertTrue(state.badges(for: [account]).isEmpty)

        state.accounts.append(.fixture(isActiveAccount: false, userId: "2"))
        XCTAssertEqual(state.badges(for: [account]), [account])
    }

    // MARK: Private Methods

    /// A login for example.com, changed on a day in January 2024.
    ///
    private func cipher(id: String, day: Int, password: String?) -> Cipher {
        .fixture(
            id: id,
            login: .fixture(
                password: password,
                uris: [LoginUri(uri: "https://example.com", match: nil, uriChecksum: nil)],
                username: "user",
            ),
            revisionDate: Date(year: 2024, month: 1, day: day),
        )
    }

    /// The vault of the active account.
    ///
    private func makeCombinedVault() -> MultiwardenCombinedVault {
        let organizationService = MockOrganizationService()
        let errorReporter = MockErrorReporter()
        return MultiwardenCombinedVault(
            accountVaults: MultiwardenAccountVaults(
                biometricsRepository: MockBiometricsRepository(),
                cipherDataStore: cipherDataStore,
                clientService: clientService,
                credentialIdentityFactory: MockCredentialIdentityFactory(),
                errorReporter: errorReporter,
                fido2CredentialStore: MockFido2CredentialStore(),
                isInExtension: false,
                keychainRepository: MockKeychainRepository(),
                organizationService: organizationService,
                stateService: stateService,
                vaultTimeoutService: MockVaultTimeoutService(),
            ),
            errorReporter: errorReporter,
            lockStatusPublisher: Just(["1": false]).eraseToAnyPublisher(),
            organizationService: organizationService,
            settings: .fixture(),
            stateService: stateService,
        )
    }

    /// The processor.
    ///
    private func makeSubject(combinedVault: MultiwardenCombinedVault?) -> MultiwardenHealthProcessor {
        MultiwardenHealthProcessor(
            checker: MultiwardenHealthChecker(),
            combinedVault: combinedVault,
            coordinator: coordinator.asAnyCoordinator(),
            fetchItem: { [cipherDataStore] id in
                let ciphers = try XCTUnwrap(cipherDataStore).fetchAllCiphersResult.get()
                return try CipherView(cipher: XCTUnwrap(ciphers.first { $0.id == id }))
            },
            services: ServiceContainer.withMocks(
                authRepository: authRepository,
                httpClient: client,
                vaultRepository: vaultRepository,
            ),
        )
    }
}
