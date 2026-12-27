import BitwardenResources
import Foundation

// MARK: - MultiwardenStrings

/// Multiwarden: the texts that only exist in Multiwarden.
///
/// Each text has the key and the English of the browser extension
/// (`apps/browser/src/_locales/en/messages.json` in multiwarden/clients), so that every platform
/// says the same thing. A key after "bitwarden:" is one of the extension's own texts, translated
/// by Bitwarden. The other translations are imported from that repository's
/// `multiwarden/locales/` into `BitwardenResources/Localizations/*.lproj/Multiwarden.strings` by
/// `multiwarden/scripts/import-translations.mjs`, which also checks the English. There is no
/// English file: SwiftGen would rename all of Bitwarden's `Localizations` for a second table.
///
enum MultiwardenStrings {
    // MARK: Accounts

    static var accountAutofill: String {
        text("multiwardenAccountAutofill", "Suggest this account's items on websites")
    }

    static var accountAutofillHint: String {
        text("multiwardenAccountAutofillHint", "When off, you can still find its items in the vault.")
    }

    static var accountName: String { text("multiwardenAccountName", "Your name for this account") }
    static var accountNameHint: String {
        text("multiwardenAccountNameHint", "Shown instead of the email address, only on this device.")
    }

    static var chooseVault: String { text("multiwardenChooseVault", "Save to which vault?") }
    static var chooseVaultDescription: String {
        text("multiwardenChooseVaultDesc", "Choose the account this item is saved in.")
    }

    static var combined: String { text("multiwardenCombined", "Combined") }
    static var combinedDescription: String { text("multiwardenCombinedDesc", "All unlocked accounts together") }
    static var preferLastAccount: String {
        text("multiwardenPreferLastAccount", "Suggest the last used account first")
    }

    static var preferLastAccountHint: String {
        text(
            "multiwardenPreferLastAccountHint",
            "On each website, items from the account you last used there come first.",
        )
    }

    static var saveToAccount: String { text("multiwardenSaveToAccount", "Save to account") }
    static var transfer: String { text("multiwardenTransfer", "Copy or move to account") }
    static var transferBusy: String { text("multiwardenTransferBusy", "Keep this window open until it's done.") }
    static var transferCopyOnly: String {
        text(
            "multiwardenTransferCopyOnly",
            "This item belongs to an organization, so it can only be copied. Passkeys and attachments go along.",
        )
    }

    static var transferDescription: String {
        text(
            "multiwardenTransferDesc",
            "Passkeys and attachments go along, folders don't. When you move an item, the original goes to the "
                + "trash once the copy is complete.",
        )
    }

    static var transferNotAllowed: String {
        text("multiwardenTransferNotAllowed", "An organization's rules don't allow copying this item.")
    }

    static var vault: String { text("multiwardenVault", "Vault:") }

    // MARK: Health

    static var checkByHand: String { text("multiwardenCheckByHand", "Check by hand") }
    static var cleanUp: String { text("multiwardenCleanUp", "Clean-up") }
    static var duplicates: String { text("multiwardenDuplicates", "Duplicates") }
    static var duplicatesDescription: String { text("multiwardenDuplicatesDesc", "Same website and username") }
    static var duplicatesHint: String {
        text(
            "multiwardenDuplicatesHint",
            "Logins for the same website and username. Merge keeps the newest copy, adds the other "
                + "copies' websites to it and moves the other copies in the same account to the trash.",
        )
    }

    static var exposedPasswords: String { text("bitwarden:exposedPasswordsTitle", "Exposed passwords") }
    static var exposedPasswordsDescription: String {
        text(
            "bitwarden:exposedPasswordsDescription",
            "Passwords for these logins were exposed in data breaches. Change them immediately to "
                + "protect your accounts.",
        )
    }

    static var exposedPasswordsNone: String {
        text("bitwarden:exposedPasswordsNoneDesc", "None of your passwords were found in data breaches")
    }

    static var health: String { text("bitwarden:health", "Health") }
    static var healthScanFailed: String { text("bitwarden:healthScanFailed", "Something went wrong") }
    static var healthScanFailedDescription: String {
        text("bitwarden:healthScanFailedDescription", "Your vault scan didn't complete due to an unexpected error.")
    }

