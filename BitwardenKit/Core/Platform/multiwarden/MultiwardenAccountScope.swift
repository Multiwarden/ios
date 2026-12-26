import Foundation

// MARK: - MultiwardenAccountScope

/// Multiwarden: "do this as that account".
///
/// Bitwarden's code reads and writes the active account's vault. In a scope, everything that asks
/// for the active account gets the scope's account instead, so an item of another unlocked account
/// can be opened, copied, edited or deleted without switching accounts (see
/// multiwarden/README.md).
///
/// The scope is a task-local value: it follows `async` calls and `Task { }`. Where code runs later
/// from a stored closure (a screen's store, an alert's buttons, a publisher), the closure keeps the
/// scope it was made in.
///
public struct MultiwardenAccountScope: Equatable, Sendable {
    // MARK: Static Properties

    /// The scope the code runs in, or `nil` for Bitwarden's active account.
    @TaskLocal public static var current: MultiwardenAccountScope?

    /// Whether the code runs for an account other than the active one.
    public static var isOtherAccount: Bool {
        current?.isActiveAccount == false
    }

    // MARK: Properties

    /// The account's servers.
    public let environmentURLs: EnvironmentURLData

    /// Whether this is Bitwarden's active account.
    public let isActiveAccount: Bool

    /// What the account is called on screen: its email address, with the server if two accounts
    /// have the same address.
    public let name: String

    /// The account's user ID.
    public let userId: String

    // MARK: Initialization

    /// Creates a scope.
    ///
    /// - Parameters:
    ///   - environmentURLs: The account's servers.
    ///   - isActiveAccount: Whether this is Bitwarden's active account.
    ///   - name: What the account is called on screen.
    ///   - userId: The account's user ID.
    ///
    public init(environmentURLs: EnvironmentURLData, isActiveAccount: Bool, name: String, userId: String) {
        self.environmentURLs = environmentURLs
        self.isActiveAccount = isActiveAccount
        self.name = name
        self.userId = userId
    }

    // MARK: Static Methods

    /// Runs code in a scope.
    ///
    /// - Parameters:
    ///   - scope: The scope, or `nil` for Bitwarden's active account.
    ///   - operation: The code to run.
    /// - Returns: What the code returns.
    ///
    public static func perform<T>(_ scope: MultiwardenAccountScope?, _ operation: () throws -> T) rethrows -> T {
        try $current.withValue(scope, operation: operation)
    }

    /// Runs asynchronous code in a scope.
    ///
    /// - Parameters:
    ///   - scope: The scope, or `nil` for Bitwarden's active account.
    ///   - isolation: The actor the code runs on: the caller's.
    ///   - operation: The code to run.
    /// - Returns: What the code returns.
    ///
    public static func run<T>(
        _ scope: MultiwardenAccountScope?,
        isolation: isolated (any Actor)? = #isolation,
        _ operation: () async throws -> T,
    ) async rethrows -> T {
        try await $current.withValue(scope, operation: operation, isolation: isolation)
    }

    /// Makes a closure keep the scope it is made in.
    ///
    /// - Parameter action: The closure.
    /// - Returns: A closure that runs `action` in the current scope.
    ///
    public static func keeping(_ action: @escaping () -> Void) -> () -> Void {
        guard let scope = current else { return action }
        return { perform(scope, action) }
    }

    /// Makes an alert button's handler keep the scope it is made in.
    ///
    /// - Parameter handler: The handler.
    /// - Returns: A handler that runs `handler` in the current scope.
    ///
    static func keeping(
        _ handler: ((AlertAction, [AlertTextField]) async -> Void)?,
    ) -> ((AlertAction, [AlertTextField]) async -> Void)? {
        guard let scope = current, let handler else { return handler }
        return { action, textFields in
            await run(scope) { await handler(action, textFields) }
        }
    }
}
