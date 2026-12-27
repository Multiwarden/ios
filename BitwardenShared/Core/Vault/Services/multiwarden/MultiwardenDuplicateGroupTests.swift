import BitwardenKit
import BitwardenKitMocks
import BitwardenSdk
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - MultiwardenDuplicateGroupTests

/// Multiwarden: tests for `MultiwardenDuplicateGroup`.
///
class MultiwardenDuplicateGroupTests: BitwardenTestCase {
    // MARK: Properties

    let other = MultiwardenAccount.fixture(email: "other@example.com", isActiveAccount: false, userId: "2")

    // MARK: Tests

    /// `find(in:)` finds logins with the same website and username, in any account.
    func test_find() {
        let groups = MultiwardenDuplicateGroup.find(in: [
            .fixture("old", day: 1),
            .fixture("new", account: other, day: 2, uri: "www.example.com/login", username: " USER "),
            .fixture("deleted", deletedDate: Date(year: 2024, month: 1, day: 1)),
            .fixture("other-user", username: "someone"),
            .fixture("other-site", uri: "https://bitwarden.com"),
            .fixture("no-user", username: ""),
            .fixture("no-site", uri: nil),
        ])

        XCTAssertEqual(groups.map(\.site), ["example.com"])
        XCTAssertEqual(groups.first?.logins.map(\.cipher.id), ["new", "old"])
    }

    /// `find(in:)` tells services on different ports of a host apart, and apps.
    func test_find_ports() {
        let groups = MultiwardenDuplicateGroup.find(in: [
            .fixture("1", uri: "https://example.com"),
            .fixture("2", uri: "https://example.com:443/login"),
            .fixture("3", uri: "http://192.168.1.1:8080"),
            .fixture("4", uri: "192.168.1.1:8080/login"),
            .fixture("5", uri: "http://192.168.1.1:9000"),
            .fixture("6", uri: "androidapp://com.example.one"),
            .fixture("7", uri: "androidapp://com.example.two"),
        ])

        XCTAssertEqual(groups.map(\.site), ["192.168.1.1:8080", "example.com"])
    }

    /// `manualReason` tells why a group can't be merged, a different password first.
    func test_manualReason() {
        XCTAssertEqual(
            reason([.fixture("1"), .fixture("2", account: other, password: "different")]),
            .password,
        )
        XCTAssertEqual(
            reason([.fixture("1"), .fixture("2", account: other, organizationId: "organization")]),
            .accounts,
        )
        XCTAssertEqual(reason([.fixture("1"), .fixture("2", organizationId: "organization")]), .organization)
        XCTAssertEqual(reason([.fixture("1", day: 2), .fixture("2", notes: "Notes")]), .details)
    }

    /// `mergePlan` keeps the copy that was changed last, and leaves alone what is in another
    /// account or an organization, or has something the kept copy doesn't have.
    func test_mergePlan() {
        let field = FieldView(name: "PIN", value: "1234", type: .text, linkedId: nil)
        let plan = plan([
            .fixture("new", day: 20),
            .fixture("same", day: 1),
            .fixture("no-password", day: 2, password: ""),
            .fixture("other-account", account: other, day: 3),
            .fixture("organization", day: 4, organizationId: "organization"),
            .fixture("passkey", day: 5, fido2Credentials: [.fixture()]),
            .fixture("totp", day: 6, totp: "secret"),
            .fixture("password", day: 7, password: "different"),
            .fixture("notes", day: 8, notes: "Notes"),
            .fixture("fields", day: 9, fields: [field]),
            .fixture("attachments", attachments: [.fixture()], day: 10),
            .fixture("history", day: 11, passwordHistory: [PasswordHistoryView(password: "old", lastUsedDate: .now)]),
        ])

        XCTAssertEqual(plan?.keep.cipher.id, "new")
        XCTAssertEqual(plan?.remove.map(\.cipher.id), ["no-password", "same"])
        XCTAssertEqual(plan?.merged, plan?.keep.cipher)
    }

    /// The kept copy takes over what the removed copies have and it doesn't.
    func test_mergePlan_merged() {
        let plan = plan([
            .fixture("new", day: 3),
            .fixture("old", day: 2, favorite: true, folderId: "folder", match: .exact, reprompt: .password),
            .fixture("older", day: 1, folderId: "other", match: .never, uri: "https://example.com/login"),
        ])

        let merged = plan?.merged
        XCTAssertEqual(merged?.id, "new")
        XCTAssertEqual(merged?.login?.uris?.map(\.uri), ["https://example.com", "https://example.com/login"])
        XCTAssertEqual(merged?.login?.uris?.map(\.match), [.exact, .never])
        XCTAssertEqual(merged?.favorite, true)
        XCTAssertEqual(merged?.folderId, "folder")
        XCTAssertEqual(merged?.reprompt, .password)
    }

    /// The kept copy's own folder and match detection win.
    func test_mergePlan_merged_ownSettings() {
        let plan = plan([
            .fixture("new", day: 2, folderId: "folder", match: .host),
            .fixture("old", day: 1, folderId: "other", match: .exact),
        ])

        XCTAssertEqual(plan?.merged, plan?.keep.cipher)
    }

    /// `mergePlan` removes a copy whose earlier passwords the kept copy has too.
    func test_mergePlan_samePasswordHistory() {
        let earlier = PasswordHistoryView(password: "old", lastUsedDate: Date(year: 2023, month: 1, day: 1))
        let current = PasswordHistoryView(password: "password", lastUsedDate: Date(year: 2023, month: 2, day: 1))
        let plan = plan([
            .fixture("new", day: 2, passwordHistory: [earlier]),
            .fixture("old", day: 1, passwordHistory: [current, earlier]),
        ])

        XCTAssertEqual(plan?.remove.map(\.cipher.id), ["old"])
    }

    /// `mergePlan` removes a copy whose details the kept copy has too.
    func test_mergePlan_sameDetails() {
        let field = FieldView(name: "PIN", value: "1234", type: .text, linkedId: nil)
        let plan = plan([
            .fixture("new", day: 2, fields: [field], notes: "Notes", totp: "secret"),
            .fixture("old", day: 1, fields: [field], notes: "Notes ", totp: "secret"),
        ])

        XCTAssertEqual(plan?.remove.map(\.cipher.id), ["old"])
    }

    /// `mergePlan` merges in the first account that has copies to merge.
    func test_mergePlan_secondAccount() {
        let plan = plan([
            .fixture("active", day: 3),
            .fixture("other-new", account: other, day: 2),
            .fixture("other-old", account: other, day: 1),
        ])

        XCTAssertEqual(plan?.keep.cipher.id, "other-new")
        XCTAssertEqual(plan?.remove.map(\.cipher.id), ["other-old"])
    }

    /// `mergePlan` is `nil` for copies in different accounts.
    func test_mergePlan_nothingToMerge() {
        XCTAssertNil(plan([.fixture("1"), .fixture("2", account: other)]))
    }

    // MARK: Private Methods

    /// How to merge the only group in the logins.
    ///
    private func plan(_ logins: [MultiwardenOwnedLogin]) -> MultiwardenMergePlan? {
        let groups = MultiwardenDuplicateGroup.find(in: logins)
        XCTAssertEqual(groups.count, 1)
        return groups.first?.mergePlan
    }

    /// Why the only group in the logins, which can't be merged, is left to the user.
    ///
    private func reason(_ logins: [MultiwardenOwnedLogin]) -> MultiwardenManualReason? {
        XCTAssertNil(plan(logins))
        return MultiwardenDuplicateGroup.find(in: logins).first?.manualReason
    }
}
