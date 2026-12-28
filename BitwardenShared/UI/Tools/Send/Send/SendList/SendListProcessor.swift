import BitwardenKit
import BitwardenResources
@preconcurrency import BitwardenSdk
import Foundation

// MARK: - SendListProcessor

/// The processor used to manage state and handle actions for the send tab list screen.
///
final class SendListProcessor: StateProcessor<SendListState, SendListAction, SendListEffect> {
    // MARK: Types

    typealias Services = HasBillingRepository
        & HasBillingService
        & HasConfigService
        & HasEnvironmentService
        & HasErrorReporter
        & HasPasteboardService
        & HasPolicyService
        & HasSendRepository
        & HasVaultRepository

    // MARK: Private properties

    /// The `Coordinator` that handles navigation.
    private let coordinator: AnyCoordinator<SendRoute, Void>

    /// The helper used to navigate to the Premium upgrade flow.
    lazy var premiumUpgradeHelper: PremiumUpgradeHelper = DefaultPremiumUpgradeHelper(
        services: services,
        coordinator: coordinator,
        setURL: { [weak self] url in self?.state.infoUrl = url },
    )

    /// The services required by this processor.
    private let services: Services

    // MARK: Initialization

    /// Creates a new `SendListProcessor`.
    ///
    /// - Parameters:
    ///   - coordinator: The `Coordinator` that handles navigation.
    ///   - services: The services required by this processor.
    ///   - state: The initial state of the processor.
    ///
    init(
        coordinator: AnyCoordinator<SendRoute, Void>,
        services: Services,
        state: SendListState,
    ) {
        self.coordinator = coordinator
        self.services = services
        super.init(state: state)
    }

    // MARK: Methods

    override func perform(_ effect: SendListEffect) async {
        // Multiwarden: acts for the Send's own account.
        if let scope = effect.multiwardenScope {
            return await MultiwardenAccountScope.run(scope) { await perform(effect) }
        }
        switch effect {
        case let .addItemPressed(sendType):
            // Multiwarden: Combined asks which account it goes into.
            guard !MultiwardenCombinedVault.chooseAccount(
                showAlert: { self.coordinator.showAlert($0) },
                action: { await self.addNewSend(sendType: sendType) },
            ) else { return }
            await addNewSend(sendType: sendType)
        case .appeared:
            state.shouldShowUpgradedToPremiumActionCard = await services.billingService
                .shouldShowUpgradedToPremiumActionCard()
        case .dismissUpgradedToPremiumActionCard:
            state.shouldShowUpgradedToPremiumActionCard = false
            await services.billingService.setUpgradedToPremiumActionCardDismissed()
        case .loadData:
            await loadData()
        case let .search(text):
            await searchSends(for: text)
        case .refresh:
            await refresh()
        case let .sendListItemRow(effect):
            switch effect {
            case let .copyLinkPressed(sendView):
                guard let url = try? await services.sendRepository.shareURL(for: sendView) else { return }
                services.pasteboardService.copy(url.absoluteString)
                state.toast = Toast(title: Localizations.valueHasBeenCopied(Localizations.sendLink))
            case let .deletePressed(sendView):
                let alert = Alert.confirmationDestructive(title: Localizations.areYouSureDeleteSend) { [weak self] in
                    await self?.deleteSend(sendView)
                }
                coordinator.showAlert(alert)
            case let .removePassword(sendView):
                let alert = Alert.confirmationDestructive(
                    title: Localizations.areYouSureRemoveSendPassword,
                    destructiveTitle: Localizations.remove,
                ) { [weak self] in
                    await self?.removePassword(sendView)
                }
                coordinator.showAlert(alert)
            case let .shareLinkPressed(sendView):
                guard let url = try? await services.sendRepository.shareURL(for: sendView) else { return }
                coordinator.navigate(to: .share(url: url))
            }
        case .streamSendList:
            await streamSendList()
        }
    }

    override func receive(_ action: SendListAction) {
        // Multiwarden: acts for the Send's own account.
        if let scope = action.multiwardenScope {
            return MultiwardenAccountScope.perform(scope) { receive(action) }
        }
        switch action {
        case .clearInfoUrl:
            state.infoUrl = nil
        case .clearUrl:
            state.url = nil
        case .infoButtonPressed:
            state.infoUrl = ExternalLinksConstants.sendInfo
        case let .searchStateChanged(isSearching):
            if !isSearching {
                state.searchText = ""
                state.searchResults = []
            }
            state.isSearching = isSearching
        case let .searchTextChanged(newValue):
            state.searchText = newValue
        case let .sendListItemRow(rowAction):
            switch rowAction {
            case let .editPressed(sendView):
                coordinator.navigate(to: .editItem(sendView), context: self)
            case let .sendListItemPressed(item):
                switch item.itemType {
                case let .send(sendView):
                    coordinator.navigate(to: .viewItem(sendView), context: self)
                case let .group(type, _):
                    coordinator.navigate(to: .group(type))
                }
            case let .viewSend(sendView):
                coordinator.navigate(to: .viewItem(sendView), context: self)
            }
        case .learnMoreAboutPremium:
            state.url = ExternalLinksConstants.learnMoreAboutPremium
            state.shouldShowUpgradedToPremiumActionCard = false
            Task { await services.billingService.setUpgradedToPremiumActionCardDismissed() }
        case let .toastShown(toast):
            state.toast = toast
        }
    }

    // MARK: Private Methods

