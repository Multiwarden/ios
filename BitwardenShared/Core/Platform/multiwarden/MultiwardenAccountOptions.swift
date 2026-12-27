import BitwardenKit
import Foundation

// MARK: - MultiwardenAccountOptions

/// Multiwarden: what the user chose for one account. It is stored on this device only, and kept when
/// the account logs out.
///
struct MultiwardenAccountOptions: Codable, Equatable {
    // MARK: Static Properties

    /// The longest name an account can have.
    static let maxNameLength = 40

    // MARK: Properties

    /// Whether AutoFill suggests the account's items.
    var isSuggested = true

    /// The user's own name for the account, or `nil` to show its email address.
    var name: String?

    // MARK: Computed Properties

    /// The initials of the user's own name, for the account's avatar.
    var initials: String? {
        guard let words = name?.split(whereSeparator: \.isWhitespace), let first = words.first else { return nil }
        let initials = words.count == 1 ? String(first.prefix(2)) : words.prefix(2).map { $0.prefix(1) }.joined()
        return initials.uppercased()
    }

    /// These options with a name that can be shown: trimmed, not too long and not empty.
    var normalized: MultiwardenAccountOptions {
        var options = self
        options.name = name?.trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(Self.maxNameLength)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty
        return options
    }
}

// MARK: - ProfileSwitcherItem

extension ProfileSwitcherItem {
    /// What the account is called: the user's own name for it, or its email address.
    var multiwardenLabel: String {
        multiwardenName ?? email
    }
}
