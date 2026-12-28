import BitwardenKit
import BitwardenKitMocks
import BitwardenResources
import BitwardenSdk
import BitwardenSdkMocks
import Combine
import TestHelpers
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - MultiwardenTransferTests

/// Multiwarden: tests for `MultiwardenTransfer` and `MultiwardenTransferFlow`, with the active account
/// "1" (active@example.com) and another account "2" (other@example.com).
///
@MainActor
class MultiwardenTransferTests: BitwardenTestCase {
    // MARK: Properties

    var cipherService: MockCipherService!
    var policyService: MockPolicyService!
    var subject: MultiwardenTransfer!
    var vaultRepository: AccountVaultRepository!
    var vaultTimeoutService: MockVaultTimeoutService!

    let source = MultiwardenAccount.fixture()
    let target = MultiwardenAccount.fixture(email: "other@example.com", isActiveAccount: false, userId: "2")

    /// An item with everything that has to go along, and what belongs to its own account.
    let original = CipherView.fixture(
        attachments: [.fixture(fileName: "scan.pdf", id: "file"), .fixture(fileName: "scan.pdf", id: "file-2")],
        fields: [FieldView(name: "PIN", value: "1234", type: .hidden, linkedId: nil)],
        folderId: "folder",
        id: "original",
        key: "key",
        login: .fixture(
            fido2Credentials: [.fixture(keyValue: "passkey")],
            password: "password",
            uris: [LoginUriView(uri: "https://example.com", match: nil, uriChecksum: nil)],
            username: "user",
        ),
        name: "Example",
        passwordHistory: [PasswordHistoryView(password: "old", lastUsedDate: Date(year: 2023, month: 1, day: 1))],
    )

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()

        cipherService = MockCipherService()
        policyService = MockPolicyService()
        vaultRepository = AccountVaultRepository()
        vaultTimeoutService = MockVaultTimeoutService()
        vaultRepository.items["1"] = ["original": original]
        vaultRepository.files = ["file": Data("one".utf8), "file-2": Data("two".utf8)]

        let stateService = MockStateService()
        let activeAccount = Account.fixture(profile: .fixture(email: "active@example.com", userId: "1"))
        stateService.activeAccount = activeAccount
        stateService.accounts = [
            activeAccount,
            .fixture(profile: .fixture(email: "other@example.com", userId: "2")),
            .fixture(profile: .fixture(email: "third@example.com", userId: "3")),
        ]
        vaultTimeoutService.isClientLocked = ["1": false, "2": false, "3": true]

