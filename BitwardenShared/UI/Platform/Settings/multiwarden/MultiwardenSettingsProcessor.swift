import BitwardenKit
import Foundation

// MARK: - MultiwardenSettingsProcessor

/// Multiwarden: the processor for the Multiwarden settings page.
///
final class MultiwardenSettingsProcessor: StateProcessor<
    MultiwardenSettingsState,
    MultiwardenSettingsAction,
    MultiwardenSettingsEffect,
> {
    // MARK: Types

    typealias Services = HasAutofillCredentialService
        & HasErrorReporter
        & HasStateService

    // MARK: Properties

    /// Whether an account got another name while the page is open.
    private var isNameChanged = false

    /// Multiwarden for iOS on GitHub.
    private let repositoryURL = "https://github.com/multiwarden/ios"

    /// The services used by this processor.
    private let services: Services

    /// The settings shown on the page.
    private let settings: MultiwardenSettings

    // MARK: Initialization

    /// Creates the processor.
    ///
    /// - Parameters:
    ///   - bundle: The app, for its version. Its version is Bitwarden's and its build number is
    ///     Multiwarden's release (see `multiwarden/version.json`).
    ///   - services: The services used by this processor.
    ///   - settings: The settings shown on the page.
    ///
    init(
        bundle: BundleProtocol = Bundle.main,
        services: Services,
        settings: MultiwardenSettings = .shared,
    ) {
        self.services = services
        self.settings = settings
        super.init(state: MultiwardenSettingsState(
            bitwardenVersion: bundle.appVersion,
            isHidePremiumNoticesOn: settings.hidePremiumNotices,
            isPreferLastUsedAccountOn: settings.preferLastUsedAccount,
            isRememberSaveAccountOn: settings.rememberSaveAccount,
            version: "\(bundle.appVersion).\(bundle.buildNumber)",
        ))
    }

    // MARK: Methods

    override func perform(_ effect: MultiwardenSettingsEffect) async {
        switch effect {
        case .appeared:
            await loadAccounts()
        }
    }

    override func receive(_ action: MultiwardenSettingsAction) {
        switch action {
        case let .accountNameChanged(name, userId):
            isNameChanged = true
            changeAccount(userId) { $0.name = name }
        case let .accountSuggestedChanged(isSuggested, userId):
            changeAccount(userId) { $0.isSuggested = isSuggested }
            // The QuickType bar only has the items of the accounts that are suggested.
            Task { await services.autofillCredentialService.updateCredentialsInStore() }
        case .basedOnTapped:
            state.url = URL(string: "https://github.com/bitwarden/ios/releases/tag/v\(state.bitwardenVersion)-bwpm")
        case .clearURL:
            state.url = nil
        case .disappeared:
            guard isNameChanged else { return }
            isNameChanged = false
            MultiwardenCombinedVault.shared?.accountNamesChanged()
        case let .hidePremiumNoticesChanged(isOn):
            settings.hidePremiumNotices = isOn
            state.isHidePremiumNoticesOn = isOn
        case let .preferLastUsedAccountChanged(isOn):
            settings.preferLastUsedAccount = isOn
            state.isPreferLastUsedAccountOn = isOn
        case .releaseNotesTapped:
            state.url = URL(string: "\(repositoryURL)/releases/tag/v\(state.version)")
        case let .rememberSaveAccountChanged(isOn):
            settings.rememberSaveAccount = isOn
            state.isRememberSaveAccountOn = isOn
        case .reportIssueTapped:
            state.url = URL(string: "\(repositoryURL)/issues/new/choose")
        case .sourceTapped:
            state.url = URL(string: repositoryURL)
        }
    }

    // MARK: Private Methods

    /// Changes what is chosen for an account, and stores it.
    ///
    private func changeAccount(_ userId: String, change: (inout MultiwardenSettingsState.Account) -> Void) {
        guard let index = state.accounts.firstIndex(where: { $0.id == userId }) else { return }
        change(&state.accounts[index])
        let account = state.accounts[index]
        settings.setAccountOptions(
            MultiwardenAccountOptions(isSuggested: account.isSuggested, name: account.name),
            userId: userId,
        )
    }

    /// Shows the accounts on this device, with what is chosen for each.
    ///
    private func loadAccounts() async {
        do {
            let accounts = try await services.stateService.getAccounts()
            let emails = accounts.map(\.profile.email)
            state.accounts = accounts.map { account in
                let options = settings.accountOptions[account.profile.userId]
                var email = account.profile.email
                if emails.count(where: { $0 == email }) > 1,
                   let host = account.settings.environmentUrls?.webVaultHost {
                    email += " (\(host))"
                }
                return MultiwardenSettingsState.Account(
                    email: email,
                    id: account.profile.userId,
                    isSuggested: options?.isSuggested ?? true,
                    name: options?.name ?? "",
                )
            }
        } catch {
            // Without an account, the page has nothing to show for one.
            guard (error as? StateServiceError) != .noAccounts else { return }
            services.errorReporter.log(error: error)
        }
    }
}
