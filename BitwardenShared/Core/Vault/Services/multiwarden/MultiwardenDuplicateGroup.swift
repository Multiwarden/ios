import BitwardenKit
import BitwardenSdk
import Foundation

// MARK: - MultiwardenOwnedLogin

/// Multiwarden: a decrypted login and the account it belongs to.
///
struct MultiwardenOwnedLogin: Equatable {
    /// The account.
    let account: MultiwardenAccount

    /// The login.
    let cipher: CipherView

    /// Whether a merge may change or remove it: not when it is an organization's.
    var isMergeable: Bool {
        cipher.organizationId == nil && cipher.edit
    }
}

// MARK: - MultiwardenMergePlan

/// Multiwarden: how to merge a `MultiwardenDuplicateGroup`.
///
struct MultiwardenMergePlan: Equatable {
    /// The copy that stays: the most recently changed one in its account.
    let keep: MultiwardenOwnedLogin

    /// The copies that move to the trash, all in the kept copy's account.
    let remove: [MultiwardenOwnedLogin]

    /// The kept copy after the merge.
    var merged: CipherView {
        keep.cipher.multiwardenMerged(with: remove.map(\.cipher))
    }
}

// MARK: - MultiwardenManualReason

/// Multiwarden: why a `MultiwardenDuplicateGroup` can't be merged and is left to the user.
///
enum MultiwardenManualReason: Equatable {
    /// The copies are in different accounts.
    case accounts

    /// A copy has something that would be lost.
    case details

    /// A copy belongs to an organization.
    case organization

    /// The copies have different passwords.
    case password
}

// MARK: - MultiwardenDuplicateGroup

/// Multiwarden: logins for the same website and username, across accounts.
///
struct MultiwardenDuplicateGroup: Equatable {
    // MARK: Properties

    /// The website.
    let site: String

    /// The username.
    let username: String

    /// The logins, most recently changed first.
    let logins: [MultiwardenOwnedLogin]

    // MARK: Computed Properties

    /// What identifies the group on the page.
    var key: String {
        "\(site)|\(username.lowercased())"
    }

    /// Why the group, which has no `mergePlan`, is left to the user.
    var manualReason: MultiwardenManualReason {
        let passwords = Set(logins.compactMap(\.cipher.login?.password).filter { !$0.isEmpty })
        if passwords.count > 1 {
            return .password
        }
        if Set(logins.map(\.account.scope.userId)).count > 1 {
            return .accounts
        }
        return logins.allSatisfy(\.isMergeable) ? .details : .organization
    }

    /// How to merge the group, or `nil` when there is nothing to merge. Only copies in one account
    /// are merged, and copies in an organization are left alone.
    ///
    /// A copy never moves to the trash when that would lose something: a different password, a
    /// passkey, an authenticator key, notes, custom fields, attachments or an earlier password. What
    /// the kept copy can take over (websites, the folder, favorite and the master password prompt)
    /// doesn't stand in the way: see `MultiwardenMergePlan.merged`. The date an item was
    /// changed says nothing about which password is the current one, since editing a note moves
    /// it too.
    var mergePlan: MultiwardenMergePlan? {
        var seenUserIds = Set<String>()
        for keep in logins where keep.isMergeable {
            let userId = keep.account.scope.userId
            // The logins are sorted, so an account's first one is its most recently changed.
            guard seenUserIds.insert(userId).inserted else { continue }
            let remove = logins.filter { login in
                login != keep
                    && login.isMergeable
                    && login.account.scope.userId == userId
                    && login.cipher.hasNothingToLose(to: keep.cipher)
            }
            if !remove.isEmpty {
                return MultiwardenMergePlan(keep: keep, remove: remove)
            }
        }
        return nil
    }

    // MARK: Static Methods

    /// Finds the logins that exist more than once, by website and username.
    ///
    /// - Parameter logins: Every account's logins.
    /// - Returns: The groups, by website and username.
    ///
    static func find(in logins: [MultiwardenOwnedLogin]) -> [MultiwardenDuplicateGroup] {
        let active = logins.filter { $0.cipher.type == .login && !$0.cipher.isHidden }
        return Dictionary(grouping: active, by: \.cipher.multiwardenIdentity)
            .compactMap { identity, logins -> MultiwardenDuplicateGroup? in
                guard let identity, logins.count > 1 else { return nil }
                return MultiwardenDuplicateGroup(
                    site: identity.site,
                    username: logins[0].cipher.login?.username?.trimmed ?? identity.username,
                    logins: logins.sorted { $0.cipher.revisionDate > $1.cipher.revisionDate },
                )
            }
            .sorted { ($0.site, $0.username.lowercased()) < ($1.site, $1.username.lowercased()) }
    }
}

