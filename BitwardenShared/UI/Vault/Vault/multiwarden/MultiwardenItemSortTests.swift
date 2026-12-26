import BitwardenKit
import BitwardenSdk
import Foundation
import Testing

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - MultiwardenItemSortTests

/// Multiwarden: tests for `MultiwardenItemSort` and `MultiwardenLastUsed`.
///
struct MultiwardenItemSortTests {
    // MARK: Properties

    let settings = MultiwardenSettings.fixture()

    /// Three items by name, of which "C" was changed last and "B" created last.
    let items: [VaultListItem] = [
        .fixture(cipherListView: .fixture(id: "a", name: "A", creationDate: date(2), revisionDate: date(4))),
        .fixture(cipherListView: .fixture(id: "b", name: "B", creationDate: date(3), revisionDate: date(3))),
        .fixture(cipherListView: .fixture(id: "c", name: "C", creationDate: date(1), revisionDate: date(5))),
    ]

    // MARK: Tests

    /// Bitwarden's order is kept until the user chooses another one.
    @Test
    func apply_name() {
        let reversed = Array(items.reversed())

        #expect(MultiwardenItemSort.apply(to: reversed, settings: settings) == reversed)
        #expect(MultiwardenItemSort.sort(reversed, settings: settings).map(\.id) == ["a", "b", "c"])
    }

    /// The most recently changed, created or used items come first.
    @Test
    func apply_dates() {
        settings.itemSort = .modified
        #expect(MultiwardenItemSort.apply(to: items, settings: settings).map(\.id) == ["c", "a", "b"])

        settings.itemSort = .created
        #expect(MultiwardenItemSort.apply(to: items, settings: settings).map(\.id) == ["b", "a", "c"])

        settings.itemSort = .lastUsed
        settings.lastUsed = ["c": 10, "b": 20]
        #expect(MultiwardenItemSort.apply(to: items, settings: settings).map(\.id) == ["b", "c", "a"])
    }

    /// Each section is sorted by itself, and item types keep their order.
    @Test
    func apply_sections() {
        settings.itemSort = .modified
        let types: [VaultListItem] = [
            VaultListItem(id: "Types.Logins", itemType: .group(.login, 3)),
            VaultListItem(id: "Types.Cards", itemType: .group(.card, 1)),
        ]

        let sections = MultiwardenItemSort.apply(
            to: [
                VaultListSection(id: "Favorites", items: items, name: "Favorites"),
                VaultListSection(id: "Types", items: types, name: "Types"),
            ],
            settings: settings,
        )

        #expect(sections.map(\.id) == ["Favorites", "Types"])
        #expect(sections.map { $0.items.map(\.id) } == [["c", "a", "b"], ["Types.Logins", "Types.Cards"]])
    }

    /// Opening, copying and filling count as using an item, and only so many items are kept.
    @Test
    func lastUsed() {
        let subject = MultiwardenLastUsed(settings: settings)

        subject.received(.cipherClientViewed, cipherId: "a", date: date(1))
        subject.received(.cipherClientAutofilled, cipherId: "b", date: date(2))
        subject.received(.cipherClientToggledPasswordVisible, cipherId: "c", date: date(3))
        subject.received(.cipherClientViewed, cipherId: nil, date: date(3))

        #expect(Set(settings.lastUsed.keys) == ["a", "b"])

        settings.lastUsed = Dictionary(uniqueKeysWithValues: (0 ..< MultiwardenLastUsed.maxItems).map {
            ("\($0)", Double($0))
        })
        subject.received(.cipherClientViewed, cipherId: "new", date: date(1))

        #expect(settings.lastUsed.count == MultiwardenLastUsed.maxItems)
        #expect(settings.lastUsed["0"] == nil)
        #expect(settings.lastUsed["new"] != nil)
    }
}

/// A day in January 2024.
private func date(_ day: Int) -> Date {
    Date(year: 2024, month: 1, day: day)
}
