import BitwardenKitMocks
import Foundation
import Testing

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - MultiwardenSettingsTests

@MainActor
struct MultiwardenSettingsTests {
    // MARK: Properties

    let billingService: MockBillingService
    let billingStateService: MockBillingStateService
    let settings: MultiwardenSettings
    let subject: DefaultBillingService

    // MARK: Initialization

    init() {
        billingService = MockBillingService()
        billingStateService = MockBillingStateService()
        billingStateService.getPremiumUpgradeBannerDismissedReturnValue = false
        billingStateService.getSubscriptionAttentionCardVisibleReturnValue = true
        billingStateService.getUpgradedToPremiumActionCardVisibleReturnValue = true
        settings = .fixture()
        subject = DefaultBillingService(
            billingAPIService: MockBillingAPIService(),
            billingStateService: billingStateService,
            configService: MockConfigService(),
            environmentService: MockEnvironmentService(),
            errorReporter: MockErrorReporter(),
            stateService: MockStateService(),
            syncService: MockSyncService(),
        )
        subject.multiwardenSettings = settings
    }

    // MARK: Tests

    /// What is chosen for an account is stored, with a name that can be shown.
    @Test
    func accountOptions() {
        #expect(settings.isSuggested(userId: "1"))
        #expect(settings.isSuggested(userId: nil))

        settings.setAccountOptions(MultiwardenAccountOptions(isSuggested: false, name: "  My work "), userId: "1")

        #expect(!settings.isSuggested(userId: "1"))
        #expect(settings.isSuggested(userId: "2"))
        #expect(settings.accountOptions["1"]?.name == "My work")
        #expect(settings.accountOptions["1"]?.initials == "MW")

        settings.setAccountOptions(MultiwardenAccountOptions(name: String(repeating: "a", count: 50)), userId: "1")
        #expect(settings.accountOptions["1"]?.name?.count == MultiwardenAccountOptions.maxNameLength)

        settings.setAccountOptions(MultiwardenAccountOptions(name: " "), userId: "1")
        #expect(settings.accountOptions.isEmpty)
    }

    /// Premium notices are shown until the user hides them, and the choice is stored.
    @Test
    func hidePremiumNotices_isStored() throws {
        let suiteName = "multiwarden-test-\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults(suiteName: suiteName))
        defer { userDefaults.removePersistentDomain(forName: suiteName) }
        #expect(!MultiwardenSettings(userDefaults: userDefaults).hidePremiumNotices)

        MultiwardenSettings(userDefaults: userDefaults).hidePremiumNotices = true

        #expect(MultiwardenSettings(userDefaults: userDefaults).hidePremiumNotices)
    }

    /// The billing service offers the Premium cards while the setting is off.
    @Test
    func premiumCards_shownByDefault() async {
        #expect(await subject.isPremiumUpgradeBannerDismissed() == false)
        #expect(await subject.shouldShowUpgradedToPremiumActionCard())
        #expect(await subject.shouldShowSubscriptionAttentionCard())
    }

    /// Hiding Premium notices hides the upgrade cards, but not the card about a problem with an
    /// existing subscription.
    @Test
    func premiumCards_hidden() async {
        settings.hidePremiumNotices = true

        #expect(await subject.isPremiumUpgradeBannerDismissed())
        #expect(await subject.shouldShowUpgradedToPremiumActionCard() == false)
        #expect(await subject.shouldShowSubscriptionAttentionCard())
    }

    /// Hiding Premium notices hides the Plan row in Settings.
    @Test(arguments: [false, true])
    func planRow(isHidden: Bool) async {
        billingService.hasPersonalSubscriptionReturnValue = true
        billingService.isPlanBadgeDismissedReturnValue = false
        billingService.isSelfHostedReturnValue = false
        billingService.shouldShowUpgradedToPremiumActionCardReturnValue = false
        let configService = MockConfigService()
        configService.featureFlagsBool[.premiumUpgradePath] = true
        let storefrontService = MockStorefrontService()
        storefrontService.isUSStorefrontReturnValue = true
        let coordinator = MockCoordinator<SettingsRoute, SettingsEvent>()
        let delegate = MockSettingsProcessorDelegate()
        let processor = SettingsProcessor(
            coordinator: coordinator.asAnyCoordinator(),
            delegate: delegate,
            services: ServiceContainer.withMocks(
                billingService: billingService,
                configService: configService,
                storefrontService: storefrontService,
            ),
            state: SettingsState(),
        )
        processor.multiwardenSettings = settings
        settings.hidePremiumNotices = isHidden

        await processor.perform(.appeared)

        #expect(processor.state.showPlanRow == !isHidden)
    }
}
