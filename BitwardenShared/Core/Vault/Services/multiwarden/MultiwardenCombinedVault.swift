import BitwardenKit
import BitwardenSdk
import Combine
import Foundation

// MARK: - MultiwardenCombinedVault

/// Multiwarden: "Combined", the view that shows the vaults of every unlocked account as one list
/// (see multiwarden/README.md).
///
/// Bitwarden's own code builds each account's list. This runs it once per account, inside that
/// account's `MultiwardenAccountScope`, and merges the results. The items keep their account, so
/// that opening or changing one happens in the account it belongs to.
///
@MainActor
final class MultiwardenCombinedVault {
    // MARK: Types

    /// Makes one account's list, with Bitwarden's code.
    typealias ListPublisher<List> = AsyncThrowingPublisher<AnyPublisher<List, Error>>

    // MARK: Static Properties

    /// The instance the app and its extensions use, set up by `ServiceContainer`. It is `nil` in
    /// tests, where every Multiwarden hook keeps Bitwarden's single-account behaviour.
    nonisolated(unsafe) static var shared: MultiwardenCombinedVault?

    // MARK: Properties

    /// The unlocked accounts at the last look, in the account switcher's order, or none while
    /// Combined is off or has fewer than two accounts to combine.
    private(set) var accounts = [MultiwardenAccount]()

    /// The account each Send in the last list belongs to, by the Send's ID.
    var sendAccounts = [String: MultiwardenAccount]()

    /// Remembers which account something new was last saved in.
    let saveAccounts: MultiwardenSaveAccounts

    /// The user's choices.
    let settings: MultiwardenSettings

    /// The accounts.
    let stateService: StateService

    private let errorReporter: ErrorReporter
    private let isAlwaysOn: Bool
    private let organizationService: OrganizationService

    /// Reads the accounts' items.
    let accountVaults: MultiwardenAccountVaults

    /// Emits when an account is locked or unlocked, and once at the start.
    let lockStatusPublisher: AnyPublisher<[String: Bool], Never>

    /// Emits when Combined is turned on or off, and once at the start.
    private let settingSubject = CurrentValueSubject<Void, Never>(())

    // MARK: Computed Properties

    /// Whether lists show more than one account now.
    var isCombining: Bool {
        !accounts.isEmpty
    }

    /// Whether the user chose Combined in the account switcher.
    var isOn: Bool {
        get { isAlwaysOn || settings.combinedVault }
        set {
            guard settings.combinedVault != newValue else { return }
            settings.combinedVault = newValue
            if !newValue {
                accounts = []
            }
            settingSubject.send(())
        }
    }

    // MARK: Initialization

    /// Creates the combined vault.
    ///
    /// - Parameters:
    ///   - accountVaults: Lists the unlocked accounts other than the active one.
    ///   - errorReporter: Logs errors.
    ///   - isAlwaysOn: Whether to combine without the user choosing it: autofill always offers
    ///     every unlocked account's items.
    ///   - lockStatusPublisher: Emits when an account is locked or unlocked, and once at the start.
    ///   - organizationService: Each account's organizations.
    ///   - settings: Remembers whether Combined is on.
    ///   - stateService: The accounts.
    ///
    init(
        accountVaults: MultiwardenAccountVaults,
        errorReporter: ErrorReporter,
        isAlwaysOn: Bool = false,
        lockStatusPublisher: AnyPublisher<[String: Bool], Never>,
        organizationService: OrganizationService,
        settings: MultiwardenSettings = .shared,
        stateService: StateService,
    ) {
        self.accountVaults = accountVaults
        self.errorReporter = errorReporter
        self.isAlwaysOn = isAlwaysOn
        self.lockStatusPublisher = lockStatusPublisher
        self.organizationService = organizationService
        saveAccounts = MultiwardenSaveAccounts(settings: settings)
        self.settings = settings
        self.stateService = stateService
    }

    // MARK: Accounts

