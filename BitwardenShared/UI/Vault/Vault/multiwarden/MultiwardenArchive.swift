// MARK: - MultiwardenArchive

/// Multiwarden: whether "Archive" is offered. Archiving needs Premium, so with "Hide Premium notices"
/// on it is left out for the items of accounts without it. Archived items stay reachable, also after
/// Premium has ended.
///
enum MultiwardenArchive {
    /// Whether archiving is offered.
    ///
    /// - Parameters:
    ///   - hasPremium: Whether the item's account has Premium.
    ///   - settings: The settings.
    /// - Returns: Whether to show "Archive".
    ///
    static func isOffered(hasPremium: Bool, settings: MultiwardenSettings = .shared) -> Bool {
        hasPremium || !settings.hidePremiumNotices
    }

    /// Leaves the archive out of the vault while it only leads to an upgrade: when no account shown
    /// has Premium or archived items, and the notices are hidden.
    ///
    /// - Parameters:
    ///   - sections: The vault's list, of every account shown.
    ///   - settings: The settings.
    /// - Returns: The list to show.
    ///
    static func apply(
        to sections: [VaultListSection],
        settings: MultiwardenSettings = .shared,
    ) -> [VaultListSection] {
        guard settings.hidePremiumNotices else { return sections }
        return sections.map { section in
            guard section.items.contains(where: leadsToUpgrade) else { return section }
            return VaultListSection(
                id: section.id,
                items: section.items.filter { !leadsToUpgrade($0) },
                name: section.name,
            )
        }
    }

    /// Whether an item of the vault's list is an archive that can only be opened with Premium.
    ///
    private static func leadsToUpgrade(_ item: VaultListItem) -> Bool {
        guard case let .group(.archive, count) = item.itemType else { return false }
        return count == 0 && !item.hasPremium
    }
}
