import BitwardenKit
import BitwardenResources
import BitwardenSdk
import Combine
import Foundation

// MARK: - MultiwardenCombinedSearch

/// Multiwarden: whether a search made now covers every combined account. Bitwarden's search is also
/// used to pick an item to autofill or to add a code to, which stays with one account.
///
enum MultiwardenCombinedSearch {
    /// Whether the search covers every combined account.
    @TaskLocal static var isOn = false
}

// MARK: - MultiwardenCombinedVault+Hooks

/// Multiwarden: what Bitwarden's vault, Send and AutoFill screens call. Without a combined vault
/// (tests), and in a screen that was opened for one account, each does what Bitwarden does.
///
extension MultiwardenCombinedVault {
    // MARK: Lists

    /// The combined vault, unless the code runs for one account.
    private static var sharedOutsideScope: MultiwardenCombinedVault? {
        MultiwardenAccountScope.current == nil ? shared : nil
    }

    /// The vault screen's or a group's list.
    ///
    /// - Parameter makeList: Makes the list with Bitwarden's code.
    /// - Returns: The list to show.
    ///
    static func vaultList(
        _ makeList: @escaping @MainActor () async throws -> ListPublisher<VaultListData>,
    ) async throws -> ListPublisher<VaultListData> {
        guard let combined = sharedOutsideScope else { return try await makeList() }
        return combined.combine(makeList, merge: MultiwardenListMerger.vaultLists)
    }

    /// The AutoFill list, without the accounts the user left out. The account last used on the
    /// website comes first.
    ///
    /// - Parameters:
    ///   - mode: What the list is for.
    ///   - uri: The website.
    ///   - makeList: Makes the list with Bitwarden's code.
    /// - Returns: The list to show.
    ///
    static func autofillList(
        mode: AutofillListMode,
        uri: String?,
        _ makeList: @escaping @MainActor () async throws -> ListPublisher<VaultListData>,
    ) async throws -> ListPublisher<VaultListData> {
        guard let combined = sharedOutsideScope, mode.multiwardenIsCombined else { return try await makeList() }
        return combined.combine {
            guard await MultiwardenAccountVaults.isSuggested(stateService: combined.stateService) else {
                return Just(VaultListData()).setFailureType(to: Error.self).eraseToAnyPublisher().values
            }
            return try await makeList()
        } merge: { lists in
            MultiwardenListMerger.autofillLists(
                lists,
                firstUserId: combined.saveAccounts.suggestedUserId(for: uri)
                    ?? lists.first { $0.account.scope.isActiveAccount }?.account.scope.userId,
            )
        }
    }

    /// The organizations to filter the vault by.
    ///
    /// - Parameter makeList: Makes the list with Bitwarden's code.
    /// - Returns: The organizations to show.
    ///
    static func organizations(
        _ makeList: @escaping @MainActor () async throws -> ListPublisher<[Organization]>,
    ) async throws -> ListPublisher<[Organization]> {
        guard let combined = sharedOutsideScope else { return try await makeList() }
        return combined.combine(makeList, merge: MultiwardenListMerger.organizations)
    }

    /// Sends of one type, or the Sends a search finds.
    ///
    /// - Parameter makeList: Makes the list with Bitwarden's code.
    /// - Returns: The Sends to show.
    ///
    static func sends(
        _ makeList: @escaping @MainActor () async throws -> ListPublisher<[SendListItem]>,
    ) async throws -> ListPublisher<[SendListItem]> {
        guard let combined = sharedOutsideScope else { return try await makeList() }
        return combined.combine(makeList) { lists in
            combined.rememberSends(lists.map { ($0.account, $0.list) })
            return MultiwardenListMerger.sends(lists)
        }
    }

