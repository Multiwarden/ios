// MARK: - MultiwardenAccountChoosing

/// Multiwarden: a screen's processor that lets the user choose the account the screen acts for.
///
@MainActor
public protocol MultiwardenAccountChoosing: AnyObject {
    /// The account the user chose, or `nil` for the one the screen was opened for.
    var multiwardenChosenScope: MultiwardenAccountScope? { get }
}
