// MARK: - MultiwardenSettingsAction

/// Multiwarden: actions handled by the `MultiwardenSettingsProcessor`.
///
enum MultiwardenSettingsAction: Equatable, Sendable {
    /// The Bitwarden version was tapped.
    case basedOnTapped

    /// The URL was opened.
    case clearURL

    /// The hide Premium notices toggle was changed.
    case hidePremiumNoticesChanged(Bool)

    /// The release notes or the version were tapped.
    case releaseNotesTapped

    /// Report an issue was tapped.
    case reportIssueTapped

    /// View on GitHub was tapped.
    case sourceTapped
}
