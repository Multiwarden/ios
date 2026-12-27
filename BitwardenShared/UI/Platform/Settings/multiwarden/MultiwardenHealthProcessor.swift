import BitwardenKit
import BitwardenResources
import BitwardenSdk
import Combine
import Foundation

// MARK: - MultiwardenHealthProcessor

/// Multiwarden: the processor for Settings → Health and its lists: passwords that need fixing and
/// duplicate logins, for every unlocked account together.
///
final class MultiwardenHealthProcessor: StateProcessor<
    MultiwardenHealthState,
    MultiwardenHealthAction,
    MultiwardenHealthEffect,
> {
    // MARK: Types

    typealias Services = HasAccountAPIService
        & HasAuthRepository
        & HasErrorReporter
        & HasVaultRepository

    // MARK: Properties

    /// Checks the passwords.
    private let checker: MultiwardenHealthChecker

    /// The password check that is running.
    private var checkTask: Task<Void, Never>?

    /// The unlocked accounts.
    private let combinedVault: MultiwardenCombinedVault?

    /// Opens lists and items, and shows questions.
    private let coordinator: AnyCoordinator<SettingsRoute, SettingsEvent>

    /// Reads an item of the account in scope from the server.
    private let fetchItem: @MainActor (String) async throws -> CipherView

    /// Whether a merge is running, which changes the vault many times.
    private var isMerging = false

    /// Every account's logins.
    private var logins = [MultiwardenOwnedLogin]()

    /// How to merge each group that can be, by its ID, in the order on the page.
    private var plans = [(id: String, plan: MultiwardenMergePlan)]()

    /// The services used by this processor.
    private let services: Services

    // MARK: Initialization

    /// Creates the processor.
    ///
    /// - Parameters:
    ///   - checker: Checks the passwords, or `nil` for the one that every page uses.
    ///   - combinedVault: The unlocked accounts.
    ///   - coordinator: Opens lists and items, and shows questions.
    ///   - fetchItem: Reads an item of the account in scope from the server, or `nil` for the app's
    ///     own way.
    ///   - section: The list to show, or `nil` for the overview.
    ///   - services: The services used by this processor.
    ///
    init(
        checker: MultiwardenHealthChecker? = nil,
        combinedVault: MultiwardenCombinedVault? = .shared,
        coordinator: AnyCoordinator<SettingsRoute, SettingsEvent>,
        fetchItem: (@MainActor (String) async throws -> CipherView)? = nil,
        section: MultiwardenHealthSection? = nil,
        services: Services,
    ) {
        self.checker = checker ?? .shared
        self.combinedVault = combinedVault
        self.coordinator = coordinator
        self.fetchItem = fetchItem ?? { id in
            guard let transfer = MultiwardenTransfer.shared else {
                throw MultiwardenHealthVault.MergeError.notAvailable
            }
            return try await transfer.fetch(id)
        }
        self.services = services
        super.init(state: MultiwardenHealthState(section: section))
    }

    // MARK: Methods

    override func perform(_ effect: MultiwardenHealthEffect) async {
        switch effect {
        case .streamLogins:
            await streamLogins()
        case .tryAgainTapped:
            startCheck()
        }
    }

    override func receive(_ action: MultiwardenHealthAction) {
        switch action {
        case let .groupTapped(id):
            if state.openGroupIds.remove(id) == nil {
                state.openGroupIds.insert(id)
            }
        case let .itemTapped(item):
            MultiwardenAccountScope.perform(item.account.scope) {
                coordinator.navigate(to: .multiwardenItem(id: item.id))
            }
        case .mergeAllTapped:
            confirmMerge(of: plans.map(\.plan))
        case let .mergeTapped(groupId):
            confirmMerge(of: plans.filter { $0.id == groupId }.map(\.plan))
        case let .sectionTapped(section):
            coordinator.navigate(to: .multiwardenHealth(section))
        case let .toastShown(toast):
            state.toast = toast
        }
    }

    // MARK: Private Methods

    /// Asks whether to merge, and says how many copies move to the trash.
    ///
    private func confirmMerge(of plans: [MultiwardenMergePlan]) {
        guard let first = plans.first else { return }
        let count = plans.flatMap(\.remove).count
        coordinator.showAlert(Alert(
            title: MultiwardenStrings.mergeTitle,
            message: plans.count == 1
                ? MultiwardenStrings.mergeConfirm(name: first.keep.cipher.name, count: count)
                : MultiwardenStrings.mergeAllConfirm(count),
            alertActions: [
                AlertAction(title: Localizations.cancel, style: .cancel),
                AlertAction(title: MultiwardenStrings.merge, style: .default) { [weak self] _ in
                    await self?.merge(plans)
                },
            ],
        ))
    }

    /// Checks the passwords.
    ///
    private func checkPasswords() async {
        let accountAPIService = services.accountAPIService
        let authRepository = services.authRepository
        do {
            let report = try await checker.report(
                for: logins,
                breachCount: { try await accountAPIService.checkDataBreaches(password: $0) },
                strength: { try await authRepository.passwordStrength(email: $1, password: $0, isPreAuth: false) },
            )
            guard !Task.isCancelled else { return }
            state.passwords = .checked(
                atRisk: report.atRisk.mapValues { logins in
                    logins.compactMap { item($0, details: $0.cipher.login?.username ?? "") }
                },
                totalCount: report.totalCount,
            )
        } catch {
            guard !Task.isCancelled else { return }
            services.errorReporter.log(error: error)
            state.passwords = .failed
        }
    }

    /// Makes a duplicate for the page.
    ///
    private func group(
        _ group: MultiwardenDuplicateGroup,
        plan: MultiwardenMergePlan?,
    ) -> MultiwardenHealthState.Group {
        let reason = plan == nil ? group.manualReason : nil
        var accounts = [MultiwardenAccount]()
        for login in group.logins where !accounts.contains(login.account) {
            accounts.append(login.account)
        }
        return MultiwardenHealthState.Group(
            accounts: plan.map { [$0.keep.account] } ?? accounts,
            id: group.key,
            items: group.logins.compactMap { login in
                let outcome: MultiwardenHealthState.Outcome? = if login == plan?.keep {
                    .keep
                } else if plan?.remove.contains(login) == true {
                    .trash
                } else {
                    nil
                }
                let details = if reason == .password {
                    MultiwardenStrings.passwordChanged(Self.label(
                        login.cipher.login?.passwordRevisionDate ?? login.cipher.creationDate,
                    ))
                } else {
                    MultiwardenStrings.changed(Self.label(login.cipher.revisionDate))
                }
                return item(login, details: details, outcome: outcome)
            },
            reason: reason.map(MultiwardenStrings.reason),
            site: group.site,
            username: group.username,
        )
    }

    /// Makes an item for the page.
    ///
    private func item(
        _ login: MultiwardenOwnedLogin,
        details: String,
        outcome: MultiwardenHealthState.Outcome? = nil,
    ) -> MultiwardenHealthState.Item? {
        guard let id = login.cipher.id else { return nil }
        return MultiwardenHealthState.Item(
            account: login.account,
            details: details,
            id: id,
            name: login.cipher.name,
            outcome: outcome,
        )
    }

    /// A date on the page.
    ///
    private static func label(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }

    /// Reads the logins, finds the duplicates and checks the passwords.
    ///
    private func loadLogins() async {
        guard let combinedVault, !isMerging else { return }
        let accounts = await combinedVault.unlockedAccounts()
        let logins = await healthVault(combinedVault).logins(of: accounts)
        guard !Task.isCancelled, !isMerging else { return }

        self.logins = logins
        let duplicates = MultiwardenDuplicateGroup.find(in: logins).map { (group: $0, plan: $0.mergePlan) }
        plans = duplicates.compactMap { duplicate in
            duplicate.plan.map { (id: duplicate.group.key, plan: $0) }
        }
        state.accounts = accounts
        state.readyGroups = duplicates.filter { $0.plan != nil }.map { group($0.group, plan: $0.plan) }
        state.manualGroups = duplicates.filter { $0.plan == nil }.map { group($0.group, plan: nil) }
        state.isLoading = false
        startCheck()
    }

    /// Reads and merges logins.
    ///
    private func healthVault(_ combinedVault: MultiwardenCombinedVault) -> MultiwardenHealthVault {
        MultiwardenHealthVault(
            combinedVault: combinedVault,
            fetchItem: fetchItem,
            vaultRepository: services.vaultRepository,
        )
    }

    /// Merges, and says how many copies moved to the trash.
    ///
    private func merge(_ plans: [MultiwardenMergePlan]) async {
        guard let combinedVault, !isMerging else { return }
        var removedCount = 0
        isMerging = true
        coordinator.showLoadingOverlay(title: Localizations.saving)
        do {
            try await healthVault(combinedVault).merge(plans) { removedCount += 1 }
            coordinator.hideLoadingOverlay()
        } catch {
            coordinator.hideLoadingOverlay()
            services.errorReporter.log(error: error)
            await coordinator.showErrorAlert(error: error)
        }
        isMerging = false
        if removedCount > 0 {
            state.toast = Toast(title: MultiwardenStrings.merged(removedCount))
        }
        await loadLogins()
    }

    /// Checks the passwords next to reading the vaults, so that a change starts the check again.
    ///
    private func startCheck() {
        checkTask?.cancel()
        // The last result stays on the page while a change is checked.
        if state.passwords == .failed {
            state.passwords = .checking
        }
        checkTask = Task { [weak self] in
            await self?.checkPasswords()
        }
    }

    /// Reads the logins again when an item changes, or an account is locked or unlocked.
    ///
    private func streamLogins() async {
        guard let combinedVault else {
            state.isLoading = false
            return
        }
        let accountVaults = combinedVault.accountVaults
        let changes = combinedVault.lockStatusPublisher
            .map { status in
                accountVaults.itemChanges(userIds: status.filter { !$0.value }.map(\.key))
            }
            .switchToLatest()
            .debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
        for await _ in changes.values {
            await loadLogins()
        }
    }
}
