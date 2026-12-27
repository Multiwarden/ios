import BitwardenKit
import BitwardenResources
import SwiftUI

// MARK: - MultiwardenSettingsView

/// Multiwarden: the page with the settings that only exist in Multiwarden, and about Multiwarden.
///
struct MultiwardenSettingsView: View {
    // MARK: Properties

    /// An object used to open URLs from this view.
    @Environment(\.openURL) private var openURL

    /// The `Store` for this view.
    @ObservedObject var store: Store<
        MultiwardenSettingsState,
        MultiwardenSettingsAction,
        MultiwardenSettingsEffect,
    >

    // MARK: View

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            accountsSection

            interfaceSection

            aboutSection
        }
        .scrollView()
        .navigationBar(title: MultiwardenStrings.settingsTitle, titleDisplayMode: .inline)
        .task { await store.perform(.appeared) }
        .onDisappear { store.send(.disappeared) }
        .onChange(of: store.state.url) { newValue in
            guard let url = newValue else { return }
            openURL(url)
            store.send(.clearURL)
        }
    }

    // MARK: Private Views

    /// What Multiwarden is, its version and its links.
    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeaderView(MultiwardenStrings.aboutSection)

            Text(MultiwardenStrings.aboutIOS)
                .styleGuide(.subheadline)
                .foregroundColor(Color(asset: SharedAsset.Colors.textSecondary))
                .padding(.horizontal, 12)

            ContentBlock(dividerLeadingPadding: 16) {
                valueRow(MultiwardenStrings.version, value: store.state.version, action: .releaseNotesTapped)
                    .accessibilityIdentifier("MultiwardenVersionRow")

                valueRow(MultiwardenStrings.basedOn, value: store.state.bitwardenVersion, action: .basedOnTapped)
                    .accessibilityIdentifier("MultiwardenBasedOnRow")

                linkRow(MultiwardenStrings.viewOnGitHub, action: .sourceTapped)
                    .accessibilityIdentifier("MultiwardenSourceRow")

                linkRow(MultiwardenStrings.releaseNotes, action: .releaseNotesTapped)
                    .accessibilityIdentifier("MultiwardenReleaseNotesRow")

                linkRow(MultiwardenStrings.reportIssue, action: .reportIssueTapped)
                    .accessibilityIdentifier("MultiwardenReportIssueRow")
            }
        }
    }

    /// How Multiwarden uses several accounts.
    private var accountsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeaderView(MultiwardenStrings.accountsSection)

            BitwardenToggle(
                MultiwardenStrings.rememberSaveAccount,
                footer: MultiwardenStrings.rememberSaveAccountHint,
                isOn: store.binding(
                    get: \.isRememberSaveAccountOn,
                    send: MultiwardenSettingsAction.rememberSaveAccountChanged,
                ),
                accessibilityIdentifier: "MultiwardenRememberSaveAccountSwitch",
            )
            .contentBlock()

            BitwardenToggle(
                MultiwardenStrings.preferLastAccount,
                footer: MultiwardenStrings.preferLastAccountHint,
                isOn: store.binding(
                    get: \.isPreferLastUsedAccountOn,
                    send: MultiwardenSettingsAction.preferLastUsedAccountChanged,
                ),
                accessibilityIdentifier: "MultiwardenPreferLastAccountSwitch",
            )
            .contentBlock()

            ForEach(store.state.accounts) { account in
                accountBlock(account)
            }
        }
    }

    /// What Multiwarden shows.
    private var interfaceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeaderView(MultiwardenStrings.interfaceSection)

            BitwardenToggle(
                MultiwardenStrings.hidePremiumNotices,
                footer: MultiwardenStrings.hidePremiumNoticesHint,
                isOn: store.binding(
                    get: \.isHidePremiumNoticesOn,
                    send: MultiwardenSettingsAction.hidePremiumNoticesChanged,
                ),
                accessibilityIdentifier: "MultiwardenHidePremiumNoticesSwitch",
            )
            .contentBlock()
        }
    }

    // MARK: Private Methods

    /// What the user can choose for one account: its own name, and whether AutoFill suggests its
    /// items.
    ///
    /// - Parameter account: The account.
    /// - Returns: The block.
    ///
    private func accountBlock(_ account: MultiwardenSettingsState.Account) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(account.email)
                .styleGuide(.subheadlineSemibold)
                .foregroundColor(SharedAsset.Colors.textPrimary.swiftUIColor)
                .padding(.horizontal, 12)
                .padding(.top, 8)

            ContentBlock {
                BitwardenTextField(
                    title: MultiwardenStrings.accountName,
                    text: Binding(
                        get: { account.name },
                        set: { store.send(.accountNameChanged($0, userId: account.id)) },
                    ),
                    footer: MultiwardenStrings.accountNameHint,
                    accessibilityIdentifier: "MultiwardenAccountNameEntry",
                )

                BitwardenToggle(
                    MultiwardenStrings.accountAutofill,
                    footer: MultiwardenStrings.accountAutofillHint,
                    isOn: Binding(
                        get: { account.isSuggested },
                        set: { store.send(.accountSuggestedChanged($0, userId: account.id)) },
                    ),
                    accessibilityIdentifier: "MultiwardenAccountAutofillSwitch",
                )
            }
        }
    }

    /// A row that opens a web page.
    ///
    /// - Parameters:
    ///   - name: The name of the row.
    ///   - action: The action to send when the row is tapped.
    /// - Returns: The row.
    ///
    private func linkRow(_ name: String, action: MultiwardenSettingsAction) -> some View {
        SettingsListItem(name) {
            store.send(action)
        } trailingContent: {
            SharedAsset.Icons.externalLink24.swiftUIImage
                .imageStyle(.rowIcon)
        }
    }

    /// A row that shows a value and opens a web page.
    ///
    /// - Parameters:
    ///   - name: The name of the row.
    ///   - value: The value of the row.
    ///   - action: The action to send when the row is tapped.
    /// - Returns: The row.
    ///
    private func valueRow(_ name: String, value: String, action: MultiwardenSettingsAction) -> some View {
        SettingsListItem(name) {
            store.send(action)
        } trailingContent: {
            Text(value)
        }
    }
}

// MARK: - Previews

#if DEBUG
#Preview {
    NavigationView {
        MultiwardenSettingsView(store: Store(processor: StateProcessor(state: MultiwardenSettingsState(
            accounts: [.init(email: "user@example.com", id: "1", name: "Work")],
            bitwardenVersion: "2026.12.0",
            version: "2026.12.0.1",
        ))))
    }
}
#endif