    /// The Send screen's sections.
    ///
    /// - Parameter makeList: Makes the list with Bitwarden's code.
    /// - Returns: The sections to show.
    ///
    static func sendSections(
        _ makeList: @escaping @MainActor () async throws -> ListPublisher<[SendListSection]>,
    ) async throws -> ListPublisher<[SendListSection]> {
        guard let combined = sharedOutsideScope else { return try await makeList() }
        return combined.combine(makeList) { lists in
            combined.rememberSends(lists.map { ($0.account, $0.list.flatMap(\.items)) })
            return MultiwardenListMerger.sendSections(lists)
        }
    }

    // MARK: Search

    /// The results of a vault search.
    ///
    /// - Parameter makeList: Makes the list with Bitwarden's code.
    /// - Returns: The results to show.
    ///
    static func searchResults(
        _ makeList: @escaping @MainActor () async throws -> ListPublisher<VaultListData>,
    ) async throws -> ListPublisher<VaultListData> {
        guard MultiwardenCombinedSearch.isOn else { return try await makeList() }
        return try await vaultList(makeList)
    }

    /// Lets each account's search, which starts a moment later, still get what was typed first.
    ///
    /// - Parameter filters: What is searched for.
    /// - Returns: The same, starting with the latest value.
    ///
    nonisolated static func searchFilters(
        _ filters: AnyPublisher<VaultListFilter, Error>,
    ) -> AnyPublisher<VaultListFilter, Error> {
        guard MultiwardenCombinedSearch.isOn, shared != nil else { return filters }
        let latest = CurrentValueSubject<VaultListFilter?, Error>(nil)
        let subscription = filters.sink(receiveCompletion: { _ in }, receiveValue: { latest.send($0) })
        return latest
            .compactMap { filter in
                // Keeps the subscription for as long as this publisher is used.
                withExtendedLifetime(subscription) { filter }
            }
            .eraseToAnyPublisher()
    }

    // MARK: Premium

    /// Whether any combined account has Premium: enough for what the accounts share, such as the
    /// archive. It is `false` when only one account is shown, which leaves it to Bitwarden's code.
    ///
    static func hasPremiumAccount() async -> Bool {
        guard let combined = sharedOutsideScope else { return false }
        return await combined.updateAccounts().contains { $0.hasPremium }
    }

    // MARK: Items

    /// Asks which account something is for, if several accounts are shown: a new item, unless
    /// another title is given.
    ///
    /// - Parameters:
    ///   - title: The question's title.
    ///   - message: What the question is about.
    ///   - organizationId: The organization it goes into, if the vault is filtered by one: only its
    ///     members' accounts are offered.
    ///   - showAlert: Shows the question.
    ///   - action: Makes the new item, or does what was asked, for the chosen account.
    /// - Returns: Whether it asks. If not, `action` isn't called and Bitwarden's code goes on.
    ///
    static func chooseAccount(
        title: String = MultiwardenStrings.chooseVault,
        message: String? = MultiwardenStrings.chooseVaultDescription,
        organizationId: String? = nil,
        showAlert: @escaping @MainActor (Alert) -> Void,
        action: @escaping @MainActor () async -> Void,
    ) -> Bool {
        guard let combined = sharedOutsideScope, combined.isCombining else { return false }
        Task { @MainActor in
            let accounts = await combined.accounts(inOrganization: organizationId)
            guard accounts.count > 1 else {
                return await MultiwardenAccountScope.run(accounts.first?.scope) { await action() }
            }
            let buttons = accounts.map { account in
                AlertAction(title: account.scope.name, style: .default) { _ in
                    await MultiwardenAccountScope.run(account.scope) { await action() }
                }
            }
            showAlert(Alert(
                title: title,
                message: message,
                preferredStyle: .actionSheet,
                alertActions: buttons + [AlertAction(title: Localizations.cancel, style: .cancel)],
            ))
        }
        return true
    }

    /// Syncs the combined accounts other than the active one, which Bitwarden syncs itself.
    ///
    /// - Parameter sync: Syncs the account in scope.
    ///
    static func syncOtherAccounts(_ sync: @MainActor () async throws -> Void) async {
        guard let combined = sharedOutsideScope else { return }
        for account in await combined.updateAccounts() where !account.scope.isActiveAccount {
            await MultiwardenAccountScope.run(account.scope) {
                do {
                    try await sync()
                } catch {
                    combined.log(error)
                }
            }
        }
    }

