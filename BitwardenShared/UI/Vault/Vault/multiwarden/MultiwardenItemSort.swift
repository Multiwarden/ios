import BitwardenSdk
import Foundation
import SwiftUI

// MARK: - MultiwardenItemSort

/// Multiwarden: the orders the vault's items can be listed in.
///
enum MultiwardenItemSort: String, CaseIterable, Sendable {
    /// By name, Bitwarden's order.
    case name

    /// The most recently changed first.
    case modified

    /// The most recently created first.
    case created

    /// The most recently used first. Items that never were go last.
    case lastUsed

    // MARK: Computed Properties

    /// What the order is called in the menu.
    var title: String {
        switch self {
        case .created: MultiwardenStrings.sortCreated
        case .lastUsed: MultiwardenStrings.sortLastUsed
        case .modified: MultiwardenStrings.sortModified
        case .name: MultiwardenStrings.sortName
        }
    }

    // MARK: Methods

    /// Puts the items of a list Bitwarden made in the chosen order, within each section.
    ///
    /// - Parameters:
    ///   - sections: The list, by name.
    ///   - settings: The chosen order.
    /// - Returns: The list to show.
    ///
    static func apply(
        to sections: [VaultListSection],
        settings: MultiwardenSettings = .shared,
    ) -> [VaultListSection] {
        guard settings.itemSort != .name else { return sections }
        return sort(sections, settings: settings)
    }

    /// Puts the results of a search in the chosen order.
    ///
    /// - Parameters:
    ///   - items: The results, by name.
    ///   - settings: The chosen order.
    /// - Returns: The results to show.
    ///
    static func apply(to items: [VaultListItem], settings: MultiwardenSettings = .shared) -> [VaultListItem] {
        guard settings.itemSort != .name else { return items }
        return sort(items, settings: settings)
    }

    /// Changes the order of a list that is shown.
    ///
    /// - Parameters:
    ///   - sections: The list, in any order.
    ///   - settings: The chosen order.
    /// - Returns: The list to show.
    ///
    static func sort(
        _ sections: [VaultListSection],
        settings: MultiwardenSettings = .shared,
    ) -> [VaultListSection] {
        sections.map { section in
            VaultListSection(id: section.id, items: sort(section.items, settings: settings), name: section.name)
        }
    }

    /// Changes the order of items that are shown. Folders, collections and types keep theirs.
    ///
    /// - Parameters:
    ///   - items: The items, in any order.
    ///   - settings: The chosen order.
    /// - Returns: The items to show.
    ///
    static func sort(_ items: [VaultListItem], settings: MultiwardenSettings = .shared) -> [VaultListItem] {
        guard items.count > 1, items.allSatisfy({ $0.multiwardenCipher != nil }) else { return items }
        let order = settings.itemSort
        let lastUsed = order == .lastUsed ? settings.lastUsed : [:]
        let byName = items.sorted(using: VaultListItem.defaultSortDescriptor)
        guard order != .name else { return byName }

        return byName.enumerated()
            .map { (offset: $0.offset, item: $0.element, date: order.date(of: $0.element, lastUsed: lastUsed)) }
            .sorted { ($1.date, $0.offset) < ($0.date, $1.offset) }
            .map(\.item)
    }

    // MARK: Private Methods

    /// When an item was changed, created or used, in seconds since 1970.
    ///
    private func date(of item: VaultListItem, lastUsed: [String: Double]) -> Double {
        guard let cipher = item.multiwardenCipher else { return 0 }
        return switch self {
        case .created: cipher.creationDate.timeIntervalSince1970
        case .lastUsed: cipher.id.flatMap { lastUsed[$0] } ?? 0
        case .modified: cipher.revisionDate.timeIntervalSince1970
        case .name: 0
        }
    }
}

// MARK: - MultiwardenSortMenu

/// Multiwarden: the button above the vault's lists that changes their order.
///
struct MultiwardenSortMenu: View {
    // MARK: Properties

    /// The order.
    @Binding var itemSort: MultiwardenItemSort

    // MARK: View

    var body: some View {
        Menu {
            Picker(MultiwardenStrings.sortItems, selection: $itemSort) {
                ForEach(MultiwardenItemSort.allCases, id: \.self) { order in
                    Text(order.title).tag(order)
                }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
                .accessibilityLabel(MultiwardenStrings.sortItems)
        }
        .accessibilityIdentifier("MultiwardenSortButton")
    }
}

// MARK: - LoadingState

extension LoadingState<[VaultListSection]> {
    /// The same list, in the chosen order.
    var multiwardenSorted: Self {
        switch self {
        case let .data(sections): .data(MultiwardenItemSort.sort(sections))
        case .error: self
        case let .loading(sections): .loading(sections.map { MultiwardenItemSort.sort($0) })
        }
    }
}

// MARK: - VaultListItem

private extension VaultListItem {
    /// The item, or `nil` for a folder, collection or type.
    var multiwardenCipher: CipherListView? {
        switch itemType {
        case let .cipher(cipher, _): cipher
        case .group: nil
        case let .totp(_, totpModel): totpModel.cipherListView
        }
    }
}
