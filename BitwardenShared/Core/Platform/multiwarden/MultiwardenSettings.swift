import BitwardenKit
import Foundation

// MARK: - MultiwardenSettings

/// Multiwarden: the settings that only exist in Multiwarden (Settings → Multiwarden). They are the
/// same for every account on the device, and the app's extensions read them too.
///
final class MultiwardenSettings {
    // MARK: Types

    /// The keys the settings are stored under.
    private enum Key {
        static let hidePremiumNotices = "multiwarden_hide_premium_notices"
    }

    // MARK: Static Properties

    /// The settings the app and its extensions use.
    nonisolated(unsafe) static let shared = MultiwardenSettings(
        userDefaults: UserDefaults(suiteName: Bundle.main.groupIdentifier) ?? .standard,
    )

    // MARK: Properties

    /// Where the settings are stored.
    private let userDefaults: UserDefaults

    /// Whether Premium upgrade cards and the Plan row are hidden. Off by default.
    var hidePremiumNotices: Bool {
        get { userDefaults.bool(forKey: Key.hidePremiumNotices) }
        set { userDefaults.set(newValue, forKey: Key.hidePremiumNotices) }
    }

    // MARK: Initialization

    /// Creates the settings.
    ///
    /// - Parameter userDefaults: Where the settings are stored.
    ///
    init(userDefaults: UserDefaults) {
        self.userDefaults = userDefaults
    }
}