    /// The accounts of the user that are unlocked, in the account switcher's order.
    ///
    func unlockedAccounts() async -> [MultiwardenAccount] {
        await MultiwardenAccountScope.run(nil) {
            guard let activeAccount = try? await stateService.getActiveAccount(),
                  let allAccounts = try? await stateService.getAccounts() else {
                return []
            }
            let otherIds = await accountVaults.otherUnlockedAccounts().map(\.userId)
            let others = allAccounts.filter { otherIds.contains($0.profile.userId) }
            let unlocked = ([activeAccount] + others)
                .sorted { ($0.profile.email, $0.profile.userId) < ($1.profile.email, $1.profile.userId) }
            let options = settings.accountOptions
            let names = unlocked.map { options[$0.profile.userId]?.name ?? $0.profile.email }
            var accounts = [MultiwardenAccount]()
            for (account, name) in zip(unlocked, names) {
                var labelled = MultiwardenAccount(
                    account: account,
                    isActiveAccount: account.profile.userId == activeAccount.profile.userId,
                    isNameShared: names.count(where: { $0 == name }) > 1,
                    settings: settings,
                )
                labelled.hasPremium = await stateService.doesAccountHavePremium(userId: account.profile.userId)
                accounts.append(labelled)
            }
            return accounts
        }
    }

    /// The accounts to combine, or none while Combined is off or only one account is unlocked.
    ///
    @discardableResult
    func updateAccounts() async -> [MultiwardenAccount] {
        guard isOn else {
            accounts = []
            return []
        }
        let unlocked = await unlockedAccounts()
        accounts = isOn && unlocked.count > 1 ? unlocked : []
        return accounts
    }

    /// Shows the accounts' names again after the user changed one.
    ///
    func accountNamesChanged() {
        settingSubject.send(())
    }

    /// Whether the account switcher offers Combined: `nil` if it doesn't, otherwise whether it is on.
    ///
    func switcherState() async -> Bool? {
        await unlockedAccounts().count > 1 ? isOn : nil
    }

    /// Waits until an account is no longer unlocked, or the task is cancelled.
    ///
    /// - Parameter userId: The account's user ID.
    ///
    func waitUntilLocked(userId: String) async {
        for await status in lockStatusPublisher.values where status[userId] != false {
            return
        }
    }

    /// The accounts that are a member of an organization, of those that are combined.
    ///
    /// - Parameter organizationId: The organization's ID, or `nil` for every combined account.
    ///
    func accounts(inOrganization organizationId: String?) async -> [MultiwardenAccount] {
        let accounts = await updateAccounts()
        guard let organizationId else { return accounts }
        var members = [MultiwardenAccount]()
        for account in accounts {
            let organizations = try? await organizationService.fetchAllOrganizations(userId: account.scope.userId)
            if organizations?.contains(where: { $0.id == organizationId }) == true {
                members.append(account)
            }
        }
        return members
    }

    // MARK: Lists

    /// Publishes one account's list, or every unlocked account's lists merged while Combined is on.
    /// It switches between the two when Combined is turned on or off, or an account is locked or
    /// unlocked.
    ///
    /// - Parameters:
    ///   - makeList: Makes the list of the account in scope.
    ///   - merge: Merges the accounts' lists.
    /// - Returns: A publisher of the list to show.
    ///
    func combine<List>(
        _ makeList: @escaping @MainActor () async throws -> ListPublisher<List>,
        merge: @escaping @MainActor ([(account: MultiwardenAccount, list: List)]) -> List,
    ) -> ListPublisher<List> {
        Deferred { [self] in
            let subject = CurrentValueSubject<List?, Error>(nil)
            let task = Task { @MainActor in
                await publish(makeList, merge: merge, to: subject)
            }
            return subject
                .compactMap(\.self)
                .handleEvents(receiveCancel: { task.cancel() })
        }
        .eraseToAnyPublisher()
        .values
    }

    // MARK: Errors

    /// Logs an error of one account, which doesn't stop the others.
    ///
    /// - Parameter error: The error.
    ///
    func log(_ error: Error) {
        errorReporter.log(error: error)
    }

