import BitwardenKit
import Foundation

// MARK: - MultiwardenHealthSection

/// Multiwarden: a list that the overview of Settings → Health opens.
///
public enum MultiwardenHealthSection: Equatable, Hashable, Sendable {
    /// Duplicate logins.
    case duplicates

    /// The logins with a password at risk.
    case passwords(MultiwardenPasswordRisk)

    /// The name of the list.
    var title: String {
        switch self {
        case .duplicates:
            MultiwardenStrings.duplicates
        case .passwords(.exposed):
            MultiwardenStrings.exposedPasswords
        case .passwords(.reused):
            MultiwardenStrings.reusedPasswords
        case .passwords(.weak):
            MultiwardenStrings.weakPasswords
        }
    }
}

// MARK: - MultiwardenHealthState

/// Multiwarden: the state of Settings → Health and its lists.
///
struct MultiwardenHealthState: Equatable, Sendable {
    // MARK: Types

    /// Logins for the same website and username.
    struct Group: Equatable, Identifiable, Sendable {
        /// The accounts that the group is listed under: the one it is merged in, or else all that
        /// have a copy.
        let accounts: [MultiwardenAccount]

        /// What identifies the group.
        let id: String

        /// The logins, most recently changed first.
        let items: [Item]

        /// Why the group can't be merged, or `nil` when it can.
        let reason: String?

        /// The website.
        let site: String

        /// The username.
        let username: String
    }

    /// A login in a list.
    struct Item: Equatable, Identifiable, Sendable {
        /// The account it is in.
        let account: MultiwardenAccount

        /// The username, or when it was changed.
        let details: String

        /// The item's ID.
        let id: String

        /// The item's name.
        let name: String

        /// What a merge does with it, if anything.
        var outcome: Outcome?
    }

    /// What a merge does with an item.
    enum Outcome: Equatable, Sendable {
        /// It stays.
        case keep

        /// It moves to the trash.
        case trash
    }

    /// The password check.
    enum Passwords: Equatable, Sendable {
        /// The passwords were checked.
        case checked(atRisk: [MultiwardenPasswordRisk: [Item]], totalCount: Int)

        /// The passwords are being checked for the first time.
        case checking

        /// The passwords could not be checked.
        case failed
    }

    // MARK: Properties

    /// The unlocked accounts.
    var accounts = [MultiwardenAccount]()

    /// Whether the vaults are still being read.
    var isLoading = true

    /// The duplicates that are left to the user.
    var manualGroups = [Group]()

    /// The IDs of the duplicates whose copies are shown.
    var openGroupIds = Set<String>()

    /// The password check.
    var passwords = Passwords.checking

    /// The duplicates that can be merged.
    var readyGroups = [Group]()

    /// The list that is shown, or `nil` for the overview.
    var section: MultiwardenHealthSection?

    /// A message at the bottom of the page.
    var toast: Toast?

    // MARK: Computed Properties

    /// How many logins exist more than once.
    var duplicateCount: Int {
        readyGroups.count + manualGroups.count
    }

    // MARK: Methods

    /// The accounts to label something with: none when only one account is unlocked.
    ///
    /// - Parameter accounts: The accounts it is in.
    ///
    func badges(for accounts: [MultiwardenAccount]) -> [MultiwardenAccount] {
        self.accounts.count > 1 ? accounts : []
    }

    /// The duplicates that can be merged in an account.
    ///
    /// - Parameter account: The account.
    ///
    func readyGroups(in account: MultiwardenAccount) -> [Group] {
        readyGroups.filter { $0.accounts.contains(account) }
    }
}
