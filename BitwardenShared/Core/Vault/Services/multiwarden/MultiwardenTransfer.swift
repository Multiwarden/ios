import BitwardenKit
import BitwardenSdk
import CryptoKit
import Foundation

// MARK: - MultiwardenTransfer

/// Multiwarden: copies an item to another unlocked account, or moves it there. The item is decrypted
/// on this device and encrypted again with the other account's key, so it works across servers too.
/// The original is only ever put in the trash, and only after the copy on the server was read back and
/// found complete.
///
@MainActor
final class MultiwardenTransfer {
    // MARK: Types

    /// How a transfer ended.
    enum Result: Equatable {
        /// The copy is complete.
        case copied

        /// Nothing changed: the original is untouched and there is no copy.
        case failed

        /// The original is untouched, but an incomplete copy could not be removed.
        case failedWithLeftover

        /// The copy is complete and the original is in the trash.
        case moved

        /// The copy is complete, but the original is still in its account.
        case originalKept
    }

    /// Why a transfer stops.
    private enum TransferError: Error {
        /// The copy isn't the same as the original.
        case differentCopy

        /// The item can't be read completely.
        case incompleteItem

        /// The item has to stay where it is, or its passwords are hidden.
        case notAllowed

        /// The original was changed elsewhere in the meantime.
        case originalChanged
    }

    // MARK: Static Properties

    /// The instance the app uses, set up by `ServiceContainer`. It is `nil` in tests.
    nonisolated(unsafe) static var shared: MultiwardenTransfer?

    // MARK: Properties

    private let cipherService: CipherService
    private let combinedVault: MultiwardenCombinedVault
    private let errorReporter: ErrorReporter
    private let policyService: PolicyService
    private let vaultRepository: VaultRepository

    // MARK: Initialization

    /// Creates the transfer.
    ///
    /// - Parameters:
    ///   - cipherService: Reads items from the server.
    ///   - combinedVault: The unlocked accounts.
    ///   - errorReporter: Logs errors.
    ///   - policyService: What an account's organizations allow.
    ///   - vaultRepository: Reads and changes the items of the account in scope.
    ///
    init(
        cipherService: CipherService,
        combinedVault: MultiwardenCombinedVault,
        errorReporter: ErrorReporter,
        policyService: PolicyService,
        vaultRepository: VaultRepository,
    ) {
        self.cipherService = cipherService
        self.combinedVault = combinedVault
        self.errorReporter = errorReporter
        self.policyService = policyService
        self.vaultRepository = vaultRepository
    }

    // MARK: Methods

    /// Whether an item of the account the code acts for has another unlocked account to go to. Whether
    /// organizations allow it is only looked at once the user asks for it.
    ///
    /// - Parameter cipher: The item.
    ///
    static func isOffered(for cipher: CipherView) async -> Bool {
        guard let shared, cipher.deletedDate == nil else { return false }
        return await shared.combinedVault.unlockedAccounts().count > 1
    }

    /// The account the code acts for, and the accounts that may hold a personal copy of its item,
    /// going by their own organizations. None when the item itself may not be copied.
    ///
    /// - Parameter cipher: The item.
    ///
    func accounts(for cipher: CipherView) async -> (source: MultiwardenAccount, targets: [MultiwardenAccount])? {
        let current = MultiwardenAccountScope.current
        let accounts = await combinedVault.unlockedAccounts()
        guard let source = accounts.first(where: { account in
            current.map { $0.userId == account.scope.userId } ?? account.scope.isActiveAccount
        }) else {
            return nil
        }
        guard await isCopyAllowed(cipher, in: source) else { return (source, []) }

        var targets = [MultiwardenAccount]()
        for account in accounts where account.scope.userId != source.scope.userId {
            guard await isPersonalItemAllowed(type: cipher.type, in: account) else { continue }
            targets.append(account)
        }
        return (source, targets)
    }

    /// Copies an item to another account and, when it is a move, then puts the original in the trash.
    /// Goes on when the screen that asked for it closes.
    ///
    /// - Parameters:
    ///   - id: The item's ID.
    ///   - source: The account it is in.
    ///   - target: The account it goes to.
    ///   - isMove: Whether to put the original in the trash.
    ///
    func transfer(
        itemId id: String,
        from source: MultiwardenAccount,
        to target: MultiwardenAccount,
        isMove: Bool,
    ) async -> Result {
        await Task {
            do {
                let original = try await MultiwardenAccountScope.run(source.scope) { try await fetch(id) }
                guard original.viewPassword, !isMove || original.organizationId == nil else {
                    throw TransferError.notAllowed
                }
                let result = await copy(original, itemId: id, from: source, to: target)
                guard result == .copied, isMove else { return result }
                return await removeOriginal(original, itemId: id, in: source) ? .moved : .originalKept
            } catch {
                errorReporter.log(error: error)
                return .failed
            }
        }.value
    }

