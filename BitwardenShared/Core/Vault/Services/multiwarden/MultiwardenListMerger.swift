import BitwardenSdk
import Foundation

// MARK: - MultiwardenListMerger

/// Multiwarden: merges the lists Bitwarden made for each account into the one Combined shows.
///
enum MultiwardenListMerger {
    // MARK: Types

    /// Each account's list.
    typealias AccountLists<List> = [(account: MultiwardenAccount, list: List)]

    // MARK: Properties

    /// The order of the vault's sections. An account only has the sections it has items for, so the
    /// order can't be taken from one of them.
    private static let sectionOrder = [
        "TOTP", "Favorites", "Types", "Folders", "NoFolder", "Collections", "HiddenItems",
    ]

    // MARK: Methods

    /// Puts the accounts' AutoFill lists below each other, each section named with its account. An
    /// organization's item that several accounts can see is listed once.
    ///
    /// - Parameters:
    ///   - lists: Each account's list, the active account's first.
    ///   - firstUserId: The account to put before the others, if any.
    /// - Returns: The list to show.
    ///
    static func autofillLists(
        _ lists: AccountLists<VaultListData>,
        firstUserId: String? = nil,
    ) -> VaultListData {
        let lists = lists.filter { $0.account.scope.userId == firstUserId }
            + lists.filter { $0.account.scope.userId != firstUserId }
        var seen = Set<String>()
        var sections = [VaultListSection]()
        for (account, list) in lists {
            for section in list.sections {
                let items = section.items.filter { !seen.contains($0.id) }.map { labelled($0, account: account) }
                guard !items.isEmpty else { continue }
                sections.append(VaultListSection(
                    id: "\(account.scope.userId)-\(section.id)",
                    items: items,
                    name: [account.scope.name, section.name].filter { !$0.isEmpty }.joined(separator: " · "),
                ))
            }
            seen.formUnion(list.sections.flatMap(\.items).map(\.id))
        }
        return VaultListData(
            cipherDecryptionFailureIds: lists.flatMap { $0.list.cipherDecryptionFailureIds },
            sections: sections,
        )
    }