    static var keep: String { text("multiwardenKeep", "Keep") }
    static var merge: String { text("multiwardenMerge", "Merge") }
    static var mergeTitle: String { text("multiwardenMergeTitle", "Merge duplicates?") }
    static var noDuplicates: String { text("multiwardenNoDuplicates", "No duplicate logins found") }
    static var noDuplicatesDescription: String { text("multiwardenNoDuplicatesDesc", "Every login is saved once") }
    static var readyToMerge: String { text("multiwardenReadyToMerge", "Ready to merge") }
    static var reusedPasswords: String { text("bitwarden:reusedPasswordsTitle", "Reused passwords") }
    static var reusedPasswordsDescription: String {
        text(
            "bitwarden:reusedPasswordsDescription",
            "These logins have a reused password. Create a unique password for each account to prevent "
                + "someone accessing multiple accounts with one password.",
        )
    }

    static var reusedPasswordsNone: String {
        text("bitwarden:reusedPasswordsNoneDesc", "All your passwords are unique")
    }

    static var scanningVault: String { text("bitwarden:scanningYourVault", "Scanning your vault") }
    static var toTrash: String { text("multiwardenToTrash", "To trash") }
    static var vaultIsHealthy: String { text("bitwarden:yourVaultIsHealthy", "Your vault is healthy") }
    static var weakPasswords: String { text("bitwarden:weakPasswordsTitle", "Weak passwords") }
    static var weakPasswordsDescription: String {
        text(
            "bitwarden:weakPasswordsDescription",
            "These passwords can be easily guessed because they are too short or simple. Strengthen them "
                + "by making them more complex.",
        )
    }

    static var weakPasswordsNone: String { text("bitwarden:weakPasswordsNoneDesc", "All your passwords are strong") }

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

    // MARK: Texts With Values

    static func changed(_ date: String) -> String {
        text("multiwardenChanged", "Changed %1$@", date)
    }

    static func copies(_ count: Int) -> String {
        text("multiwardenCopies", "%1$@ copies", "\(count)")
    }

    static func healthAccounts(_ count: Int) -> String {
        text("multiwardenHealthAccounts", "Across your %1$@ unlocked accounts", "\(count)")
    }

    static func mergeAll(_ count: Int) -> String {
        text("multiwardenMergeAll", "Merge all (%1$@)", "\(count)")
    }

    static func mergeAllConfirm(_ count: Int) -> String {
        text(
            "multiwardenMergeAllConfirm",
            "The newest copy of each login is kept, with every website. %1$@ other copies move to the trash, "
                + "where you can restore them for 30 days.",
            "\(count)",
        )
    }

    static func mergeConfirm(name: String, count: Int) -> String {
        text(
            "multiwardenMergeConfirm",
            "\"%1$@\" is kept, with every website. %2$@ other copies move to the trash, "
                + "where you can restore them for 30 days.",
            name,
            "\(count)",
        )
    }

    static func merged(_ count: Int) -> String {
        text("multiwardenMerged", "Merged. %1$@ copies moved to the trash.", "\(count)")
    }

    static func passwordChanged(_ date: String) -> String {
        text("multiwardenPasswordChanged", "Password changed %1$@", date)
    }

    static func passwordsNeedFixing(_ count: Int, of totalCount: Int) -> String {
        text("bitwarden:passwordsNeedFixing", "%1$@ of %2$@ passwords need fixing", "\(count)", "\(totalCount)")
    }

    static func reason(_ reason: MultiwardenManualReason) -> String {
        switch reason {
        case .accounts:
            text("multiwardenReasonAccounts", "Saved in different accounts")
        case .details:
            text("multiwardenReasonDetails", "A copy has details the others don't have")
        case .organization:
            text("multiwardenReasonOrganization", "A copy belongs to an organization")
        case .password:
            text("multiwardenReasonPassword", "The copies have different passwords")
        }
    }

    static func transferResult(_ result: MultiwardenTransfer.Result, account: String) -> String {
        switch result {
        case .copied:
            text("multiwardenTransferCopied", "Item copied to %1$@", account)
        case .failed:
            text("multiwardenTransferFailed", "The item could not be copied. The original has not changed.")
        case .failedWithLeftover:
            text(
                "multiwardenTransferLeftover",
                "The copy in %1$@ is incomplete, so delete it. The original has not changed.",
                account,
            )
        case .moved:
            text("multiwardenTransferMoved", "Item moved to %1$@", account)
        case .originalKept:
            text(
                "multiwardenTransferOriginalKept",
                "Item copied to %1$@, but the original is still in its account.",
                account,
            )
        }
    }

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