    /// The item as the server has it, which can be newer than what this device last synced.
    ///
    /// - Parameter id: The item's ID, in the account in scope.
    ///
    func fetch(_ id: String) async throws -> CipherView {
        try await cipherService.syncCipherWithServer(withId: id)
        guard let cipher = try await vaultRepository.fetchCipher(withId: id),
              !cipher.partial,
              cipher.attachmentDecryptionFailures?.isEmpty != false else {
            throw TransferError.incompleteItem
        }
        return cipher
    }

    // MARK: Private Methods

    /// Stores the copy and checks it. When that fails, the copy is removed again.
    ///
    private func copy(
        _ original: CipherView,
        itemId id: String,
        from source: MultiwardenAccount,
        to target: MultiwardenAccount,
    ) async -> Result {
        var copyId: String?
        do {
            try await MultiwardenAccountScope.run(target.scope) {
                copyId = try await vaultRepository.addCipher(original.multiwardenPersonalCopy).id
                guard let copyId else { throw TransferError.incompleteItem }

                var copy = try await fetch(copyId)
                var files = [TransferFile]()
                // One at a time, so that only one file is in memory.
                for attachment in original.attachments ?? [] {
                    let (file, data) = try await MultiwardenAccountScope.run(source.scope) {
                        try await read(attachment, of: original)
                    }
                    copy = try await vaultRepository.saveAttachment(
                        cipherView: copy,
                        fileData: data,
                        fileName: file.name,
                    )
                    files.append(file)
                }

                copy = try await fetch(copyId)
                var copiedFiles = [TransferFile]()
                for attachment in copy.attachments ?? [] {
                    let (file, _) = try await read(attachment, of: copy)
                    copiedFiles.append(file)
                }
                guard copy.multiwardenHasSameContent(as: original), copiedFiles.sorted() == files.sorted() else {
                    throw TransferError.differentCopy
                }
            }
            return .copied
        } catch {
            errorReporter.log(error: error)
            guard let copyId else { return .failed }
            return await removeCopy(copyId, in: target) ? .failed : .failedWithLeftover
        }
    }

    /// Removes an incomplete copy.
    ///
    /// - Returns: Whether it is gone.
    ///
    private func removeCopy(_ id: String, in account: MultiwardenAccount) async -> Bool {
        do {
            try await MultiwardenAccountScope.run(account.scope) { try await vaultRepository.deleteCipher(id) }
            return true
        } catch {
            errorReporter.log(error: error)
            return false
        }
    }

    /// Puts the original in the trash, unless it was changed elsewhere in the meantime.
    ///
    /// - Returns: Whether it is in the trash.
    ///
    private func removeOriginal(
        _ original: CipherView,
        itemId id: String,
        in account: MultiwardenAccount,
    ) async -> Bool {
        do {
            try await MultiwardenAccountScope.run(account.scope) {
                let current = try await fetch(id)
                guard current.deletedDate == nil,
                      current.multiwardenHasSameContent(as: original),
                      Set((current.attachments ?? []).map(\.id)) == Set((original.attachments ?? []).map(\.id)) else {
                    throw TransferError.originalChanged
                }
                try await vaultRepository.softDeleteCipher(current)
            }
            return true
        } catch {
            errorReporter.log(error: error)
            return false
        }
    }

    /// Reads a file of an item, without leaving it on the device.
    ///
    private func read(
        _ attachment: AttachmentView,
        of cipher: CipherView,
    ) async throws -> (file: TransferFile, data: Data) {
        guard let name = attachment.fileName,
              let url = try await vaultRepository.downloadAttachment(attachment, cipher: cipher) else {
            throw TransferError.incompleteItem
        }
        defer { try? FileManager.default.removeItem(at: url) }
        let data = try Data(contentsOf: url)
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return (TransferFile(name: name, hash: hash), data)
    }

    /// As in Bitwarden's web vault, an organization's item can be copied by those who manage it.
    ///
    private func isCopyAllowed(_ cipher: CipherView, in account: MultiwardenAccount) async -> Bool {
        guard cipher.organizationId != nil else { return true }
        guard cipher.viewPassword else { return false }
        do {
            return try await MultiwardenAccountScope.run(account.scope) {
                try await vaultRepository.fetchCollections(includeReadOnly: true).contains { collection in
                    collection.manage && collection.id.map(cipher.collectionIds.contains) == true
                }
            }
        } catch {
            errorReporter.log(error: error)
            return false
        }
    }

    /// Whether an account's organizations let it have a personal item of a type.
    ///
    private func isPersonalItemAllowed(type: BitwardenSdk.CipherType, in account: MultiwardenAccount) async -> Bool {
        await MultiwardenAccountScope.run(account.scope) {
            guard await !policyService.policyAppliesToUser(.personalOwnership) else { return false }
            guard type == .card else { return true }
            return await !policyService.getRestrictedItemCipherTypes().contains(.card)
        }
    }
}

// MARK: - TransferFile

/// A file of an item, to compare it with the one in the copy.
///
private struct TransferFile: Comparable {
    // MARK: Properties

    /// The file's name.
    let name: String

    /// The SHA-256 hash of what is in it.
    let hash: String

    // MARK: Comparable

    static func < (lhs: TransferFile, rhs: TransferFile) -> Bool {
        (lhs.name, lhs.hash) < (rhs.name, rhs.hash)
    }
}