    /// Merges the accounts' organizations. One that two accounts are a member of is listed once.
    ///
    /// - Parameter lists: Each account's organizations.
    /// - Returns: The organizations, by name.
    ///
    static func organizations(_ lists: AccountLists<[Organization]>) -> [Organization] {
        var seen = Set<String>()
        return lists.flatMap { $0.list }
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Merges the accounts' Sends.
    ///
    /// - Parameter lists: Each account's Sends.
    /// - Returns: The Sends, by name.
    ///
    static func sends(_ lists: AccountLists<[SendListItem]>) -> [SendListItem] {
        merged(lists.map { $0.list })
    }

    /// Merges the sections of the accounts' Send screens.
    ///
    /// - Parameter lists: Each account's sections.
    /// - Returns: The sections to show.
    ///
    static func sendSections(_ lists: AccountLists<[SendListSection]>) -> [SendListSection] {
        let sections = lists.flatMap { $0.list }
        var ids = [String]()
        for section in sections where !ids.contains(section.id) {
            ids.append(section.id)
        }
        // The types come first, also when the first account has none.
        ids.sort { $0 == "Types" && $1 != "Types" }
        return ids.map { id in
            let parts = sections.filter { $0.id == id }
            return SendListSection(id: id, items: merged(parts.map(\.items)), name: parts.first?.name)
        }
    }

    /// Merges the sections of the accounts' vault screens. Items, folders and collections are
    /// labelled with their account; the counts of the item types are added up.
    ///
    /// - Parameter lists: Each account's sections.
    /// - Returns: The sections to show.
    ///
    static func vaultLists(_ lists: AccountLists<VaultListData>) -> VaultListData {
        var ids = [String]()
        for section in lists.flatMap({ $0.list.sections }) where !ids.contains(section.id) {
            ids.append(section.id)
        }
        let ordered = ids.enumerated().sorted { first, second in
            (rank(first.element), first.offset) < (rank(second.element), second.offset)
        }

        let sections = ordered.map { _, id in
            var name = ""
            var items = [VaultListItem]()
            var indexes = [String: Int]()
            for (account, list) in lists {
                guard let section = list.sections.first(where: { $0.id == id }) else { continue }
                name = section.name
                for item in section.items {
                    if let index = indexes[item.id] {
                        items[index] = merge(items[index], item)
                    } else {
                        indexes[item.id] = items.count
                        items.append(labelled(item, account: account))
                    }
                }
            }
            return VaultListSection(id: id, items: sorted(items), name: name)
        }

        return VaultListData(
            cipherDecryptionFailureIds: lists.flatMap { $0.list.cipherDecryptionFailureIds },
            sections: sections,
        )
    }

    // MARK: Private Methods

    /// Labels an item with its account, unless it stands for every account's items.
    ///
    private static func labelled(_ item: VaultListItem, account: MultiwardenAccount) -> VaultListItem {
        if case let .group(group, _) = item.itemType, !belongsToAccount(group) { return item }
        var item = item
        item.multiwardenAccount = account
        return item
    }

    /// Whether a group exists in particular accounts only, as opposed to the item types.
    ///
    private static func belongsToAccount(_ group: VaultListGroup) -> Bool {
        switch group {
        case .collection, .folder: true
        default: false
        }
    }

    /// Merges two accounts' versions of the same item: an item type, or an organization's item or
    /// collection that both accounts can see.
    ///
    private static func merge(_ first: VaultListItem, _ second: VaultListItem) -> VaultListItem {
        guard case let .group(group, firstCount) = first.itemType,
              case let .group(_, secondCount) = second.itemType else {
            return first
        }
        var item = VaultListItem(
            id: first.id,
            hasPremium: first.hasPremium || second.hasPremium,
            isVfo1FoundationFeatureFlagEnabled: first.isVfo1FoundationFeatureFlagEnabled,
            itemType: .group(
                group,
                belongsToAccount(group) ? max(firstCount, secondCount) : firstCount + secondCount,
            ),
        )
        // A shared collection opens in the account that sees the most of it.
        item.multiwardenAccount = secondCount > firstCount && belongsToAccount(group)
            ? second.multiwardenAccount
            : first.multiwardenAccount
        return item
    }

    /// Merges Sends, or the counts of the Send types.
    ///
    private static func merged(_ lists: [[SendListItem]]) -> [SendListItem] {
        var items = [SendListItem]()
        for item in lists.flatMap(\.self) {
            if case let .group(type, count) = item.itemType,
               let index = items.firstIndex(where: { $0.id == item.id }),
               case let .group(_, otherCount) = items[index].itemType {
                items[index] = SendListItem(id: item.id, itemType: .group(type, count + otherCount))
            } else {
                items.append(item)
            }
        }
        guard items.allSatisfy({ $0.sendName != nil }) else { return items }
        return items.sorted {
            ($0.sendName ?? "").localizedStandardCompare($1.sendName ?? "") == .orderedAscending
        }
    }

    /// Where a section goes. Sections that aren't on the vault screen keep their order.
    ///
    private static func rank(_ sectionId: String) -> Int {
        sectionOrder.firstIndex(of: sectionId) ?? sectionOrder.count
    }

    /// Sorts items, folders and collections by name. Item types keep Bitwarden's order.
    ///
    private static func sorted(_ items: [VaultListItem]) -> [VaultListItem] {
        guard items.contains(where: { $0.multiwardenAccount != nil }) else { return items }
        return items.enumerated().sorted { first, second in
            // "No folder" stays at the end.
            guard let firstName = sortName(first.element) else { return false }
            guard let secondName = sortName(second.element) else { return true }
            let order = firstName.localizedStandardCompare(secondName)
            return order == .orderedSame ? first.offset < second.offset : order == .orderedAscending
        }
        .map { $0.element }
    }

    /// The name to sort an item by, or `nil` for one that isn't sorted.
    ///
    private static func sortName(_ item: VaultListItem) -> String? {
        guard case let .group(group, _) = item.itemType else { return item.sortValue }
        return belongsToAccount(group) ? group.name : nil
    }
}

private extension SendListItem {
    /// The Send's name, or `nil` for a Send type.
    var sendName: String? {
        guard case let .send(sendView) = itemType else { return nil }
        return sendView.name
    }
}
