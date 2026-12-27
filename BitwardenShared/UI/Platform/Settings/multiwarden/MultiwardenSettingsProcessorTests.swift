import BitwardenKitMocks
import SwiftUI
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

class MultiwardenSettingsProcessorTests: BitwardenTestCase {
    // MARK: Properties

    var autofillCredentialService: MockAutofillCredentialService!
    var settings: MultiwardenSettings!
    var stateService: MockStateService!
    var subject: MultiwardenSettingsProcessor!

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()

        let bundle = MockBundle()
        bundle.appVersion = "2026.12.0"
        bundle.buildNumber = "3"
        autofillCredentialService = MockAutofillCredentialService()
        settings = .fixture()
        stateService = MockStateService()
        subject = MultiwardenSettingsProcessor(
            bundle: bundle,
            services: ServiceContainer.withMocks(
                autofillCredentialService: autofillCredentialService,
                stateService: stateService,
            ),
            settings: settings,
        )
    }

    override func tearDown() {
        super.tearDown()

        autofillCredentialService = nil
        settings = nil
        stateService = nil
        subject = nil
    }

    // MARK: Tests

    /// The page shows Multiwarden's version and Bitwarden's.
    @MainActor
    func test_init_versions() {
        XCTAssertEqual(subject.state.version, "2026.12.0.3")
        XCTAssertEqual(subject.state.bitwardenVersion, "2026.12.0")
        XCTAssertFalse(subject.state.isHidePremiumNoticesOn)
    }

    /// The page lists the accounts, and stores what is chosen for each.
    @MainActor
    func test_accounts() async throws {
        stateService.accounts = [
            .fixture(profile: .fixture(email: "active@example.com", userId: "1")),
            .fixture(profile: .fixture(email: "other@example.com", userId: "2")),
        ]
        settings.setAccountOptions(MultiwardenAccountOptions(name: "Home"), userId: "2")

        await subject.perform(.appeared)
        XCTAssertEqual(subject.state.accounts.map(\.email), ["active@example.com", "other@example.com"])
        XCTAssertEqual(subject.state.accounts.map(\.name), ["", "Home"])

        subject.receive(.accountNameChanged("Work ", userId: "1"))
        XCTAssertEqual(subject.state.accounts.first?.name, "Work ")
        XCTAssertEqual(settings.accountOptions["1"]?.name, "Work")

        subject.receive(.accountSuggestedChanged(false, userId: "2"))
        XCTAssertFalse(settings.isSuggested(userId: "2"))
        XCTAssertEqual(settings.accountOptions["2"]?.name, "Home")
        try await waitForAsync { self.autofillCredentialService.updateCredentialsInStoreCalled }
    }

    /// The suggest the last used account first toggle is on by default and changes the setting.
    @MainActor
    func test_receive_preferLastUsedAccountChanged() {
        XCTAssertTrue(subject.state.isPreferLastUsedAccountOn)

        subject.receive(.preferLastUsedAccountChanged(false))

        XCTAssertFalse(subject.state.isPreferLastUsedAccountOn)
        XCTAssertFalse(settings.preferLastUsedAccount)
    }

    /// The hide Premium notices toggle changes the setting.
    @MainActor
    func test_receive_hidePremiumNoticesChanged() {
        subject.receive(.hidePremiumNoticesChanged(true))

        XCTAssertTrue(subject.state.isHidePremiumNoticesOn)
        XCTAssertTrue(settings.hidePremiumNotices)
    }

    /// The rows open Multiwarden's and Bitwarden's pages on GitHub.
    @MainActor
    func test_receive_links() {
        let links: [(MultiwardenSettingsAction, String)] = [
            (.basedOnTapped, "https://github.com/bitwarden/ios/releases/tag/v2026.12.0-bwpm"),
            (.releaseNotesTapped, "https://github.com/multiwarden/ios/releases/tag/v2026.12.0.3"),
            (.reportIssueTapped, "https://github.com/multiwarden/ios/issues/new/choose"),
            (.sourceTapped, "https://github.com/multiwarden/ios"),
        ]
        for (action, url) in links {
            subject.receive(action)
            XCTAssertEqual(subject.state.url?.absoluteString, url)

            subject.receive(.clearURL)
            XCTAssertNil(subject.state.url)
        }
    }

    /// The remember which account to save to toggle is on by default and changes the setting.
    @MainActor
    func test_receive_rememberSaveAccountChanged() {
        XCTAssertTrue(subject.state.isRememberSaveAccountOn)

        subject.receive(.rememberSaveAccountChanged(false))

        XCTAssertFalse(subject.state.isRememberSaveAccountOn)
        XCTAssertFalse(settings.rememberSaveAccount)
    }

    /// The Multiwarden row in Settings opens the page.
    @MainActor
    func test_settingsRow() throws {
        let stackNavigator = MockStackNavigator()
        let coordinator = SettingsCoordinator(
            delegate: MockSettingsCoordinatorDelegate(),
            module: MockAppModule(),
            services: ServiceContainer.withMocks(),
            stackNavigator: stackNavigator,
        )
        let settingsProcessor = SettingsProcessor(
            coordinator: coordinator.asAnyCoordinator(),
            delegate: MockSettingsProcessorDelegate(),
            services: ServiceContainer.withMocks(),
            state: SettingsState(presentationMode: .preLogin),
        )

        settingsProcessor.receive(.multiwardenPressed)

        let action = try XCTUnwrap(stackNavigator.actions.last)
        XCTAssertEqual(action.type, .pushed)
        XCTAssertTrue(action.view is UIHostingController<MultiwardenSettingsView>)
    }
}
