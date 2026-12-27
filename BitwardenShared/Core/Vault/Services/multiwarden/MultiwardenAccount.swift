import BitwardenKit
import SwiftUI

// MARK: - MultiwardenAccount

/// Multiwarden: an unlocked account as shown next to its items.
///
struct MultiwardenAccount: Equatable, Sendable {
    // MARK: Properties

    /// The avatar's colour, the same as in the account switcher.
    let color: Color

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
    ///   - showsServer: Whether its name includes the server, because another account has the same
    ///     email address.
    ///
    init(account: Account, isActiveAccount: Bool, showsServer: Bool = false) {
        let urls = account.settings.environmentUrls ?? .defaultUS
        var name = account.profile.email
        if showsServer, let host = urls.webVaultHost {
            name += " (\(host))"
        }
        self.init(
            color: account.profile.avatarColor.map { Color(hex: $0) } ?? account.profile.userId.hashColor,
            initials: account.initials(),
            scope: MultiwardenAccountScope(
                environmentURLs: urls,
                isActiveAccount: isActiveAccount,
                name: name,
                userId: account.profile.userId,
            ),
        )
    }
}
