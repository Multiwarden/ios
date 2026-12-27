import Testing

@testable import BitwardenShared

// MARK: - MultiwardenSaveAccountsTests

struct MultiwardenSaveAccountsTests {
    // MARK: Properties

    let settings: MultiwardenSettings
    let subject: MultiwardenSaveAccounts

    // MARK: Initialization

    init() {
        settings = .fixture()
        subject = MultiwardenSaveAccounts(settings: settings)
    }

    // MARK: Tests

    /// `remember(userId:for:knownUserIds:)` remembers one account for a whole website, and not in
    /// readable form.
    @Test
    func remember() {
        #expect(subject.userId(for: "https://example.com") == nil)

        subject.remember(userId: "1", for: "https://login.example.com/start", knownUserIds: ["1", "2"])
        subject.remember(userId: "2", for: "https://bitwarden.com", knownUserIds: ["1", "2"])

        #expect(subject.userId(for: "example.com") == "1")
        #expect(subject.userId(for: "https://bitwarden.com") == "2")
        #expect(subject.userId(for: "https://other.com") == nil)
        #expect(subject.userId(for: nil) == nil)
        #expect(settings.saveAccounts.allSatisfy { $0[0].count == 64 })

        subject.remember(userId: "2", for: "example.com", knownUserIds: ["1", "2"])

        #expect(subject.userId(for: "example.com") == "2")
        #expect(settings.saveAccounts.count == 2)
    }

    /// `remember(userId:for:knownUserIds:)` drops accounts that are gone, and the oldest websites
    /// when there are too many.
    @Test
    func remember_drops() {
        subject.remember(userId: "1", for: "https://example.com", knownUserIds: ["1", "2"])
        subject.remember(userId: "2", for: "https://bitwarden.com", knownUserIds: ["2"])
        #expect(settings.saveAccounts.map { $0[1] } == ["2"])

        settings.saveAccounts = (0 ..< MultiwardenSaveAccounts.maxSites).map { ["\($0)", "2"] }
        subject.remember(userId: "2", for: "https://example.com", knownUserIds: ["2"])

        #expect(settings.saveAccounts.count == MultiwardenSaveAccounts.maxSites)
        #expect(settings.saveAccounts.first == ["1", "2"])
        #expect(subject.userId(for: "https://example.com") == "2")
    }

    /// The account is used to fill in and to save, each with its own setting.
    @Test
    func suggestedUserId() {
        settings.rememberSaveAccount = false
        subject.remember(userId: "1", for: "https://example.com", knownUserIds: ["1"])

        #expect(subject.suggestedUserId(for: "https://example.com") == "1")
        #expect(subject.userId(for: "https://example.com") == nil)

        settings.preferLastUsedAccount = false
        settings.rememberSaveAccount = true

        #expect(subject.suggestedUserId(for: "https://example.com") == nil)
        #expect(subject.userId(for: "https://example.com") == "1")
    }

    /// Nothing is remembered or offered while the settings are off.
    @Test
    func rememberSaveAccount_off() {
        subject.remember(userId: "1", for: "https://example.com", knownUserIds: ["1"])
        settings.preferLastUsedAccount = false
        settings.rememberSaveAccount = false

        subject.remember(userId: "1", for: "https://bitwarden.com", knownUserIds: ["1"])

        #expect(subject.userId(for: "https://example.com") == nil)
        #expect(settings.saveAccounts.count == 1)
    }
}
