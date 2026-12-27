import BitwardenKit

// MARK: - MultiwardenHealthAction

/// Multiwarden: actions handled by the `MultiwardenHealthProcessor`.
///
enum MultiwardenHealthAction: Equatable, Sendable {
    /// A duplicate was tapped, which shows or hides its copies.
    case groupTapped(id: String)

    /// An item was tapped.
    case itemTapped(MultiwardenHealthState.Item)

    /// Merge all was tapped.
    case mergeAllTapped

    /// The merge button of a duplicate was tapped.
    case mergeTapped(groupId: String)

    /// A row of the overview was tapped.
    case sectionTapped(MultiwardenHealthSection)

    /// The toast was shown or hidden.
    case toastShown(Toast?)
}

// MARK: - MultiwardenHealthEffect

/// Multiwarden: effects handled by the `MultiwardenHealthProcessor`.
///
enum MultiwardenHealthEffect: Equatable, Sendable {
    /// Keep the page up to date.
    case streamLogins

    /// Try again was tapped.
    case tryAgainTapped
}
