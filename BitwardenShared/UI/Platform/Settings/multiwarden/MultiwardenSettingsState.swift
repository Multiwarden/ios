import Foundation

// MARK: - MultiwardenSettingsState

/// Multiwarden: the state of the Multiwarden settings page.
///
struct MultiwardenSettingsState: Equatable, Sendable {
    // MARK: Types

    /// An account and what is chosen for it.
    struct Account: Equatable, Identifiable, Sendable {
        /// The account's email address, with its server if another account has the same address.
        let email: String

        /// The account's user ID.
        let id: String

        /// Whether AutoFill suggests its items.
        var isSuggested = true

        /// The user's own name for it, as typed.
        var name = ""
    }

    // MARK: Properties

    /// The accounts on this device.
    var accounts = [Account]()

    /// The Bitwarden version this version of Multiwarden is based on.
    var bitwardenVersion = ""

    /// Whether Premium upgrade cards and the Plan row are hidden.
    var isHidePremiumNoticesOn = false

    /// Whether AutoFill lists the items of the account that was used last on a website first.
    var isPreferLastUsedAccountOn = true

    /// Whether a new login starts at the account that was used last on its website.
    var isRememberSaveAccountOn = true

    /// The URL to open.
    var url: URL?

    /// Multiwarden's version.
    var version = ""
}
