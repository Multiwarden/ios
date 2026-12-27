import BitwardenSdk
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - MultiwardenListMergerTests

/// Multiwarden: tests for `MultiwardenListMerger`.
///
class MultiwardenListMergerTests: BitwardenTestCase {
    // MARK: Properties

    let active = MultiwardenAccount.fixture()
    let other = MultiwardenAccount.fixture(email: "other@example.com", isActiveAccount: false, userId: "2")

    // MARK: Tests

    /// `autofillLists(_:)` puts the accounts below each other and lists a shared item once.
    func test_autofillLists() {
        let list = VaultListData(sections: [
            VaultListSection(
                id: "AutofillPasswords",
                items: [.fixture(cipherListView: .fixture(id: "shared"))],
                name: "",
            ),
        ])
        let otherList = VaultListData(sections: [
            VaultListSection(
                id: "Passwords",
                items: [
                    .fixture(cipherListView: .fixture(id: "shared")),
                    .fixture(cipherListView: .fixture(id: "other")),
                ],
                name: "Passwords",
            ),
        ])

        let sections = MultiwardenListMerger.autofillLists([(active, list), (other, otherList)]).sections

        XCTAssertEqual(sections.map(\.name), ["active@example.com", "other@example.com · Passwords"])
        XCTAssertEqual(sections.map { $0.items.map(\.id) }, [["shared"], ["other"]])
        XCTAssertEqual(sections.last?.items.first?.multiwardenAccount, other)
    }

    /// `autofillLists(_:firstUserId:)` puts the account last used on the website first.
    func test_autofillLists_firstUserId() {
        func list(_ id: String) -> VaultListData {
            VaultListData(sections: [
                VaultListSection(id: "Passwords", items: [.fixture(cipherListView: .fixture(id: id))], name: ""),
            ])
        }
        let lists = [(account: active, list: list("1")), (account: other, list: list("2"))]

        var sections = MultiwardenListMerger.autofillLists(lists, firstUserId: "2").sections
        XCTAssertEqual(sections.map(\.name), ["other@example.com", "active@example.com"])

        sections = MultiwardenListMerger.autofillLists(lists, firstUserId: "gone").sections
        XCTAssertEqual(sections.map(\.name), ["active@example.com", "other@example.com"])
    }

    /// `organizations(_:)` lists an organization both accounts are in once, sorted by name.
    func test_organizations() {
        let shared = Organization.fixture(id: "shared", name: "Shared")
        let acme = Organization.fixture(id: "acme", name: "Acme")

        let organizations = MultiwardenListMerger.organizations([(active, [shared]), (other, [shared, acme])])

        XCTAssertEqual(organizations.map(\.id), ["acme", "shared"])
    }

    /// `sendSections(_:)` adds up the types' counts and sorts the Sends by name.
    func test_sendSections() {
        func sections(count: Int, id: String, name: String) -> [SendListSection] {
            [
                SendListSection(
                    id: "Types",
                    items: [SendListItem(id: "Types.Text", itemType: .group(.text, count))],
                    name: "Types",
                ),
                SendListSection(
                    id: "AllSends",
                    items: [SendListItem(id: id, itemType: .send(.fixture(id: id, name: name)))],
                    name: "All Sends",
                ),
            ]
        }

        let merged = MultiwardenListMerger.sendSections([
            (active, sections(count: 1, id: "send-1", name: "Zebra")),
            (other, sections(count: 2, id: "send-2", name: "Apple")),
        ])

        XCTAssertEqual(merged.map(\.id), ["Types", "AllSends"])
        XCTAssertEqual(merged[0].items, [SendListItem(id: "Types.Text", itemType: .group(.text, 3))])
        XCTAssertEqual(merged[1].items.map(\.id), ["send-2", "send-1"])
    }

    /// `vaultLists(_:)` keeps Bitwarden's order of sections, also those only one account has.
    func test_vaultLists_sectionOrder() {
        let activeList = VaultListData(sections: [
            VaultListSection(
                id: "Types",
                items: [.fixtureGroup(id: "Types.Logins", group: .login, count: 2)],
                name: "Types",
            ),
            VaultListSection(id: "HiddenItems", items: [.fixtureGroup(id: "Trash", group: .trash, count: 0)], name: ""),
        ])
        let otherList = VaultListData(
            cipherDecryptionFailureIds: ["broken"],
            sections: [
                VaultListSection(id: "Favorites", items: [.fixture()], name: "Favorites"),
                VaultListSection(
                    id: "Types",
                    items: [.fixtureGroup(id: "Types.Logins", group: .login, count: 3)],
                    name: "Types",
                ),
                VaultListSection(
                    id: "Folders",
                    items: [.fixtureGroup(id: "folder", group: .folder(id: "folder", name: "Work"), count: 1)],
                    name: "Folders",
                ),
            ],
        )

        let merged = MultiwardenListMerger.vaultLists([(active, activeList), (other, otherList)])

        XCTAssertEqual(merged.sections.map(\.id), ["Favorites", "Types", "Folders", "HiddenItems"])
        XCTAssertEqual(merged.cipherDecryptionFailureIds, ["broken"])

        let logins = merged.sections[1].items[0]
        XCTAssertEqual(logins.itemType, .group(.login, 5))
        XCTAssertNil(logins.multiwardenAccount)
        XCTAssertEqual(merged.sections[2].items[0].multiwardenAccount, other)
    }

    /// `vaultLists(_:)` labels each item with its account, sorts them by name and lists an
    /// organization's item that both accounts can see once.
    func test_vaultLists_items() {
        func list(_ items: [(id: String, name: String)]) -> VaultListData {
            VaultListData(sections: [
                VaultListSection(
                    id: "Items",
                    items: items.map { .fixture(cipherListView: .fixture(id: $0.id, name: $0.name)) },
                    name: "Items",
                ),
            ])
        }

        let merged = MultiwardenListMerger.vaultLists([
            (active, list([("b", "Banana"), ("shared", "Shared")])),
            (other, list([("a", "Apple"), ("shared", "Shared")])),
        ])

        XCTAssertEqual(merged.sections.count, 1)
        XCTAssertEqual(merged.sections[0].items.map(\.id), ["a", "b", "shared"])
        XCTAssertEqual(merged.sections[0].items.map(\.multiwardenAccount), [other, active, active])
    }
}
