import BitwardenKit
import Foundation

// MARK: - MultiwardenSettingsProcessor

/// Multiwarden: the processor for the Multiwarden settings page.
///
final class MultiwardenSettingsProcessor: StateProcessor<MultiwardenSettingsState, MultiwardenSettingsAction, Void> {
    // MARK: Properties

    /// Multiwarden for iOS on GitHub.
    private let repositoryURL = "https://github.com/multiwarden/ios"

    /// The settings shown on the page.
    private let settings: MultiwardenSettings

    // MARK: Initialization

    /// Creates the processor.
    ///
    /// - Parameters:
    ///   - bundle: The app, for its version. Its version is Bitwarden's and its build number is
    ///     Multiwarden's release (see `multiwarden/version.json`).
    ///   - settings: The settings shown on the page.
    ///
    init(bundle: BundleProtocol = Bundle.main, settings: MultiwardenSettings = .shared) {
        self.settings = settings
        super.init(state: MultiwardenSettingsState(
            bitwardenVersion: bundle.appVersion,
            isHidePremiumNoticesOn: settings.hidePremiumNotices,
            isRememberSaveAccountOn: settings.rememberSaveAccount,
            version: "\(bundle.appVersion).\(bundle.buildNumber)",
        ))
    }

    // MARK: Methods

    override func receive(_ action: MultiwardenSettingsAction) {
        switch action {
        case .basedOnTapped:
            state.url = URL(string: "https://github.com/bitwarden/ios/releases/tag/v\(state.bitwardenVersion)-bwpm")
        case .clearURL:
            state.url = nil
        case let .hidePremiumNoticesChanged(isOn):
            settings.hidePremiumNotices = isOn
            state.isHidePremiumNoticesOn = isOn
        case .releaseNotesTapped:
            state.url = URL(string: "\(repositoryURL)/releases/tag/v\(state.version)")
        case let .rememberSaveAccountChanged(isOn):
            settings.rememberSaveAccount = isOn
            state.isRememberSaveAccountOn = isOn
        case .reportIssueTapped:
            state.url = URL(string: "\(repositoryURL)/issues/new/choose")
        case .sourceTapped:
            state.url = URL(string: repositoryURL)
        }
    }
}
