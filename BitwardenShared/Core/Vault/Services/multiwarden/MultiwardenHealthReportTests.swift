import BitwardenKit
import BitwardenKitMocks
import TestHelpers
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - MultiwardenHealthReportTests

/// Multiwarden: tests for `MultiwardenHealthChecker` and `MultiwardenHealthReport`.
///
@MainActor
class MultiwardenHealthReportTests: BitwardenTestCase {
    // MARK: Properties

    let other = MultiwardenAccount.fixture(email: "other@example.com", isActiveAccount: false, userId: "2")
    let subject = MultiwardenHealthChecker()

    // MARK: Tests

    /// `report(for:breachCount:strength:)` lists a login once, under its most serious risk, and
    /// leaves out what it doesn't check.
    func test_report() async throws {
        let report = try await subject.report(
            for: [
                .fixture("exposed", password: "exposed-weak"),
                .fixture("weak", password: "weak", uri: "https://weak.example"),
                .fixture("reused-b", password: "strong", uri: "https://b.example"),
                .fixture("reused-a", account: other, password: "strong", uri: "https://a.example"),
                .fixture("fine", password: "unique", uri: "https://fine.example"),
                .fixture("organization", organizationId: "organization", password: "weak"),
                .fixture("deleted", deletedDate: Date(year: 2024, month: 1, day: 1), password: "weak"),
                .fixture("no-password", password: ""),
            ],
            breachCount: { $0.contains("exposed") ? 3 : 0 },
            strength: { password, _ in password.contains("weak") ? 2 : 3 },
        )

        XCTAssertEqual(report.totalCount, 5)
        XCTAssertEqual(report.atRisk[.exposed]?.map(\.cipher.id), ["exposed"])
        XCTAssertEqual(report.atRisk[.weak]?.map(\.cipher.id), ["weak"])
        XCTAssertEqual(report.atRisk[.reused]?.map(\.cipher.id), ["reused-a", "reused-b"])
    }

    /// Copies of one login are duplicates and not reuse.
    func test_report_copies() async throws {
        let report = try await subject.report(
            for: [.fixture("1"), .fixture("2", account: other)],
            breachCount: { _ in 0 },
            strength: { _, _ in 4 },
        )

        XCTAssertEqual(report.totalCount, 2)
        XCTAssertTrue(report.atRisk.isEmpty)
    }

    /// Only new and changed logins are checked again, and many are checked in turn.
    func test_report_remembersResults() async throws {
        let logins = (1 ... 20).map { MultiwardenOwnedLogin.fixture("\($0)", password: "\($0)") }
        let first = try await subject.report(
            for: logins,
            breachCount: { _ in 1 },
            strength: { _, _ in 4 },
        )
        let second = try await subject.report(
            for: logins + [.fixture("changed", day: 2)],
            breachCount: { _ in 0 },
            strength: { _, _ in 4 },
        )

        XCTAssertEqual(first.atRisk[.exposed]?.count, 20)
        XCTAssertEqual(second.totalCount, 21)
        XCTAssertEqual(second.atRisk[.exposed]?.count, 20)
    }

    /// A password that can't be checked fails the report, instead of looking healthy.
    func test_report_error() async {
        await assertAsyncThrows(error: BitwardenTestError.example) {
            _ = try await subject.report(
                for: [.fixture("1")],
                breachCount: { _ in throw BitwardenTestError.example },
                strength: { _, _ in 4 },
            )
        }
    }
}
