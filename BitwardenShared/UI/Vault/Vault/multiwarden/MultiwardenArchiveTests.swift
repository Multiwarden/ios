import BitwardenSdk
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - MultiwardenArchiveTests

/// Multiwarden: tests for `MultiwardenArchive` and the places that ask it.
///
class MultiwardenArchiveTests: BitwardenTestCase {
    // MARK: Setup & Teardown

    override func tearDown() {
        super.tearDown()

        MultiwardenSettings.shared.hidePremiumNotices = false
    }

    // MARK: Tests

    /// The archive is left out of the vault only when it leads to nothing but an upgrade.
    func test_apply() {
        let settings = MultiwardenSettings.fixture()
        let upgrade = hiddenItems(hasPremium: false, archivedCount: 0)
        XCTAssertEqual(ids(upgrade, settings: settings), ["Archive", "Trash"])

        settings.hidePremiumNotices = true

        XCTAssertEqual(ids(upgrade, settings: settings), ["Trash"])
        XCTAssertEqual(
            ids(hiddenItems(hasPremium: false, archivedCount: 1), settings: settings),
            ["Archive", "Trash"],
        )
        XCTAssertEqual(
            ids(hiddenItems(hasPremium: true, archivedCount: 0), settings: settings),
            ["Archive", "Trash"],
        )
    }

    /// "Archive" in the menus follows Premium only while the notices are hidden.
    func test_menus() throws {
        let cipher = CipherListView.fixture(type: .identity)
        XCTAssertTrue(cipher.applicableMoreOptionsActionKinds(hasPremium: false).contains(.archive))
        XCTAssertTrue(try itemState(hasPremium: false).canBeArchived)

        MultiwardenSettings.shared.hidePremiumNotices = true

        XCTAssertFalse(cipher.applicableMoreOptionsActionKinds(hasPremium: false).contains(.archive))
        XCTAssertFalse(try itemState(hasPremium: false).canBeArchived)
        XCTAssertTrue(cipher.applicableMoreOptionsActionKinds(hasPremium: true).contains(.archive))
        XCTAssertTrue(try itemState(hasPremium: true).canBeArchived)
    }

    /// An archived item can still be unarchived without Premium.
    func test_menus_unarchive() {
        MultiwardenSettings.shared.hidePremiumNotices = true

        XCTAssertTrue(
            CipherListView.fixture(type: .identity, archivedDate: .now)
                .applicableMoreOptionsActionKinds(hasPremium: false)
                .contains(.unarchive),
        )
    }

    /// The archive doesn't say that Premium has ended while the notices are hidden.
    func test_premiumSubscriptionEndedCard() {
        var state = VaultGroupState(group: .archive, vaultFilterType: .allVaults)
        state.hasPremium = false
        XCTAssertTrue(state.showArchivePremiumSubscriptionEndedCard)

        MultiwardenSettings.shared.hidePremiumNotices = true

        XCTAssertFalse(state.showArchivePremiumSubscriptionEndedCard)
    }

    // MARK: Private

    /// The vault's section with the archive and the trash.
    private func hiddenItems(hasPremium: Bool, archivedCount: Int) -> [VaultListSection] {
        [
            VaultListSection(
                id: "HiddenItems",
                items: [
                    VaultListItem(
                        id: "Archive",
                        hasPremium: hasPremium,
                        itemType: .group(.archive, archivedCount),
                    ),
                    VaultListItem(id: "Trash", itemType: .group(.trash, 0)),
                ],
                name: "Hidden items",
            ),
        ]
    }

    /// The IDs of the items that are shown.
    private func ids(_ sections: [VaultListSection], settings: MultiwardenSettings) -> [String] {
        MultiwardenArchive.apply(to: sections, settings: settings).flatMap(\.items).map(\.id)
    }

    /// The item and edit screens' state.
    private func itemState(hasPremium: Bool) throws -> CipherItemState {
        try XCTUnwrap(CipherItemState(existing: .loginFixture(login: .fixture()), hasPremium: hasPremium))
    }
}
