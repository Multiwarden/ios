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
    // MARK: Tests

    /// `merge(_:onRemove:)` adds the websites before it moves the copies to the trash, in the
    /// account they are in.
    func test_merge() async throws {
        let vaultRepository = MockVaultRepository()
        let stateService = MockStateService()
        let organizationService = MockOrganizationService()
        let errorReporter = MockErrorReporter()
        let subject = MultiwardenHealthVault(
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
            vaultRepository: vaultRepository,
        )
        let group = MultiwardenDuplicateGroup.find(in: [
            .fixture("new", day: 2),
            .fixture("old", day: 1, uri: "https://example.com/login"),
        ])
        let plan = try XCTUnwrap(group.first?.mergePlan)
        var removedCount = 0

        try await subject.merge([plan]) { removedCount += 1 }

        XCTAssertEqual(vaultRepository.updateCipherCiphers.map(\.id), ["new"])
        XCTAssertEqual(
            vaultRepository.updateCipherCiphers.first?.login?.uris?.map(\.uri),
            ["https://example.com", "https://example.com/login"],
        )
        XCTAssertEqual(vaultRepository.softDeletedCipher.map(\.id), ["old"])
        XCTAssertEqual(removedCount, 1)
    }
}
