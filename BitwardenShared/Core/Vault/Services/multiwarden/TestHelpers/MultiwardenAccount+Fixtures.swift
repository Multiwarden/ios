import BitwardenKit

@testable import BitwardenShared
@testable import BitwardenSharedMocks

extension MultiwardenAccount {
    /// An unlocked account.
    static func fixture(
        email: String = "active@example.com",
        isActiveAccount: Bool = true,
        userId: String = "1",
    ) -> MultiwardenAccount {
        MultiwardenAccount(
            account: .fixture(profile: .fixture(email: email, userId: userId)),
            isActiveAccount: isActiveAccount,
        )
    }
}