    // MARK: Private Methods

    /// Publishes the list to show until the task is cancelled.
    ///
    private func publish<List>(
        _ makeList: @escaping @MainActor () async throws -> ListPublisher<List>,
        merge: @escaping @MainActor ([(account: MultiwardenAccount, list: List)]) -> List,
        to subject: CurrentValueSubject<List?, Error>,
    ) async {
        var shownScopes: [MultiwardenAccountScope]?
        var listTask: Task<Void, Never>?
        defer { listTask?.cancel() }

        for await _ in lockStatusPublisher.combineLatest(settingSubject).values {
            let accounts = await updateAccounts()
            guard !Task.isCancelled else { return }
            let scopes = accounts.map(\.scope)
            guard scopes != shownScopes else { continue }
            shownScopes = scopes

            listTask?.cancel()
            listTask = Task {
                if accounts.isEmpty {
                    await publishList(makeList, to: subject)
                } else {
                    await publishMergedLists(of: accounts, makeList, merge: merge, to: subject)
                }
            }
        }
    }

    /// Publishes the active account's list.
    ///
    private func publishList<List>(
        _ makeList: @MainActor () async throws -> ListPublisher<List>,
        to subject: CurrentValueSubject<List?, Error>,
    ) async {
        do {
            for try await list in try await makeList() {
                guard !Task.isCancelled else { return }
                subject.send(list)
            }
        } catch {
            guard !Task.isCancelled else { return }
            subject.send(completion: .failure(error))
        }
    }

    /// Publishes the accounts' lists merged, once every account's list is there and again after
    /// each change. An account whose list fails is left out.
    ///
    private func publishMergedLists<List>(
        of accounts: [MultiwardenAccount],
        _ makeList: @escaping @MainActor () async throws -> ListPublisher<List>,
        merge: @escaping @MainActor ([(account: MultiwardenAccount, list: List)]) -> List,
        to subject: CurrentValueSubject<List?, Error>,
    ) async {
        let lists = AccountLists<List>(accounts: accounts)
        let tasks = accounts.map { account in
            Task { @MainActor in
                await MultiwardenAccountScope.run(account.scope) {
                    do {
                        for try await list in try await makeList() {
                            guard !Task.isCancelled else { return }
                            lists.received(list, for: account)
                            if let all = lists.all { subject.send(merge(all)) }
                        }
                    } catch {
                        guard !Task.isCancelled else { return }
                        errorReporter.log(error: error)
                        lists.received(nil, for: account)
                        if let all = lists.all { subject.send(merge(all)) }
                    }
                }
            }
        }
        await withTaskCancellationHandler {
            for task in tasks {
                await task.value
            }
        } onCancel: {
            tasks.forEach { $0.cancel() }
        }
    }
}

// MARK: - AccountLists

/// The lists of the accounts being combined, as far as they are there.
///
@MainActor
private final class AccountLists<List> {
    // MARK: Properties

    /// The lists in the accounts' order, or `nil` while an account's list is still being made.
    var all: [(account: MultiwardenAccount, list: List)]? {
        guard lists.count == accounts.count else { return nil }
        return accounts.compactMap { account in
            lists[account.scope.userId]?.map { (account: account, list: $0) }
        }
    }

    private let accounts: [MultiwardenAccount]

    /// Each account's list by user ID: `.some(nil)` if it can't be made.
    private var lists = [String: List?]()

    // MARK: Initialization

    /// Creates the holder.
    ///
    /// - Parameter accounts: The accounts being combined.
    ///
    init(accounts: [MultiwardenAccount]) {
        self.accounts = accounts
    }

    // MARK: Methods

    /// Keeps an account's list.
    ///
    /// - Parameters:
    ///   - list: The list, or `nil` if it can't be made.
    ///   - account: The account.
    ///
    func received(_ list: List?, for account: MultiwardenAccount) {
        lists.updateValue(list, forKey: account.scope.userId)
    }
}
