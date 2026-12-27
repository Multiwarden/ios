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
        fido2Credentials: [Fido2CredentialView]? = nil,
        fields: [FieldView]? = nil,
        notes: String? = nil,
        organizationId: String? = nil,
        password: String? = "password",
        totp: String? = nil,
        uri: String? = "https://example.com",
        username: String = "user",
    ) -> MultiwardenOwnedLogin {
        MultiwardenOwnedLogin(
            account: account,
            cipher: .fixture(
                attachments: attachments,
                deletedDate: deletedDate,
                fields: fields,
                id: id,
                login: .fixture(
                    fido2Credentials: fido2Credentials,
                    password: password,
                    uris: uri.map { [LoginUriView(uri: $0, match: nil, uriChecksum: nil)] },
                    username: username,
                    totp: totp,
                ),
                name: id,
                notes: notes,
                organizationId: organizationId,
                revisionDate: Date(year: 2024, month: 1, day: day),
            ),
        )
    }
}