    /// Does something for each combined account other than the active one, such as locking it.
    ///
    /// - Parameter action: What to do for the account with the user ID.
    ///
    static func forEachOtherAccount(_ action: @MainActor (String) async -> Void) async {
        guard let combined = sharedOutsideScope else { return }
        for account in await combined.updateAccounts() where !account.scope.isActiveAccount {
            await action(account.scope.userId)
        }
    }

    // MARK: Account Switcher

    /// Whether an account switcher offers Combined: `nil` if it doesn't, otherwise whether it is on.
    ///
    /// - Parameter handler: The screen the account switcher belongs to. Only the vault offers it.
    ///
    static func switcherState(for handler: ProfileSwitcherHandler) async -> Bool? {
        guard handler is VaultListProcessor else { return nil }
        return await shared?.switcherState()
    }

    // MARK: Sends

    /// The account a Send belongs to.
    ///
    /// - Parameter id: The Send's ID.
    ///
    static func account(ofSend id: String?) -> MultiwardenAccount? {
        guard let combined = sharedOutsideScope, combined.isCombining, let id else { return nil }
        return combined.sendAccounts[id]
    }

    /// Remembers which account each Send belongs to.
    ///
    private func rememberSends(_ lists: [(MultiwardenAccount, [SendListItem])]) {
        for (account, sends) in lists {
            for send in sends {
                sendAccounts[send.id] = account
            }
        }
    }
}

// MARK: - AutofillListMode

extension AutofillListMode {
    /// Whether the list shows every unlocked account's items: those to sign in with. Saving a
    /// passkey and inserting text stay with the active account.
    var multiwardenIsCombined: Bool {
        switch self {
        case .combinedMultipleSections, .passwords, .totp: true
        case .all, .combinedSingleSection: false
        }
    }
}

// MARK: - VaultListItem

extension VaultListItem {
    /// Acts for the account the item belongs to.
    var multiwardenScope: MultiwardenAccountScope? {
        multiwardenAccount?.scope ?? MultiwardenAccountScope.current
    }

    /// Where the item's website icon comes from, if it is another account's: the active account's
    /// server shouldn't learn which websites the other accounts have.
    var multiwardenIconsURL: URL? {
        guard let scope = multiwardenAccount?.scope, !scope.isActiveAccount else { return nil }
        return EnvironmentURLs(environmentURLData: scope.environmentURLs).iconsURL
    }
}

// MARK: - VaultFilterType

extension VaultFilterType {
    /// The organization the vault is filtered by.
    var multiwardenOrganizationId: String? {
        guard case let .organization(organization) = self else { return nil }
        return organization.id
    }
}

// MARK: - SendListEffect

extension SendListEffect {
    /// Acts for the account of the Send this is about, if the list shows several accounts.
    @MainActor var multiwardenScope: MultiwardenAccountScope? {
        guard case let .sendListItemRow(effect) = self else { return nil }
        switch effect {
        case let .copyLinkPressed(send),
             let .deletePressed(send),
             let .removePassword(send),
             let .shareLinkPressed(send):
            return MultiwardenCombinedVault.account(ofSend: send.id)?.scope
        }
    }
}

// MARK: - SendListAction

extension SendListAction {
    /// Acts for the account of the Send this is about, if the list shows several accounts.
    @MainActor var multiwardenScope: MultiwardenAccountScope? {
        guard case let .sendListItemRow(action) = self else { return nil }
        switch action {
        case let .editPressed(send),
             let .viewSend(send):
            return MultiwardenCombinedVault.account(ofSend: send.id)?.scope
        case let .sendListItemPressed(item):
            guard case .send = item.itemType else { return nil }
            return MultiwardenCombinedVault.account(ofSend: item.id)?.scope
        }
    }
}