        let errorReporter = MockErrorReporter()
        let organizationService = MockOrganizationService()
        subject = MultiwardenTransfer(
            cipherService: cipherService,
            combinedVault: MultiwardenCombinedVault(
                accountVaults: MultiwardenAccountVaults(
                    biometricsRepository: MockBiometricsRepository(),
                    cipherDataStore: MockCipherDataStore(),
                    clientService: MockClientService(),
                    credentialIdentityFactory: MockCredentialIdentityFactory(),
                    errorReporter: errorReporter,
                    fido2CredentialStore: MockFido2CredentialStore(),
                    isInExtension: false,
                    keychainRepository: MockKeychainRepository(),
                    organizationService: organizationService,
                    stateService: stateService,
                    vaultTimeoutService: vaultTimeoutService,
                ),
                errorReporter: errorReporter,
                lockStatusPublisher: Just([:]).eraseToAnyPublisher(),
                organizationService: organizationService,
                settings: .fixture(),
                stateService: stateService,
            ),
            errorReporter: errorReporter,
            policyService: policyService,
            vaultRepository: vaultRepository,
        )
    }

    override func tearDown() async throws {
        try await super.tearDown()

        MultiwardenTransfer.shared = nil
        cipherService = nil
        policyService = nil
        subject = nil
        vaultRepository = nil
        vaultTimeoutService = nil
    }

    // MARK: Tests

    /// `accounts(for:)` offers the unlocked accounts other than the item's own.
    func test_accounts() async {
        var accounts = await subject.accounts(for: original)
        XCTAssertEqual(accounts?.source.scope.userId, "1")
        XCTAssertEqual(accounts?.targets.map(\.scope.userId), ["2"])

        accounts = await MultiwardenAccountScope.run(target.scope) { await subject.accounts(for: original) }
        XCTAssertEqual(accounts?.source.scope.userId, "2")
        XCTAssertEqual(accounts?.targets.map(\.scope.userId), ["1"])
    }

    /// `accounts(for:)` offers none that has to keep everything in an organization, and leaves out
    /// cards where those aren't allowed.
    func test_accounts_policies() async {
        policyService.getRestrictedItemCipherTypesResult = [.card]
        var accounts = await subject.accounts(for: original)
        XCTAssertEqual(accounts?.targets.count, 1)
        accounts = await subject.accounts(for: .fixture(type: .card))
        XCTAssertEqual(accounts?.targets.count, 0)

        policyService.policyAppliesToUserResult[.personalOwnership] = true
        accounts = await subject.accounts(for: original)
        XCTAssertEqual(accounts?.targets.count, 0)
    }

    /// `accounts(for:)` offers an organization's item only to those who manage it.
    func test_accounts_organization() async {
        let item = CipherView.fixture(collectionIds: ["collection"], organizationId: "organization")
        vaultRepository.fetchCollectionsResult = .success([.fixture(id: "collection", manage: false)])
        var accounts = await subject.accounts(for: item)
        XCTAssertEqual(accounts?.targets.count, 0)

        vaultRepository.fetchCollectionsResult = .success([.fixture(id: "collection", manage: true)])
        accounts = await subject.accounts(for: item)
        XCTAssertEqual(accounts?.targets.count, 1)
    }

    /// The menu offers it while another account is unlocked, and not in the trash.
    func test_isOffered() async {
        var isOffered = await MultiwardenTransfer.isOffered(for: original)
        XCTAssertFalse(isOffered)

        MultiwardenTransfer.shared = subject
        isOffered = await MultiwardenTransfer.isOffered(for: original)
        XCTAssertTrue(isOffered)
        isOffered = await MultiwardenTransfer.isOffered(for: .fixture(deletedDate: .now))
        XCTAssertFalse(isOffered)

        vaultTimeoutService.isClientLocked["2"] = true
        isOffered = await MultiwardenTransfer.isOffered(for: original)
        XCTAssertFalse(isOffered)
    }

    /// A copy has everything but the folder, and the original stays.
    func test_transfer_copy() async throws {
        let result = await subject.transfer(itemId: "original", from: source, to: target, isMove: false)

        XCTAssertEqual(result, .copied)
        let copy = try XCTUnwrap(vaultRepository.items["2"]?.values.first)
        XCTAssertTrue(copy.multiwardenHasSameContent(as: original))
        XCTAssertEqual(copy.attachments?.map(\.fileName), ["scan.pdf", "scan.pdf"])
        XCTAssertNil(copy.folderId)
        XCTAssertNil(copy.key)
        XCTAssertEqual(vaultRepository.items["1"], ["original": original])
        XCTAssertTrue(vaultRepository.softDeletedCipher.isEmpty)
    }

    /// A copy that isn't the same as the original is removed again, and the original stays.
    func test_transfer_differentCopy() async {
        vaultRepository.onAdd = { $0.update(login: .fixture(username: "user")) }

        let result = await subject.transfer(itemId: "original", from: source, to: target, isMove: true)

        XCTAssertEqual(result, .failed)
        XCTAssertEqual(vaultRepository.items["2"], [:])
        XCTAssertTrue(vaultRepository.softDeletedCipher.isEmpty)
    }

    /// So is one with a file that isn't the same.
    func test_transfer_differentFile() async {
        vaultRepository.onSaveFile = { _ in Data("cut off".utf8) }

        let result = await subject.transfer(itemId: "original", from: source, to: target, isMove: true)

        XCTAssertEqual(result, .failed)
        XCTAssertEqual(vaultRepository.items["2"], [:])
        XCTAssertTrue(vaultRepository.softDeletedCipher.isEmpty)
    }

    /// The user is told about an incomplete copy that can't be removed.
    func test_transfer_leftover() async {
        vaultRepository.saveAttachmentResult = .failure(BitwardenTestError.example)
        vaultRepository.deleteCipherResult = .failure(BitwardenTestError.example)

        let result = await subject.transfer(itemId: "original", from: source, to: target, isMove: true)

        XCTAssertEqual(result, .failedWithLeftover)
        XCTAssertTrue(vaultRepository.softDeletedCipher.isEmpty)
    }

    /// A move puts the original in the trash, in its own account.
    func test_transfer_move() async {
        let result = await subject.transfer(itemId: "original", from: source, to: target, isMove: true)

        XCTAssertEqual(result, .moved)
        XCTAssertEqual(vaultRepository.items["2"]?.count, 1)
        XCTAssertEqual(vaultRepository.softDeletedCipher.map(\.id), ["original"])
        XCTAssertEqual(vaultRepository.softDeletedUserIds, ["1"])
    }

    /// An original that changed while it was copied stays.
    func test_transfer_move_originalChanged() async {
        vaultRepository.onAdd = { [vaultRepository, original] cipher in
            vaultRepository?.items["1"] = ["original": original.update(login: .fixture(password: "new"))]
            return cipher
        }

        let result = await subject.transfer(itemId: "original", from: source, to: target, isMove: true)

        XCTAssertEqual(result, .originalKept)
        XCTAssertTrue(vaultRepository.softDeletedCipher.isEmpty)
    }

    /// An organization's item can't be moved.
    func test_transfer_move_organization() async {
        vaultRepository.items["1"] = ["original": .fixture(id: "original", organizationId: "organization")]

        let result = await subject.transfer(itemId: "original", from: source, to: target, isMove: true)

        XCTAssertEqual(result, .failed)
        XCTAssertTrue(vaultRepository.addCipherCiphers.isEmpty)
    }

    /// Nothing happens when the server can't be reached.
    func test_transfer_offline() async {
        cipherService.syncCipherWithServerResult = .failure(BitwardenTestError.example)

        let result = await subject.transfer(itemId: "original", from: source, to: target, isMove: true)

        XCTAssertEqual(result, .failed)
        XCTAssertTrue(vaultRepository.addCipherCiphers.isEmpty)
    }

    // MARK: Flow

    /// The menu asks whether to copy or move, and closes the item's screen after a move.
    func test_flow_move() async throws {
        let coordinator = MockCoordinator<VaultItemRoute, VaultItemEvent>()
        let flow = MultiwardenTransferFlow(coordinator: coordinator.asAnyCoordinator(), transfer: subject)

        await flow.start(with: original)

        let question = try XCTUnwrap(coordinator.alertShown.last)
        XCTAssertEqual(
            question.alertActions.map(\.title),
            [Localizations.copy, Localizations.move, Localizations.cancel],
        )
        XCTAssertEqual(question.message?.hasPrefix("active@example.com → other@example.com"), true)

        try await question.tapAction(title: Localizations.move)

        XCTAssertEqual(coordinator.loadingOverlaysShown.count, 1)
        XCTAssertFalse(coordinator.isLoadingOverlayShowing)
        XCTAssertEqual(coordinator.alertShown.last?.title, "Item moved to other@example.com")
        XCTAssertTrue(coordinator.routes.isEmpty)
        coordinator.alertOnDismissed?()
        XCTAssertEqual(coordinator.routes, [.dismiss()])
    }

    /// The menu asks which account when there are several, and offers no move for an organization's
    /// item.
    func test_flow_severalAccounts() async throws {
        vaultTimeoutService.isClientLocked["3"] = false
        vaultRepository.fetchCollectionsResult = .success([.fixture(id: "collection", manage: true)])
        let coordinator = MockCoordinator<VaultItemRoute, VaultItemEvent>()
        let flow = MultiwardenTransferFlow(coordinator: coordinator.asAnyCoordinator(), transfer: subject)

        await flow.start(with: .fixture(collectionIds: ["collection"], organizationId: "organization"))

        let question = try XCTUnwrap(coordinator.alertShown.last)
        XCTAssertEqual(
            question.alertActions.map(\.title),
            ["other@example.com", "third@example.com", Localizations.cancel],
        )
        try await question.tapAction(title: "third@example.com")
        XCTAssertEqual(
            coordinator.alertShown.last?.alertActions.map(\.title),
            [Localizations.copy, Localizations.cancel],
        )
    }

    /// The user is told when an organization doesn't allow it.
    func test_flow_notAllowed() async {
        policyService.policyAppliesToUserResult[.personalOwnership] = true
        let coordinator = MockCoordinator<VaultItemRoute, VaultItemEvent>()

        await MultiwardenTransferFlow(coordinator: coordinator.asAnyCoordinator(), transfer: subject)
            .start(with: original)

        XCTAssertEqual(coordinator.alertShown.last?.title, "An organization's rules don't allow copying this item.")
    }
}

