import BitwardenSdk
import BitwardenSdkMocks
import TestHelpers
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

class ClientServiceMultiwardenUnlockTests: BitwardenTestCase {
    // MARK: Types

    /// An error other than the SDK refusing to load the keys.
    struct OtherError: Error, Equatable {}

    // MARK: Properties

    let keysAlreadyLoaded = BitwardenSdk.BitwardenError.EncryptionSettings(
        .CryptoInitialization(message: "Cryptography Initialization error"),
    )
    var subject: MockClientService!

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()

        subject = MockClientService()
    }

    override func tearDown() {
        super.tearDown()

        subject = nil
    }

    // MARK: Tests

    /// `multiwardenInitializeUserCrypto` starts over when the account's keys are still loaded.
    func test_multiwardenInitializeUserCrypto_keysAlreadyLoaded() async throws {
        var attempts = 0
        subject.mockCrypto.initializeUserCryptoClosure = { [keysAlreadyLoaded] _ in
            attempts += 1
            if attempts == 1 { throw keysAlreadyLoaded }
        }

        try await unlock()

        XCTAssertEqual(attempts, 2)
        XCTAssertEqual(subject.removedClientUserIds, ["1"])
    }

    /// `multiwardenInitializeUserCrypto` tries again only once.
    func test_multiwardenInitializeUserCrypto_keepsFailing() async {
        var attempts = 0
        subject.mockCrypto.initializeUserCryptoClosure = { [keysAlreadyLoaded] _ in
            attempts += 1
            throw keysAlreadyLoaded
        }

        do {
            try await unlock()
            XCTFail("The unlock should fail")
        } catch {
            XCTAssertTrue(error is BitwardenSdk.BitwardenError)
        }
        XCTAssertEqual(attempts, 2)
    }

    /// `multiwardenInitializeUserCrypto` doesn't try again after another error, such as a wrong
    /// password.
    func test_multiwardenInitializeUserCrypto_otherError() async {
        var attempts = 0
        subject.mockCrypto.initializeUserCryptoClosure = { _ in
            attempts += 1
            throw OtherError()
        }

        await assertAsyncThrows(error: OtherError()) {
            try await unlock()
        }
        XCTAssertEqual(attempts, 1)
        XCTAssertTrue(subject.removedClientUserIds.isEmpty)
    }

    // MARK: Private

    /// Unlocks account "1".
    private func unlock() async throws {
        try await subject.multiwardenInitializeUserCrypto(
            account: .fixture(profile: .fixture(userId: "1")),
            cryptographicState: .v1(privateKey: "private"),
            method: .decryptedKey(decryptedUserKey: "key"),
            upgradeToken: nil,
        )
    }
}
