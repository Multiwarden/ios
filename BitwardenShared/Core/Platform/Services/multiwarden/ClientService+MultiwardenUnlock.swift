import BitwardenSdk

/// Multiwarden: unlocks an account whose keys are still loaded.
///
extension ClientService {
    /// Loads an account's keys into its SDK client, starting over once with a new client when that
    /// is refused.
    ///
    /// The SDK refuses to unlock an account whose keys are already loaded, which an unlock that
    /// ended halfway leaves behind while the account shows as locked. Every later unlock would then
    /// fail until the app restarts. The SDK only gets to that check after the password, PIN or key
    /// turned out to be right.
    ///
    /// - Parameters:
    ///   - account: The account to unlock.
    ///   - cryptographicState: The account's cryptographic state.
    ///   - method: The crypto initialization method.
    ///   - upgradeToken: The V2 upgrade token, if one is available.
    ///
    func multiwardenInitializeUserCrypto(
        account: Account,
        cryptographicState: WrappedAccountCryptographicState,
        method: InitUserCryptoMethod,
        upgradeToken: V2UpgradeToken?,
    ) async throws {
        let userId = account.profile.userId
        do {
            try await crypto(for: userId).initializeUserCrypto(
                account: account,
                cryptographicState: cryptographicState,
                method: method,
                upgradeToken: upgradeToken,
            )
        } catch BitwardenSdk.BitwardenError.EncryptionSettings(.CryptoInitialization) {
            try await removeClient(for: userId)
            try await crypto(for: userId).initializeUserCrypto(
                account: account,
                cryptographicState: cryptographicState,
                method: method,
                upgradeToken: upgradeToken,
            )
        }
    }
}
