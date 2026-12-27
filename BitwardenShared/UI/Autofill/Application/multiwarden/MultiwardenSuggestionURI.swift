// swiftlint:disable:this file_name

import AuthenticationServices

// MARK: - AppExtensionDelegate

extension AppExtensionDelegate {
    /// Multiwarden: the website of the QuickType suggestion that is being filled in, or `nil` when the
    /// extension was opened for something else. `uri` only has the website of a list.
    var multiwardenSuggestionURI: String? {
        guard let mode = (self as? CredentialProviderExtensionDelegate)?.extensionMode else { return nil }
        switch mode {
        case let .autofillCredential(identity, _):
            return identity.serviceIdentifier.normalizedURI
        case let .autofillFido2Credential(request, _):
            guard #available(iOSApplicationExtension 17.0, *),
                  let identity = (request as? ASPasskeyCredentialRequest)?
                  .credentialIdentity as? ASPasskeyCredentialIdentity else { return nil }
            return identity.relyingPartyIdentifier
        case let .autofillOTPCredential(identity, _):
            guard #available(iOSApplicationExtension 18.0, *),
                  let identity = identity as? ASOneTimeCodeCredentialIdentity else { return nil }
            return identity.serviceIdentifier.normalizedURI
        default:
            return nil
        }
    }
}
