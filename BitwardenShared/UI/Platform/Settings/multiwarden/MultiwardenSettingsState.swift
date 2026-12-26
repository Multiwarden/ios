import Foundation

// MARK: - MultiwardenSettingsState

/// Multiwarden: the state of the Multiwarden settings page.
///
struct MultiwardenSettingsState: Equatable, Sendable {
    // MARK: Properties

    /// The Bitwarden version this version of Multiwarden is based on.
    var bitwardenVersion = ""

    /// Whether Premium upgrade cards and the Plan row are hidden.
    var isHidePremiumNoticesOn = false

    /// Whether a new login starts at the account that was used last on its website.
    var isRememberSaveAccountOn = true

    /// The URL to open.
    var url: URL?

    /// Multiwarden's version.
    var version = ""
}
