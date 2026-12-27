import BitwardenKit
import SwiftUI

// MARK: - MultiwardenAccount

/// Multiwarden: an unlocked account as shown next to its items.
///
struct MultiwardenAccount: Equatable, Sendable {
    // MARK: Properties

    /// The avatar's colour, the same as in the account switcher.
    let color: Color

    /// Whether the account has Premium, its own or an organization's.
    var hasPremium = false

    /// The avatar's initials.
    let initials: String?

    /// Acts for this account.
    let scope: MultiwardenAccountScope
}

extension MultiwardenAccount {
    /// Makes the label of an account.
    ///
    /// - Parameters:
    ///   - account: The account.
    ///   - isActiveAccount: Whether it is Bitwarden's active account.
    ///   - isNameShared: Whether another account has the same name, so that more is needed to tell
    ///     them apart: the email address with the user's own name, or else the server.
    ///   - settings: The user's own names for accounts.
    ///
    init(
        account: Account,
        isActiveAccount: Bool,
        isNameShared: Bool = false,
        settings: MultiwardenSettings = .shared,
    ) {
        let urls = account.settings.environmentUrls ?? .defaultUS
        let options = settings.accountOptions[account.profile.userId]
        var name = options?.name ?? account.profile.email
        if isNameShared, let detail = options?.name == nil ? urls.webVaultHost : account.profile.email {
            name += " (\(detail))"
        }
        self.init(
            color: account.profile.avatarColor.map { Color(hex: $0) } ?? account.profile.userId.hashColor,
            initials: options?.initials ?? account.initials(),
            scope: MultiwardenAccountScope(
                environmentURLs: urls,
                isActiveAccount: isActiveAccount,
                name: name,
                userId: account.profile.userId,
            ),
        )
    }
}
