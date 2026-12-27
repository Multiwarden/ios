import BitwardenResources
import XCTest

@testable import BitwardenShared

class MultiwardenStringsTests: BitwardenTestCase {
    // MARK: Setup & Teardown

    override func tearDown() {
        super.tearDown()

        Resources.initialLanguageCode = nil
    }

    // MARK: Tests

    /// The texts are English unless the app's language has a translation.
    func test_text() {
        Resources.initialLanguageCode = "en"
        XCTAssertEqual(MultiwardenStrings.basedOn, "Based on Bitwarden")

        Resources.initialLanguageCode = "nl"
        XCTAssertEqual(MultiwardenStrings.basedOn, "Gebaseerd op Bitwarden")
    }
}