// MARK: - AccountVaultRepository

/// Multiwarden: a vault with items and files per account, for the account the code acts for.
///
class AccountVaultRepository: MockVaultRepository {
    // MARK: Properties

    /// What is in each file, by the attachment's ID.
    var files = [String: Data]()

    /// The items by user ID and item ID.
    var items = [String: [String: CipherView]]()

    /// Changes an item while it is stored.
    var onAdd: (CipherView) -> CipherView = { $0 }

    /// Changes a file while it is stored.
    var onSaveFile: (Data) -> Data = { $0 }

    /// The accounts of the items that were put in the trash.
    var softDeletedUserIds = [String]()

    /// The account the code acts for.
    private var userId: String {
        MultiwardenAccountScope.current?.userId ?? "1"
    }

    // MARK: Methods

    override func addCipher(_ cipher: CipherView) async throws -> CipherView {
        _ = try await super.addCipher(cipher)
        let added = stored(onAdd(cipher), id: "copy", attachments: nil)
        items[userId, default: [:]]["copy"] = added
        return added
    }

    override func deleteCipher(_ id: String) async throws {
        try await super.deleteCipher(id)
        items[userId]?[id] = nil
    }

    override func downloadAttachment(_ attachment: AttachmentView, cipher _: CipherView) async throws -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try XCTUnwrap(attachment.id.flatMap { files[$0] }).write(to: url)
        return url
    }

    override func fetchCipher(withId id: String) async throws -> CipherView? {
        items[userId]?[id]
    }

    override func saveAttachment(
        cipherView: CipherView,
        fileData: Data,
        fileName: String,
    ) async throws -> CipherView {
        if case let .failure(error) = saveAttachmentResult { throw error }
        let attachments = cipherView.attachments ?? []
        let id = "copied-file-\(attachments.count)"
        files[id] = onSaveFile(fileData)
        let updated = stored(
            cipherView,
            id: "copy",
            attachments: attachments + [.fixture(fileName: fileName, id: id)],
        )
        items[userId, default: [:]]["copy"] = updated
        return updated
    }

    override func softDeleteCipher(_ cipher: CipherView) async throws {
        try await super.softDeleteCipher(cipher)
        softDeletedUserIds.append(userId)
    }

    // MARK: Private Methods

    /// An item as the server has it.
    ///
    private func stored(_ cipher: CipherView, id: String, attachments: [AttachmentView]?) -> CipherView {
        .fixture(
            attachments: attachments,
            fields: cipher.fields,
            folderId: cipher.folderId,
            id: id,
            key: cipher.key,
            login: cipher.login,
            name: cipher.name,
            notes: cipher.notes,
            passwordHistory: cipher.passwordHistory,
        )
    }
}
