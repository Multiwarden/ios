// swiftlint:disable:this file_name

import BitwardenKit
import BitwardenResources
import SwiftUI

// MARK: - MultiwardenAccountAvatar

/// Multiwarden: the avatar of the account an item belongs to, shown on its row while a list has the
/// items of several accounts.
///
struct MultiwardenAccountAvatar: View {
    // MARK: Properties

    /// The account.
    let account: MultiwardenAccount

    // MARK: View

    var body: some View {
        Text(account.initials ?? "··")
            .styleGuide(.caption2, weight: .semibold)
            .foregroundColor(account.color.isLight() ? .black : .white)
            .frame(width: 24, height: 24)
            .background(account.color)
            .clipShape(Circle())
            .accessibilityLabel(account.scope.name)
            .accessibilityIdentifier("MultiwardenAccountAvatar")
    }
}

// MARK: - MultiwardenCombinedAvatars

/// Multiwarden: the avatars of the accounts that Combined shows, overlapping, at most three.
///
struct MultiwardenCombinedAvatars: View {
    // MARK: Properties

    /// The unlocked accounts.
    let accounts: [ProfileSwitcherItem]

    // MARK: View

    var body: some View {
        HStack(spacing: -8) {
            ForEach(accounts.prefix(3), id: \.userId) { account in
                Text(account.userInitials ?? "··")
                    .styleGuide(.caption2, weight: .semibold)
                    .foregroundColor(account.profileIconTextColor)
                    .frame(width: 24, height: 24)
                    .background(account.color)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(SharedAsset.Colors.backgroundSecondary.swiftUIColor, lineWidth: 1.5))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - MultiwardenCombinedRow

/// Multiwarden: "Combined" at the top of the vault's account switcher.
///
struct MultiwardenCombinedRow: View {
    // MARK: Properties

    /// The unlocked accounts, which Combined shows.
    let accounts: [ProfileSwitcherItem]

    /// Whether Combined is on.
    let isOn: Bool

    /// Turns Combined on.
    let action: () async -> Void

    // MARK: View

    var body: some View {
        AsyncButton {
            await action()
        } label: {
            VStack(spacing: 0) {
                HStack(spacing: 16) {
                    MultiwardenCombinedAvatars(accounts: accounts)

                    VStack(alignment: .leading, spacing: 0) {
                        Text(MultiwardenStrings.combined)
                            .styleGuide(.body)
                            .foregroundColor(SharedAsset.Colors.textPrimary.swiftUIColor)
                        Text(MultiwardenStrings.combinedDescription)
                            .styleGuide(.subheadline)
                            .foregroundColor(SharedAsset.Colors.textSecondary.swiftUIColor)
                    }
                    .multilineTextAlignment(.leading)

                    Spacer()

                    if isOn {
                        SharedAsset.Icons.checkCircle24.swiftUIImage
                            .imageStyle(.rowIcon(color: SharedAsset.Colors.iconSecondary.swiftUIColor))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)

                Divider()
                    .padding(.leading, 60)
            }
            .background(isOn
                ? SharedAsset.Colors.badgeInfoBackground.swiftUIColor
                : SharedAsset.Colors.backgroundSecondary.swiftUIColor)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("MultiwardenCombinedCell")
    }
}

// MARK: - MultiwardenAccountBanner

/// Multiwarden: says at the top of an item's screen which account it is in, and closes the screen
/// when that account is locked. Bitwarden only does that for the active account.
///
private struct MultiwardenAccountBanner: ViewModifier {
    // MARK: Properties

    /// The account the screen was opened for, or `nil` if only one account is shown.
    let scope: MultiwardenAccountScope?

    /// Closes the screen.
    let close: () -> Void

    // MARK: View

    func body(content: Content) -> some View {
        if let scope {
            content
                .safeAreaInset(edge: .top, spacing: 0) {
                    Text("\(MultiwardenStrings.vault) \(scope.name)")
                        .styleGuide(.subheadline)
                        .foregroundColor(SharedAsset.Colors.textSecondary.swiftUIColor)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .background(SharedAsset.Colors.backgroundSecondary.swiftUIColor)
                        .accessibilityIdentifier("MultiwardenAccountBanner")
                }
                .task {
                    guard let combined = MultiwardenCombinedVault.shared else { return }
                    await combined.waitUntilLocked(userId: scope.userId)
                    guard !Task.isCancelled else { return }
                    close()
                }
        } else {
            content
        }
    }
}

extension View {
    /// Multiwarden: says which account the screen is for, if it was opened for a particular one.
    ///
    /// - Parameters:
    ///   - scope: The account the screen was opened for.
    ///   - close: Closes the screen, when that account is locked.
    ///
    func multiwardenAccountBanner(
        _ scope: MultiwardenAccountScope?,
        close: @escaping () -> Void,
    ) -> some View {
        modifier(MultiwardenAccountBanner(scope: scope, close: close))
    }
}