// MARK: - MultiwardenLoginIdentity

/// Multiwarden: what makes two logins copies of each other.
///
struct MultiwardenLoginIdentity: Hashable {
    /// The website, see `CipherView.multiwardenIdentity`.
    let site: String

    /// The username, in lowercase.
    let username: String
}

// MARK: - CipherView

extension CipherView {
    /// The website and username of a login, or `nil` when it lacks one of them.
    var multiwardenIdentity: MultiwardenLoginIdentity? {
        guard let site = multiwardenSite,
              let username = login?.username?.trimmed.lowercased(), !username.isEmpty else { return nil }
        return MultiwardenLoginIdentity(site: site, username: username)
    }

    /// The host of the first website, without "www.". A port other than the scheme's own is part
    /// of it: on a home server or router, every port is another service.
    private var multiwardenSite: String? {
        guard let uri = login?.uris?.first?.uri?.trimmed,
              let components = URLComponents(string: uri.contains("://") ? uri : "http://\(uri)"),
              var site = components.host?.lowercased(), !site.isEmpty else { return nil }
        if site.hasPrefix("www.") {
            site.removeFirst(4)
        }
        let usualPort = components.scheme?.lowercased() == "https" ? 443 : 80
        if let port = components.port, port != usualPort {
            site += ":\(port)"
        }
        return site
    }

    /// This copy with what the removed copies add to it: their websites, how those are matched, and
    /// the folder, favorite and master password prompt if this copy doesn't have them.
    ///
    /// - Parameter removed: The copies that move to the trash.
    ///
    fileprivate func multiwardenMerged(with removed: [CipherView]) -> CipherView {
        guard let login else { return self }
        var uris = login.uris ?? []
        for uri in removed.flatMap({ $0.login?.uris ?? [] }) {
            guard let address = uri.uri?.trimmed, !address.isEmpty else { continue }
            guard let index = uris.firstIndex(where: {
                $0.uri?.trimmed.lowercased() == address.lowercased()
            }) else {
                uris.append(LoginUriView(uri: address, match: uri.match, uriChecksum: nil))
                continue
            }
            // This copy's own setting wins.
            if uris[index].match == nil, let match = uri.match {
                uris[index] = LoginUriView(uri: uris[index].uri, match: match, uriChecksum: uris[index].uriChecksum)
            }
        }
        return multiwardenUpdate(
            favorite: favorite || removed.contains(where: \.favorite),
            folderId: folderId ?? removed.lazy.compactMap(\.folderId).first,
            reprompt: removed.contains { $0.reprompt == .password } ? .password : reprompt,
            uris: uris,
        )
    }

    /// Whether this copy has nothing that would be lost if it is merged into the other one.
    ///
    fileprivate func hasNothingToLose(to other: CipherView) -> Bool {
        let password = login?.password ?? ""
        let otherFields = other.fields ?? []
        let otherPasswords = (other.passwordHistory ?? []).map(\.password) + [other.login?.password ?? ""]
        return (password.isEmpty || password == other.login?.password)
            && login?.fido2Credentials?.isEmpty != false
            && attachments?.isEmpty != false
            && Self.isBlank(login?.totp, orEqualTo: other.login?.totp)
            && Self.isBlank(notes, orEqualTo: other.notes)
            && (fields ?? []).allSatisfy(otherFields.contains)
            && (passwordHistory ?? []).allSatisfy { otherPasswords.contains($0.password) }
    }

    /// Whether a text is missing, blank or the same as another one.
    ///
    private static func isBlank(_ text: String?, orEqualTo other: String?) -> Bool {
        let text = text?.trimmed ?? ""
        return text.isEmpty || text == other?.trimmed
    }
}

// MARK: - String

private extension String {
    /// The text without white space around it.
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
