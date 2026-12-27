import Foundation

// MARK: - MultiwardenLastUsed

/// Multiwarden: remembers on this device when items were last used, for the "Recently used" order.
/// Bitwarden's iOS app doesn't keep this. Only item IDs and times are stored.
///
struct MultiwardenLastUsed {
    // MARK: Static Properties

    /// How many items are remembered.
    static let maxItems = 1000

    // MARK: Properties

    /// Where the times are stored.
    var settings = MultiwardenSettings.shared

    // MARK: Methods

    /// Remembers that an item is used, from the events Bitwarden keeps for organizations.
    ///
    /// - Parameters:
    ///   - eventType: What happened.
    ///   - cipherId: The item's ID.
    ///   - date: When it happened.
    ///
    func received(_ eventType: EventType, cipherId: String?, date: Date) {
        guard let cipherId else { return }
        switch eventType {
        case .cipherClientAutofilled,
             .cipherClientCopiedCardCode,
             .cipherClientCopiedHiddenField,
             .cipherClientCopiedPassword,
             .cipherClientViewed:
            var lastUsed = settings.lastUsed
            lastUsed[cipherId] = date.timeIntervalSince1970
            if lastUsed.count > Self.maxItems, let oldest = lastUsed.min(by: { $0.value < $1.value }) {
                lastUsed[oldest.key] = nil
            }
            settings.lastUsed = lastUsed
        default:
            break
        }
    }
}
