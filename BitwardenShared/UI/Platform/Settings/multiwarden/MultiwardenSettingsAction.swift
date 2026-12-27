// MARK: - MultiwardenSettingsAction

/// Multiwarden: actions handled by the `MultiwardenSettingsProcessor`.
///
enum MultiwardenSettingsAction: Equatable, Sendable {
    /// The user's own name for an account was changed.
    case accountNameChanged(String, userId: String)

    /// The toggle to suggest an account's items was changed.
    case accountSuggestedChanged(Bool, userId: String)

    /// The Bitwarden version was tapped.
    case basedOnTapped

    /// The URL was opened.
    case clearURL

    /// The page was closed.
    case disappeared

    /// The hide Premium notices toggle was changed.
    case hidePremiumNoticesChanged(Bool)

    /// The suggest the last used account first toggle was changed.
    case preferLastUsedAccountChanged(Bool)

    /// The release notes or the version were tapped.
    case releaseNotesTapped

    /// The remember which account to save to toggle was changed.
    case rememberSaveAccountChanged(Bool)

    /// Report an issue was tapped.
    case reportIssueTapped

    /// View on GitHub was tapped.
    case sourceTapped
}

// MARK: - MultiwardenSettingsEffect

/// Multiwarden: effects performed by the `MultiwardenSettingsProcessor`.
///
enum MultiwardenSettingsEffect: Equatable, Sendable {
    /// The page appeared.
    case appeared
}
