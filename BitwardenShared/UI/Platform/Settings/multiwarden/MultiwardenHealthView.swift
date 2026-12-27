import BitwardenKit
import BitwardenResources
import SwiftUI

// MARK: - MultiwardenHealthView

/// Multiwarden: Settings → Health, and the lists it opens.
///
struct MultiwardenHealthView: View {
    // MARK: Properties

    /// The `Store` for this view.
    @ObservedObject var store: Store<MultiwardenHealthState, MultiwardenHealthAction, MultiwardenHealthEffect>

    // MARK: View

    var body: some View {
        Group {
            if store.state.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.top, 32)
            } else {
                switch store.state.section {
                case .duplicates:
                    duplicates
                case let .passwords(risk):
                    passwords(at: risk)
                case nil:
                    overview
                }
            }
        }
        .scrollView()
        .navigationBar(title: store.state.section?.title ?? MultiwardenStrings.health, titleDisplayMode: .inline)
        .task { await store.perform(.streamLogins) }
        .toast(store.binding(
            get: \.toast,
            send: MultiwardenHealthAction.toastShown,
        ))
    }

    // MARK: Overview

    /// How many passwords need fixing, and the lists with a count each.
    private var overview: some View {
        VStack(alignment: .leading, spacing: 16) {
            summary

            if case let .checked(atRisk, _) = store.state.passwords {
                ContentBlock(dividerLeadingPadding: 48) {
                    ForEach(MultiwardenPasswordRisk.allCases, id: \.self) { risk in
                        sectionRow(
                            .passwords(risk),
                            count: atRisk[risk]?.count ?? 0,
                            icon: risk.icon,
                        )
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                SectionHeaderView(MultiwardenStrings.cleanUp)

                ContentBlock {
                    sectionRow(
                        .duplicates,
                        count: store.state.duplicateCount,
                        description: store.state.duplicateCount == 0
                            ? MultiwardenStrings.noDuplicatesDescription
                            : MultiwardenStrings.duplicatesDescription,
                        icon: SharedAsset.Icons.copy24,
                    )
                }
            }
        }
    }

    /// What the password check found.
    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                if store.state.passwords == .checking {
                    ProgressView()
                        .accessibilityHidden(true)
                }
                Text(summaryTitle)
                    .styleGuide(.title3, weight: .semibold)
                    .foregroundColor(SharedAsset.Colors.textPrimary.swiftUIColor)
                    .accessibilityIdentifier("MultiwardenHealthSummary")
            }

            if store.state.passwords == .failed {
                hint(MultiwardenStrings.healthScanFailedDescription)

                AsyncButton(Localizations.tryAgain) {
                    await store.perform(.tryAgainTapped)
                }
                .buttonStyle(.secondary())
                .padding(.top, 8)
            } else if store.state.accounts.count > 1 {
                hint(MultiwardenStrings.healthAccounts(store.state.accounts.count))
            }
        }
        .padding(.horizontal, 12)
    }

    /// What the password check found, in one line.
    private var summaryTitle: String {
        switch store.state.passwords {
        case let .checked(atRisk, totalCount):
            let count = atRisk.values.reduce(0) { $0 + $1.count }
            return count == 0
                ? MultiwardenStrings.vaultIsHealthy
                : MultiwardenStrings.passwordsNeedFixing(count, of: totalCount)
        case .checking:
            return MultiwardenStrings.scanningVault
        case .failed:
            return MultiwardenStrings.healthScanFailed
        }
    }

    /// A row that opens a list.
    ///
    /// - Parameters:
    ///   - section: The list.
    ///   - count: How many logins it has.
    ///   - description: What it lists.
    ///   - icon: The icon while it has any.
    ///
    private func sectionRow(
        _ section: MultiwardenHealthSection,
        count: Int,
        description: String? = nil,
        icon: SharedImageAsset,
    ) -> some View {
        Button {
            store.send(.sectionTapped(section))
        } label: {
            HStack(spacing: 12) {
                Image(asset: count == 0 ? SharedAsset.Icons.check24 : icon)
                    .imageStyle(.rowIcon)
                    .accessibilityHidden(true)
                rowText(section.title, details: description)
                Text("\(count)")
                    .styleGuide(.body)
                    .foregroundColor(SharedAsset.Colors.textSecondary.swiftUIColor)
                SharedAsset.Icons.chevronRight16.swiftUIImage
                    .imageStyle(.accessoryIcon16)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, description == nil ? 19 : 9)
        }
        .accessibilityIdentifier("MultiwardenHealthRow")
    }

    // MARK: Lists

    /// The duplicates: first those that can be merged, by account, then those left to the user.
    private var duplicates: some View {
        LazyVStack(alignment: .leading, spacing: 16) {
            hint(store.state.duplicateCount == 0 ? MultiwardenStrings.noDuplicates : MultiwardenStrings.duplicatesHint)
                .padding(.horizontal, 12)

            if !store.state.readyGroups.isEmpty {
                SectionHeaderView("\(MultiwardenStrings.readyToMerge) (\(store.state.readyGroups.count))")

                if store.state.readyGroups.count > 1 {
                    Button(MultiwardenStrings.mergeAll(store.state.readyGroups.count)) {
                        store.send(.mergeAllTapped)
                    }
                    .buttonStyle(.secondary())
                    .accessibilityIdentifier("MultiwardenMergeAllButton")
                }

                ForEach(store.state.accounts, id: \.scope.userId) { account in
                    readyGroups(in: account)
                }
            }

            if !store.state.manualGroups.isEmpty {
                SectionHeaderView("\(MultiwardenStrings.checkByHand) (\(store.state.manualGroups.count))")

                ForEach(store.state.manualGroups) { group in
                    groupView(group)
                }
            }
        }
    }

    /// The logins with a password at risk.
    ///
    /// - Parameter risk: The risk.
    ///
    @ViewBuilder
    private func passwords(at risk: MultiwardenPasswordRisk) -> some View {
        if case let .checked(atRisk, _) = store.state.passwords {
            let items = atRisk[risk] ?? []
            VStack(alignment: .leading, spacing: 16) {
                hint(items.isEmpty ? risk.noneDescription : risk.description)
                    .padding(.horizontal, 12)

                if !items.isEmpty {
                    ContentBlock(dividerLeadingPadding: 16) {
                        ForEach(items) { item in
                            itemRow(item)
                        }
                    }
                }
            }
        } else {
            summary
        }
    }

    /// The duplicates that can be merged in an account, below the account's name.
    ///
    /// - Parameter account: The account.
    ///
    @ViewBuilder
    private func readyGroups(in account: MultiwardenAccount) -> some View {
        let groups = store.state.readyGroups(in: account)
        if !groups.isEmpty {
            if store.state.accounts.count > 1 {
                HStack(spacing: 8) {
                    MultiwardenAccountAvatar(account: account)
                        .accessibilityHidden(true)
                    Text(account.scope.name)
                        .styleGuide(.subheadline)
                        .foregroundColor(SharedAsset.Colors.textPrimary.swiftUIColor)
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
            }

            ForEach(groups) { group in
                groupView(group)
            }
        }
    }

    // MARK: Rows

    /// The avatars of the accounts that something is in.
    ///
    /// - Parameter accounts: The accounts.
    ///
    private func badges(for accounts: [MultiwardenAccount]) -> some View {
        HStack(spacing: 4) {
            ForEach(store.state.badges(for: accounts), id: \.scope.userId) { account in
                MultiwardenAccountAvatar(account: account)
            }
        }
    }

    /// A duplicate login on one line. It opens to show its copies, and what a merge does with each.
    ///
    /// - Parameter group: The duplicate.
    ///
    private func groupView(_ group: MultiwardenHealthState.Group) -> some View {
        let isOpen = store.state.openGroupIds.contains(group.id)
        return ContentBlock(dividerLeadingPadding: 16) {
            HStack(spacing: 12) {
                Button {
                    store.send(.groupTapped(id: group.id))
                } label: {
                    HStack(spacing: 12) {
                        rowText(
                            group.site,
                            details: group.reason
                                ?? "\(MultiwardenStrings.copies(group.items.count)) · \(group.username)",
                        )
                        if group.reason != nil {
                            badges(for: group.accounts)
                        }
                        SharedAsset.Icons.chevronDown16.swiftUIImage
                            .imageStyle(.accessoryIcon16)
                            .rotationEffect(.degrees(isOpen ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityIdentifier("MultiwardenHealthGroup")

                if group.reason == nil {
                    Button(MultiwardenStrings.merge) {
                        store.send(.mergeTapped(groupId: group.id))
                    }
                    .buttonStyle(.secondary(shouldFillWidth: false, size: .small))
                    .accessibilityIdentifier("MultiwardenMergeButton")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)

            if isOpen {
                ForEach(group.items) { item in
                    itemRow(item)
                }
            }
        }
    }

    /// An explanation.
    ///
    /// - Parameter text: The explanation.
    ///
    private func hint(_ text: String) -> some View {
        Text(text)
            .styleGuide(.subheadline)
            .foregroundColor(SharedAsset.Colors.textSecondary.swiftUIColor)
    }

    /// A login, which opens when it is tapped, with what a merge does with it or else the account
    /// it is in.
    ///
    /// - Parameter item: The login.
    ///
    private func itemRow(_ item: MultiwardenHealthState.Item) -> some View {
        Button {
            store.send(.itemTapped(item))
        } label: {
            HStack(spacing: 12) {
                rowText(item.name, details: item.details)
                switch item.outcome {
                case .keep:
                    PillBadgeView(text: MultiwardenStrings.keep, style: .success)
                case .trash:
                    PillBadgeView(text: MultiwardenStrings.toTrash, style: .warning)
                case nil:
                    badges(for: [item.account])
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
        }
        .accessibilityIdentifier("MultiwardenHealthItem")
    }

    /// The text of a row.
    ///
    /// - Parameters:
    ///   - title: The first line.
    ///   - details: The text below it.
    ///
    private func rowText(_ title: String, details: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .styleGuide(.body)
                .foregroundColor(SharedAsset.Colors.textPrimary.swiftUIColor)
                .lineLimit(1)
            if let details, !details.isEmpty {
                Text(details)
                    .styleGuide(.subheadline)
                    .foregroundColor(SharedAsset.Colors.textSecondary.swiftUIColor)
                    .lineLimit(2)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - MultiwardenPasswordRisk

private extension MultiwardenPasswordRisk {
    /// What to do about it.
    var description: String {
        switch self {
        case .exposed:
            MultiwardenStrings.exposedPasswordsDescription
        case .reused:
            MultiwardenStrings.reusedPasswordsDescription
        case .weak:
            MultiwardenStrings.weakPasswordsDescription
        }
    }

    /// The icon of its row.
    var icon: SharedImageAsset {
        switch self {
        case .exposed:
            SharedAsset.Icons.warning24
        case .reused:
            SharedAsset.Icons.arrowSync24
        case .weak:
            SharedAsset.Icons.unlocked24
        }
    }

    /// The text when no password has it.
    var noneDescription: String {
        switch self {
        case .exposed:
            MultiwardenStrings.exposedPasswordsNone
        case .reused:
            MultiwardenStrings.reusedPasswordsNone
        case .weak:
            MultiwardenStrings.weakPasswordsNone
        }
    }
}
