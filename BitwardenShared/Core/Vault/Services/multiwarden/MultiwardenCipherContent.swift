// swiftlint:disable:this file_name

import BitwardenSdk
import Foundation

// MARK: - CipherView

/// Multiwarden: copying an item to another account, and checking the copy.
///
extension CipherView {
    // MARK: Properties

    /// This item as a new personal item of another account: the same content, without its place in the
    /// vault, its attachments and the key that belongs to its own account.
    var multiwardenPersonalCopy: CipherView {
        multiwardenCopy(login: login)
    }

    // MARK: Methods

    /// Whether two decrypted items hold the same data: every field, passkey, custom field and earlier
    /// password. Attachments are compared separately.
    ///
    /// - Parameter other: The other item.
    ///
    func multiwardenHasSameContent(as other: CipherView) -> Bool {
        multiwardenContent == other.multiwardenContent
    }

    /// Returns this item with what a merge can change.
    ///
    /// - Parameters:
    ///   - favorite: Whether it is a favorite.
    ///   - folderId: The folder it is in.
    ///   - reprompt: Whether it asks for the master password.
    ///   - uris: The websites.
    ///
    func multiwardenUpdate(
        favorite: Bool,
        folderId: String?,
        reprompt: BitwardenSdk.CipherRepromptType,
        uris: [LoginUriView],
    ) -> CipherView {
        CipherView(
            id: id,
            organizationId: organizationId,
            folderId: folderId,
            collectionIds: collectionIds,
            key: key,
            name: name,
            notes: notes,
            type: type,
            login: login?.multiwardenUpdate(uris: uris),
            identity: identity,
            card: card,
            secureNote: secureNote,
            sshKey: sshKey,
            bankAccount: bankAccount,
            driversLicense: driversLicense,
            passport: passport,
            favorite: favorite,
            reprompt: reprompt,
            organizationUseTotp: organizationUseTotp,
            edit: edit,
            permissions: permissions,
            viewPassword: viewPassword,
            localData: localData,
            attachments: attachments,
            attachmentDecryptionFailures: attachmentDecryptionFailures,
            fields: fields,
            passwordHistory: passwordHistory,
            creationDate: creationDate,
            deletedDate: deletedDate,
            revisionDate: revisionDate,
            archivedDate: archivedDate,
            partial: partial,
        )
    }

    // MARK: Private

    /// The data in this item, without differences between how servers return what is empty.
    private var multiwardenContent: CipherView {
        multiwardenCopy(
            creationDate: .distantPast,
            fields: fields ?? [],
            login: login?.multiwardenContent,
            notes: notes ?? "",
            passwordHistory: (passwordHistory ?? []).map { entry in
                PasswordHistoryView(password: entry.password, lastUsedDate: entry.lastUsedDate.multiwardenSeconds)
            },
            revisionDate: .distantPast,
        )
    }

    /// Returns this item without what belongs to its account, and with the given data.
    ///
    private func multiwardenCopy(
        creationDate: Date? = nil,
        fields: [FieldView]? = nil,
        login: BitwardenSdk.LoginView?,
        notes: String? = nil,
        passwordHistory: [PasswordHistoryView]? = nil,
        revisionDate: Date? = nil,
    ) -> CipherView {
        CipherView(
            id: nil,
            organizationId: nil,
            folderId: nil,
            collectionIds: [],
            key: nil,
            name: name,
            notes: notes ?? self.notes,
            type: type,
            login: login,
            identity: identity,
            card: card,
            secureNote: secureNote,
            sshKey: sshKey,
            bankAccount: bankAccount,
            driversLicense: driversLicense,
            passport: passport,
            favorite: favorite,
            reprompt: reprompt,
            organizationUseTotp: false,
            edit: true,
            permissions: nil,
            viewPassword: true,
            localData: nil,
            attachments: nil,
            attachmentDecryptionFailures: nil,
            fields: fields ?? self.fields,
            passwordHistory: passwordHistory ?? self.passwordHistory,
            creationDate: creationDate ?? self.creationDate,
            deletedDate: nil,
            revisionDate: revisionDate ?? self.revisionDate,
            archivedDate: nil,
            partial: partial,
        )
    }
}

// MARK: - LoginView

private extension BitwardenSdk.LoginView {
    /// Returns this login with other websites.
    ///
    func multiwardenUpdate(uris: [LoginUriView]) -> BitwardenSdk.LoginView {
        BitwardenSdk.LoginView(
            username: username,
            password: password,
            passwordRevisionDate: passwordRevisionDate,
            uris: uris,
            totp: totp,
            autofillOnPageLoad: autofillOnPageLoad,
            fido2Credentials: fido2Credentials,
        )
    }

    /// The data in this login, without differences between how servers return what is empty.
    var multiwardenContent: BitwardenSdk.LoginView {
        BitwardenSdk.LoginView(
            username: username ?? "",
            password: password ?? "",
            passwordRevisionDate: passwordRevisionDate?.multiwardenSeconds,
            // The checksum is added when an item is encrypted, so an older original may not have it.
            uris: (uris ?? []).map { LoginUriView(uri: $0.uri, match: $0.match, uriChecksum: nil) },
            totp: totp ?? "",
            autofillOnPageLoad: autofillOnPageLoad,
            fido2Credentials: (fido2Credentials ?? []).map(\.multiwardenContent),
        )
    }
}

// MARK: - Fido2CredentialView

private extension Fido2CredentialView {
    /// The data in this passkey, with its date in whole seconds.
    var multiwardenContent: Fido2CredentialView {
        Fido2CredentialView(
            credentialId: credentialId,
            keyType: keyType,
            keyAlgorithm: keyAlgorithm,
            keyCurve: keyCurve,
            keyValue: keyValue,
            rpId: rpId,
            userHandle: userHandle,
            userName: userName,
            counter: counter,
            rpName: rpName,
            userDisplayName: userDisplayName,
            discoverable: discoverable,
            creationDate: creationDate.multiwardenSeconds,
        )
    }
}

// MARK: - Date

private extension Date {
    /// The date in whole seconds: servers and apps keep different fractions of a second.
    var multiwardenSeconds: Date {
        Date(timeIntervalSince1970: timeIntervalSince1970.rounded(.down))
    }
}
