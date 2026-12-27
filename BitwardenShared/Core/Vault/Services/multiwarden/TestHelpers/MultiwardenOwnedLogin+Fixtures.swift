import BitwardenSdk
import Foundation

@testable import BitwardenShared
@testable import BitwardenSharedMocks

extension MultiwardenOwnedLogin {
    /// A login of an account, changed on a day in January 2024.
    static func fixture(
        _ id: String,
        account: MultiwardenAccount = .fixture(),
        attachments: [AttachmentView]? = nil,
        day: Int = 1,
        deletedDate: Date? = nil,
        favorite: Bool = false,
        fido2Credentials: [Fido2CredentialView]? = nil,
        fields: [FieldView]? = nil,
        folderId: String? = nil,
        match: BitwardenSdk.UriMatchType? = nil,
        notes: String? = nil,
        organizationId: String? = nil,
        password: String? = "password",
        passwordHistory: [PasswordHistoryView]? = nil,
        reprompt: BitwardenSdk.CipherRepromptType = .none,
        totp: String? = nil,
        uri: String? = "https://example.com",
        username: String = "user",
    ) -> MultiwardenOwnedLogin {
        MultiwardenOwnedLogin(
            account: account,
            cipher: .fixture(
                attachments: attachments,
                deletedDate: deletedDate,
                favorite: favorite,
                fields: fields,
                folderId: folderId,
                id: id,
                login: .fixture(
                    fido2Credentials: fido2Credentials,
                    password: password,
                    uris: uri.map { [LoginUriView(uri: $0, match: match, uriChecksum: nil)] },
                    username: username,
                    totp: totp,
                ),
                name: id,
                notes: notes,
                organizationId: organizationId,
                passwordHistory: passwordHistory,
                reprompt: reprompt,
                revisionDate: Date(year: 2024, month: 1, day: day),
            ),
        )
    }
}
