import BitwardenKit
import Foundation

// MARK: - MultiwardenSettings

/// Multiwarden: the settings that only exist in Multiwarden (Settings → Multiwarden). They are the
/// same for every account on the device, and the app's extensions read them too.
///
final class MultiwardenSettings {
    // MARK: Types

    /// The keys the settings are stored under.
    private enum Key {
        static let accountOptions = "multiwarden_account_options"
        static let combinedVault = "multiwarden_combined_vault"
        static let hidePremiumNotices = "multiwarden_hide_premium_notices"
        static let itemSort = "multiwarden_item_sort"
        static let lastUsed = "multiwarden_last_used"
        static let preferLastUsedAccount = "multiwarden_prefer_last_used_account"
        static let rememberSaveAccount = "multiwarden_remember_save_account"
        static let saveAccounts = "multiwarden_last_account_by_site"
    }

    // MARK: Static Properties

    /// The settings the app and its extensions use.
    nonisolated(unsafe) static let shared = MultiwardenSettings(
        userDefaults: UserDefaults(suiteName: Bundle.main.groupIdentifier) ?? .standard,
    )

    // MARK: Properties

    /// Where the settings are stored.
    private let userDefaults: UserDefaults

    /// What the user chose for each account, by its user ID. Accounts with the defaults are not in it.
    private(set) var accountOptions: [String: MultiwardenAccountOptions] {
        get {
            userDefaults.data(forKey: Key.accountOptions)
                .flatMap { try? JSONDecoder().decode([String: MultiwardenAccountOptions].self, from: $0) } ?? [:]
        }
        set { userDefaults.set(try? JSONEncoder().encode(newValue), forKey: Key.accountOptions) }
    }

    /// Whether the vault shows every unlocked account's items together. It is chosen in the account
    /// switcher, not on the settings page. Off by default.
    var combinedVault: Bool {
        get { userDefaults.bool(forKey: Key.combinedVault) }
        set { userDefaults.set(newValue, forKey: Key.combinedVault) }
    }

    /// Whether Premium upgrade cards and the Plan row are hidden. Off by default.
    var hidePremiumNotices: Bool {
        get { userDefaults.bool(forKey: Key.hidePremiumNotices) }
        set { userDefaults.set(newValue, forKey: Key.hidePremiumNotices) }
    }

    /// The order of the vault's items. It is chosen above the lists, not on the settings page.
    var itemSort: MultiwardenItemSort {
        get { userDefaults.string(forKey: Key.itemSort).flatMap(MultiwardenItemSort.init(rawValue:)) ?? .name }
        set { userDefaults.set(newValue.rawValue, forKey: Key.itemSort) }
    }

    /// When items were last used, in seconds since 1970, by their ID: see `MultiwardenLastUsed`.
    var lastUsed: [String: Double] {
        get { userDefaults.dictionary(forKey: Key.lastUsed) as? [String: Double] ?? [:] }
        set { userDefaults.set(newValue, forKey: Key.lastUsed) }
    }

    /// Whether AutoFill lists the items of the account that was used last on a website first. On by
    /// default.
    var preferLastUsedAccount: Bool {
        get { userDefaults.object(forKey: Key.preferLastUsedAccount) as? Bool ?? true }
        set { userDefaults.set(newValue, forKey: Key.preferLastUsedAccount) }
    }

    /// Whether a new login starts at the account that was used last on its website. On by default.
    var rememberSaveAccount: Bool {
        get { userDefaults.object(forKey: Key.rememberSaveAccount) as? Bool ?? true }
        set { userDefaults.set(newValue, forKey: Key.rememberSaveAccount) }
    }

    /// The account used last on each website, the latest at the end: see `MultiwardenSaveAccounts`.
    var saveAccounts: [[String]] {
        get { userDefaults.array(forKey: Key.saveAccounts) as? [[String]] ?? [] }
        set { userDefaults.set(newValue, forKey: Key.saveAccounts) }
    }

    // MARK: Initialization

    /// Creates the settings.
    ///
    /// - Parameter userDefaults: Where the settings are stored.
    ///
    init(userDefaults: UserDefaults) {
        self.userDefaults = userDefaults
    }

    // MARK: Methods

    /// Whether AutoFill suggests the items of an account. It does, unless the user left it out.
    ///
    /// - Parameter userId: The account's user ID, or `nil` if it isn't known.
    ///
    func isSuggested(userId: String?) -> Bool {
        userId.flatMap { accountOptions[$0] }?.isSuggested != false
    }

    /// Changes what is chosen for an account.
    ///
    /// - Parameters:
    ///   - options: The choices.
    ///   - userId: The account's user ID.
    ///
    func setAccountOptions(_ options: MultiwardenAccountOptions, userId: String) {
        let options = options.normalized
        accountOptions[userId] = options == MultiwardenAccountOptions() ? nil : options
    }
}
