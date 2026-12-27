import BitwardenResources
import Foundation

// MARK: - MultiwardenStrings

/// Multiwarden: the texts that only exist in Multiwarden.
///
/// Each text has the key and the English of the browser extension
/// (`apps/browser/src/_locales/en/messages.json` in multiwarden/clients), so that every platform
/// says the same thing. The translations are imported from that repository's
/// `multiwarden/locales/` into `BitwardenResources/Localizations/*.lproj/Multiwarden.strings` by
/// `multiwarden/scripts/import-translations.mjs`, which also checks the English. There is no
/// English file: SwiftGen would rename all of Bitwarden's `Localizations` for a second table.
///
enum MultiwardenStrings {
    // MARK: Accounts

    static var chooseVault: String { text("multiwardenChooseVault", "Save to which vault?") }
    static var chooseVaultDescription: String {
        text("multiwardenChooseVaultDesc", "Choose the account this item is saved in.")
    }

    static var combined: String { text("multiwardenCombined", "Combined") }
    static var combinedDescription: String { text("multiwardenCombinedDesc", "All unlocked accounts together") }
    static var saveToAccount: String { text("multiwardenSaveToAccount", "Save to account") }
    static var vault: String { text("multiwardenVault", "Vault:") }

    // MARK: Sorting

    static var sortCreated: String { text("multiwardenSortCreated", "Recently added") }
    static var sortItems: String { text("multiwardenSortItems", "Sort items") }
    static var sortLastUsed: String { text("multiwardenSortLastUsed", "Recently used") }
    static var sortModified: String { text("multiwardenSortModified", "Recently modified") }
    static var sortName: String { text("multiwardenSortName", "Name") }

    // MARK: Settings

    static var aboutSection: String { text("multiwardenAboutSection", "About Multiwarden") }
    static var accountsSection: String { text("multiwardenAccountsSection", "Accounts") }
    static var basedOn: String { text("multiwardenBasedOn", "Based on Bitwarden") }
    static var hidePremiumNotices: String { text("multiwardenHidePremiumNotices", "Hide Premium notices") }
    static var hidePremiumNoticesHint: String {
        text("multiwardenHidePremiumNoticesHint", "Hides Premium upgrade banners, spotlights and badges.")
    }

    static var interfaceSection: String { text("multiwardenInterfaceSection", "Interface") }
    static var releaseNotes: String { text("multiwardenReleaseNotes", "Release notes") }
    static var rememberSaveAccount: String {
        text("multiwardenRememberSaveAccount", "Remember which account to save to")
    }

    static var rememberSaveAccountHint: String {
        text(
            "multiwardenRememberSaveAccountHint",
            "When you save a new login, Multiwarden picks the account you used last time on that website. "
                + "You can always choose a different one.",
        )
    }

    static var reportIssue: String { text("multiwardenReportIssue", "Report an issue") }
    static var version: String { text("multiwardenVersion", "Version") }
    static var viewOnGitHub: String { text("multiwardenViewOnGithub", "View on GitHub") }

    // MARK: iOS only

    /// Like `multiwardenAbout` (extension) and `multiwardenAboutDesktop` (desktop).
    static let aboutIOS = "Multiwarden is an unofficial, open-source fork of the Bitwarden iOS app. "
        + "It is not affiliated with Bitwarden, Inc."

    /// The name of the settings page. A name, so it is not translated.
    static let settingsTitle = "Multiwarden"

    // MARK: Private Methods

    /// Looks up a text in the app's language.
    ///
    /// - Parameters:
    ///   - key: The browser extension's key.
    ///   - english: The English text, also used where there is no translation. Values go where it
    ///     has `%1$@`, `%2$@` and so on.
    ///   - arguments: The values.
    /// - Returns: The text to show.
    ///
    private static func text(_ key: String, _ english: String, _ arguments: String...) -> String {
        let format = Resources.localizationFunction(key: key, table: "Multiwarden", fallbackValue: english)
        return arguments.isEmpty ? format : String(format: format, arguments: arguments)
    }
}
