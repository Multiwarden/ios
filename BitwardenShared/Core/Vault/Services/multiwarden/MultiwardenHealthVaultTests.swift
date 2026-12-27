import BitwardenKit
import BitwardenKitMocks
import BitwardenSdk
import BitwardenSdkMocks
import Combine
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - MultiwardenHealthVaultTests

/// Multiwarden: tests for `MultiwardenHealthVault`.
///
@MainActor
class MultiwardenHealthVaultTests: BitwardenTestCase {
    // MARK: Properties

    /// The items on the server, by ID.
    var serverItems = [String: CipherView]()

    var vaultRepository: MockVaultRepository!

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()

        serverItems = [:]
        vaultRepository = MockVaultRepository()
    }

    override func tearDown() async throws {
        try await super.tearDown()

        vaultRepository = nil
    }

    // MARK: Tests

    /// `merge(_:onRemove:)` adds the websites before it moves the copies to the trash, in the
    /// account they are in.
    func test_merge() async throws {
        let plan = try plan(for: [
            .fixture("new", day: 2),
            .fixture("old", day: 1, uri: "https://example.com/login"),
        ])
        var removedCount = 0

        try await makeSubject().merge([plan]) { removedCount += 1 }

        XCTAssertEqual(vaultRepository.updateCipherCiphers.map(\.id), ["new"])
        XCTAssertEqual(
            vaultRepository.updateCipherCiphers.first?.login?.uris?.map(\.uri),
            ["https://example.com", "https://example.com/login"],
        )
        XCTAssertEqual(vaultRepository.softDeletedCipher.map(\.id), ["old"])
        XCTAssertEqual(removedCount, 1)
    }

    /// `merge(_:onRemove:)` changes nothing when a copy was changed on another device since the last
    /// sync.
    func test_merge_changedElsewhere() async throws {
        let logins: [MultiwardenOwnedLogin] = [
            .fixture("new", day: 2),
            .fixture("old", day: 1, uri: "https://example.com/login"),
        ]
        let plan = try plan(for: logins)

        for changed: MultiwardenOwnedLogin in [
            .fixture("old", day: 3, password: "changed", uri: "https://example.com/login"),
            .fixture("old", day: 3, notes: "Notes", uri: "https://example.com/login"),
            .fixture("old", attachments: [.fixture()], day: 3, uri: "https://example.com/login"),
            .fixture("new", day: 3, password: "changed"),
            .fixture("new", day: 2, deletedDate: Date(year: 2024, month: 1, day: 3)),
        ] {
            for login in logins {
                serverItems[login.cipher.id ?? ""] = login.cipher
            }
            serverItems[changed.cipher.id ?? ""] = changed.cipher

            await assertAsyncThrows(error: MultiwardenHealthVault.MergeError.itemChanged) {
                try await makeSubject().merge([plan]) { XCTFail("Nothing should be removed.") }
            }
        }

        XCTAssertTrue(vaultRepository.updateCipherCiphers.isEmpty)
        XCTAssertTrue(vaultRepository.softDeletedCipher.isEmpty)
    }

    // MARK: Private Methods

    /// The merge of the only group in the logins, which are on the server as they are here.
    ///
    private func plan(for logins: [MultiwardenOwnedLogin]) throws -> MultiwardenMergePlan {
        for login in logins {
            serverItems[login.cipher.id ?? ""] = login.cipher
        }
        return try XCTUnwrap(MultiwardenDuplicateGroup.find(in: logins).first?.mergePlan)
    }

    /// The health vault.
    ///
    private func makeSubject() -> MultiwardenHealthVault {
        let stateService = MockStateService()
        let organizationService = MockOrganizationService()
        let errorReporter = MockErrorReporter()
        return MultiwardenHealthVault(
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
                    vaultTimeoutService: MockVaultTimeoutService(),
                ),
                errorReporter: errorReporter,
                lockStatusPublisher: Just([:]).eraseToAnyPublisher(),
                organizationService: organizationService,
                settings: .fixture(),
                stateService: stateService,
            ),
            fetchItem: { [serverItems] id in try XCTUnwrap(serverItems[id]) },
            vaultRepository: vaultRepository,
        )
    }
}
