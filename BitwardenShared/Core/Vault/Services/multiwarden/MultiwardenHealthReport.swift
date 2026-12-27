import BitwardenKit
import BitwardenSdk
import Foundation

// MARK: - MultiwardenPasswordRisk

/// Multiwarden: what can be wrong with a password, most serious first.
///
public enum MultiwardenPasswordRisk: CaseIterable, Sendable {
    /// It was found in a data breach.
    case exposed

    /// It is easy to guess.
    case weak

    /// Another login has it too.
    case reused
}

// MARK: - MultiwardenPasswordScore

/// Multiwarden: the result of checking one password. The password itself is not kept.
///
struct MultiwardenPasswordScore: Equatable, Sendable {
    /// Whether it was found in a data breach.
    let isExposed: Bool

    /// Whether it is easy to guess.
    let isWeak: Bool
}

// MARK: - MultiwardenHealthReport

/// Multiwarden: the password health of every unlocked account together.
///
struct MultiwardenHealthReport: Equatable {
    // MARK: Properties

    /// Each login that needs a new password, once, under its most serious risk.
    let atRisk: [MultiwardenPasswordRisk: [MultiwardenOwnedLogin]]

    /// How many logins were checked.
    let totalCount: Int

    // MARK: Initialization

    /// Makes the report. Copies of one login, in one account or several, are duplicates and not
    /// reuse, so a password is reused when different logins have it.
    ///
    /// - Parameter scores: Each login and the result of checking its password.
    ///
    init(scores: [(login: MultiwardenOwnedLogin, score: MultiwardenPasswordScore)]) {
        var users = [String: Set<String>]()
        for (login, _) in scores {
            let identity = login.cipher.multiwardenIdentity.map { "\($0.site)|\($0.username)" }
            users[login.cipher.login?.password ?? "", default: []]
                .insert(identity ?? login.cipher.id ?? "")
        }

        var atRisk = [MultiwardenPasswordRisk: [MultiwardenOwnedLogin]]()
        for (login, score) in scores {
            if score.isExposed {
                atRisk[.exposed, default: []].append(login)
            } else if score.isWeak {
                atRisk[.weak, default: []].append(login)
            } else if users[login.cipher.login?.password ?? "", default: []].count > 1 {
                atRisk[.reused, default: []].append(login)
            }
        }
        self.atRisk = atRisk.mapValues { logins in
            logins.sorted { $0.cipher.name.localizedStandardCompare($1.cipher.name) == .orderedAscending }
        }
        totalCount = scores.count
    }
}

// MARK: - MultiwardenHealthChecker

/// Multiwarden: checks the passwords for Settings → Health, with the same strength and breach
/// checks as Bitwarden's own screens. Only the first five characters of a password's hash leave
/// the device.
///
/// Results are remembered per revision of an item, so a changed item is the only one checked again.
///
@MainActor
final class MultiwardenHealthChecker {
    // MARK: Types

    /// Tells how often a password was found in data breaches.
    typealias BreachCount = @Sendable (_ password: String) async throws -> Int

    /// Tells how strong a password is, from 0 to 4.
    typealias Strength = @Sendable (_ password: String, _ username: String) async throws -> UInt8

    // MARK: Static Properties

    /// The instance that every page uses.
    static let shared = MultiwardenHealthChecker()

    /// How many passwords are checked at the same time.
    private static let maximumChecks = 8

    /// Passwords below this strength are weak, as in Bitwarden's report.
    private static let strongStrength: UInt8 = 3

    // MARK: Properties

    /// The results, by `key(of:)`.
    private var scores = [String: MultiwardenPasswordScore]()

    // MARK: Methods

    /// Checks the passwords of personal logins that are not in the trash.
    ///
    /// - Parameters:
    ///   - logins: Every account's logins.
    ///   - breachCount: Tells how often a password was found in data breaches.
    ///   - strength: Tells how strong a password is.
    /// - Returns: The report.
    ///
    func report(
        for logins: [MultiwardenOwnedLogin],
        breachCount: @escaping BreachCount,
        strength: @escaping Strength,
    ) async throws -> MultiwardenHealthReport {
        let logins = logins.filter { login in
            login.cipher.type == .login
                && login.cipher.organizationId == nil
                && login.cipher.deletedDate == nil
                && login.cipher.login?.password?.isEmpty == false
        }
        let keys = Set(logins.map(key(of:)))
        scores = scores.filter { keys.contains($0.key) }

        let strongStrength = Self.strongStrength
        try await withThrowingTaskGroup(of: (String, MultiwardenPasswordScore).self) { group in
            for (index, login) in logins.filter({ scores[key(of: $0)] == nil }).enumerated() {
                if index >= Self.maximumChecks, let (key, score) = try await group.next() {
                    scores[key] = score
                }
                let loginKey = key(of: login)
                let password = login.cipher.login?.password ?? ""
                let username = login.cipher.login?.username ?? ""
                group.addTask {
                    let isWeak = try await strength(password, username) < strongStrength
                    let isExposed = try await breachCount(password) > 0
                    return (loginKey, MultiwardenPasswordScore(isExposed: isExposed, isWeak: isWeak))
                }
            }
            while let (key, score) = try await group.next() {
                scores[key] = score
            }
        }

        return MultiwardenHealthReport(scores: logins.compactMap { login in
            scores[key(of: login)].map { (login: login, score: $0) }
        })
    }

    // MARK: Private Methods

    /// What identifies a result. An item's revision date moves whenever it is saved, so this
    /// changes with its password.
    ///
    private func key(of login: MultiwardenOwnedLogin) -> String {
        let revision = login.cipher.revisionDate.timeIntervalSince1970
        return "\(login.account.scope.userId)|\(login.cipher.id ?? "")|\(revision)"
    }
}
