import BitwardenKit
import CryptoKit
import Foundation

// MARK: - MultiwardenSaveAccounts

/// Multiwarden: remembers which account a new login or passkey for a website was last saved in, so
/// that the next one starts there. Does nothing while "Remember which account to save to" is off.
///
/// Websites are stored as SHA-256 hashes, so there is no readable list of the ones you use.
///
struct MultiwardenSaveAccounts {
    // MARK: Static Properties

    /// How many websites are remembered.
    static let maxSites = 1000

    // MARK: Properties

    /// Where the accounts are stored.
    let settings: MultiwardenSettings

    // MARK: Methods

    /// The account last used on a website.
    ///
    /// - Parameter uri: The website.
    /// - Returns: The account's user ID, or `nil` if there is none.
    ///
    func userId(for uri: String?) -> String? {
        guard settings.rememberSaveAccount, let site = Self.siteKey(uri) else { return nil }
        return settings.saveAccounts.last { $0.count == 2 && $0[0] == site }?[1]
    }

    /// Remembers which account was used on a website.
    ///
    /// - Parameters:
    ///   - userId: The account's user ID.
    ///   - uri: The website.
    ///   - knownUserIds: The accounts on this device. What is remembered for others is dropped.
    ///
    func remember(userId: String, for uri: String?, knownUserIds: Set<String>) {
        guard settings.rememberSaveAccount, let site = Self.siteKey(uri) else { return }
        let others = settings.saveAccounts.filter { entry in
            entry.count == 2 && entry[0] != site && knownUserIds.contains(entry[1])
        }
        settings.saveAccounts = Array((others + [[site, userId]]).suffix(Self.maxSites))
    }

    // MARK: Private Methods

    /// The hash a website is stored under: that of its domain, or of its host if it has none.
    ///
    private static func siteKey(_ uri: String?) -> String? {
        guard let uri = uri?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !uri.isEmpty else {
            return nil
        }
        var site = uri
        if !uri.contains("://") || uri.hasPrefix("http") {
            guard let url = URL(string: uri.contains("://") ? uri : "https://\(uri)"),
                  let domain = DomainName.parseBaseDomain(url: url) ?? url.host else {
                return nil
            }
            site = domain
        }
        return SHA256.hash(data: Data(site.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