    /// Navigates to the add new send view. If the user is trying to add a new send type which
    /// requires Premium and they don't have Premium this will instead show an error alert to the
    /// user.
    ///
    /// - Parameter sendType: The type of send the user is trying to add.
    ///
    private func addNewSend(sendType: SendType) async {
        if sendType.requiresPremium {
            let hasPremium = await services.sendRepository.doesActiveAccountHavePremium()

            guard hasPremium else {
                let isInAppUpgradeAvailable = await services.billingRepository.isInAppUpgradeAvailable()
                coordinator.showAlert(
                    .fileSendPremiumRequired(
                        isInAppUpgradeAvailable: isInAppUpgradeAvailable,
                        action: { [weak self] in
                            guard let self else { return }
                            Task { await self.premiumUpgradeHelper.navigateToPremiumUpgrade() }
                        },
                    ),
                )
                return
            }
        }
        coordinator.navigate(to: .addItem(type: sendType), context: self)
    }

    /// Refreshes the user's vault, including sends.
    ///
    private func refresh() async {
        do {
            try await services.sendRepository.fetchSync(forceSync: false, isPeriodic: false)
        } catch {
            await coordinator.showErrorAlert(error: error) {
                await self.refresh()
            }
        }
        // Multiwarden: Combined also refreshes the other accounts, whose server may still answer.
        await MultiwardenCombinedVault.syncOtherAccounts {
            try await services.sendRepository.fetchSync(forceSync: false, isPeriodic: false)
        }
    }

    /// Deletes the provided send.
    ///
    /// - Parameter sendView: The send to delete.
    ///
    private func deleteSend(_ sendView: SendView) async {
        coordinator.showLoadingOverlay(title: Localizations.deleting)
        do {
            try await services.sendRepository.deleteSend(sendView)
            coordinator.hideLoadingOverlay()
            state.toast = Toast(title: Localizations.sendDeleted)
        } catch {
            coordinator.hideLoadingOverlay()
            await coordinator.showErrorAlert(error: error) {
                await self.deleteSend(sendView)
            }
        }
    }

    /// Load any initial data for the view.
    ///
    private func loadData() async {
        let policyOptions = await services.policyService.getSendPolicyOptions()
        state.isSendDisabled = policyOptions.isSendDisabled
        state.restrictedSendType = policyOptions.enforcedSendType
    }

    /// Removes the password from the provided send.
    ///
    /// - Parameter sendView: The send to remove the password from.
    ///
    private func removePassword(_ sendView: SendView) async {
        coordinator.showLoadingOverlay(LoadingOverlayState(title: Localizations.removingSendPassword))
        do {
            _ = try await services.sendRepository.removePassword(from: sendView)
            coordinator.hideLoadingOverlay()
            state.toast = Toast(title: Localizations.sendPasswordRemoved)
        } catch {
            coordinator.hideLoadingOverlay()
            await coordinator.showErrorAlert(error: error) {
                await self.removePassword(sendView)
            }
        }
    }

    /// Stream the list of sends.
    ///
    private func streamSendList() async {
        do {
            if let type = state.type {
                // Multiwarden: with every unlocked account's Sends in Combined.
                for try await sends in try await MultiwardenCombinedVault.sends({
                    try await self.services.sendRepository.sendTypeListPublisher(type: type)
                }) {
                    if sends.isEmpty {
                        state.loadingState = .data([])
                    } else {
                        state.loadingState = .data([
                            SendListSection(
                                id: type.localizedName,
                                items: sends,
                                name: Localizations.sends,
                            ),
                        ])
                    }
                }
            } else {
                // Multiwarden: with every unlocked account's Sends in Combined.
                let includeTypesSection = state.restrictedSendType == nil
                for try await sections in try await MultiwardenCombinedVault.sendSections({
                    try await self.services.sendRepository.sendListPublisher(
                        includeTypesSection: includeTypesSection,
                    )
                }) {
                    let needsSync = try await services.vaultRepository.needsSync()

                    if needsSync, sections.isEmpty {
                        // If a sync is needed and there are no sends in the user's vault, it could
                        // mean the initial sync hasn't completed so sync first.
                        do {
                            try await services.sendRepository.fetchSync(forceSync: false, isPeriodic: true)
                            state.loadingState = .data(sections)
                        } catch {
                            services.errorReporter.log(error: error)
                        }
                    } else {
                        state.loadingState = .data(sections)
                    }
                }
            }
        } catch {
            services.errorReporter.log(error: error)
        }
    }

    /// Searches the sends using the provided string, and returns any matching results.
    ///
    /// - Parameter searchText: The string to use when searching the sends.
    ///
    private func searchSends(for searchText: String) async {
        guard !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            state.searchResults = []
            return
        }

        do {
            // Multiwarden: Combined searches every account.
            let type = state.type
            let result = try await MultiwardenCombinedVault.sends {
                try await self.services.sendRepository.searchSendPublisher(searchText: searchText, type: type)
            }
            for try await sends in result {
                state.searchResults = sends
            }
        } catch {
            coordinator.showAlert(.defaultAlert(title: Localizations.anErrorHasOccurred))
            services.errorReporter.log(error: error)
        }
    }
}

// MARK: - SendListProcessor:SendItemDelegate

extension SendListProcessor: SendItemDelegate {
    func handle(_ authAction: AuthAction) async {
        // No-Op, only for use by the AppCoordinator.
    }

    func sendItemCancelled() {
        coordinator.navigate(to: .dismiss())
    }

    func sendItemCompleted(with sendView: SendView) {
        Task {
            guard let url = try? await services.sendRepository.shareURL(for: sendView) else { return }
            coordinator.navigate(to: .dismiss(DismissAction(action: {
                self.coordinator.navigate(to: .share(url: url))
            })))
        }
    }

    func sendItemDeleted() {
        coordinator.navigate(to: .dismiss(nil))
        state.toast = Toast(title: Localizations.sendDeleted)
    }
}
