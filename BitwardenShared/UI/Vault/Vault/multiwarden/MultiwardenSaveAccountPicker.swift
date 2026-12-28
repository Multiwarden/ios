import BitwardenKit
import BitwardenResources
import SwiftUI

// MARK: - MultiwardenSaveAccountPicker

/// Multiwarden: which account something new goes into, when it is made in the AutoFill extension
/// while several accounts are unlocked.
///
struct MultiwardenSaveAccountPicker: Equatable, Sendable {
    // MARK: Types

    /// An account in the menu.
    struct Option: Menuable {
        /// The account's name.
        let localizedName: String

        /// The account's user ID.
        let userId: String
    }

    // MARK: Properties

    /// The unlocked accounts, in the account switcher's order. Empty with fewer than two, and then
    /// nothing is shown.
    var accounts = [MultiwardenAccount]()

    /// The chosen account, or `nil` for the active one until the user chooses.
    var scope: MultiwardenAccountScope?

    // MARK: Computed Properties

    /// The accounts in the menu.
    var options: [Option] {
        accounts.map { Option(localizedName: $0.scope.name, userId: $0.scope.userId) }
    }

    /// The account that is chosen in the menu, or `nil` if there is no menu.
    var selection: Option? {
        let active = accounts.first(where: \.scope.isActiveAccount)?.scope.userId
        let chosen = scope?.userId ?? active
        return options.first { $0.userId == chosen } ?? options.first { $0.userId == active }
    }

    // MARK: Methods

    /// An account in the menu, to act for.
    ///
    /// - Parameter option: The account.
    ///
    func scope(of option: Option) -> MultiwardenAccountScope? {
        accounts.first { $0.scope.userId == option.userId }?.scope
    }
}

// MARK: - MultiwardenSaveAccountField

/// Multiwarden: the "Save to account" menu, which isn't there with one account.
///
struct MultiwardenSaveAccountField: View {
    // MARK: Properties

    /// The accounts and the chosen one.
    let picker: MultiwardenSaveAccountPicker

    /// Called when the user chooses an account.
    let onChange: (MultiwardenSaveAccountPicker.Option) -> Void

    // MARK: View

    var body: some View {
        if let selection = picker.selection {
            BitwardenMenuField(
                title: MultiwardenStrings.saveToAccount,
                accessibilityIdentifier: "MultiwardenSaveAccountPicker",
                options: picker.options,
                selection: Binding(
                    get: { selection },
                    set: { option in
                        guard option != selection else { return }
                        onChange(option)
                    },
                ),
            )
        }
    }
}

// MARK: - MultiwardenCombinedVault

/// Multiwarden: what Bitwarden's screens call to save something new in the right account.
///
extension MultiwardenCombinedVault {
    /// The accounts to offer for something new. Starts at the account last used on the website, or
    /// at the one the code acts for.
    ///
    /// - Parameter uri: The website, if there is one.
    ///
    static func saveAccountPicker(uri: String?) async -> MultiwardenSaveAccountPicker {
        guard let shared else { return MultiwardenSaveAccountPicker() }
        let accounts = await shared.unlockedAccounts()
        guard accounts.count > 1 else { return MultiwardenSaveAccountPicker() }
        var scope = MultiwardenAccountScope.current
        if scope == nil, let userId = shared.saveAccounts.userId(for: uri) {
            // The active account is what the code acts for already.
            scope = accounts.first { $0.scope.userId == userId && !$0.scope.isActiveAccount }?.scope
        }
        return MultiwardenSaveAccountPicker(accounts: accounts, scope: scope)
    }

    /// Remembers that the account the code acts for was used on a website, to save something new or to
    /// fill something in.
    ///
    /// - Parameter uri: The website, if there is one.
    ///
    static func rememberAccount(uri: String?) async {
        guard let shared,
              let userId = try? await shared.stateService.getActiveAccountId(),
              let accounts = try? await shared.stateService.getAccounts() else {
            return
        }
        shared.saveAccounts.remember(
            userId: userId,
            for: uri,
            knownUserIds: Set(accounts.map(\.profile.userId)),
        )
    }

    /// Whether the user has to be asked which account something new goes into.
    ///
    static func asksForSaveAccount() async -> Bool {
        guard MultiwardenAccountScope.current == nil, let shared else { return false }
        return await shared.unlockedAccounts().count > 1
    }

    /// Whether another unlocked account has something. The active account is left to Bitwarden's
    /// code.
    ///
    /// - Parameter check: Looks in the account in scope.
    ///
    static func isInOtherAccount(_ check: () async -> Bool) async -> Bool {
        guard MultiwardenAccountScope.current == nil, let shared else { return false }
        for account in await shared.unlockedAccounts() where !account.scope.isActiveAccount {
            if await MultiwardenAccountScope.run(account.scope, { await check() }) {
                return true
            }
        }
        return false
    }
}
