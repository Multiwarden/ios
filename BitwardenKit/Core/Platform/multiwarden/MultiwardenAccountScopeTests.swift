import BitwardenKit
import BitwardenKitMocks
import Combine
import TestHelpers
import XCTest

// MARK: - MultiwardenAccountScopeTests

/// Multiwarden: tests that what is made in an account's scope keeps acting for that account.
///
class MultiwardenAccountScopeTests: BitwardenTestCase {
    // MARK: Properties

    let scope = MultiwardenAccountScope(
        environmentURLs: .defaultEU,
        isActiveAccount: false,
        name: "other@example.com",
        userId: "2",
    )

    // MARK: Tests

    /// An alert's button acts for the account the alert was made for.
    @MainActor
    func test_alertAction_keepsScope() async {
        var userId: String?
        let action = MultiwardenAccountScope.perform(scope) {
            AlertAction(title: "OK", style: .default) { _ in
                userId = MultiwardenAccountScope.current?.userId
            }
        }

        await action.handler?(action, [])

        XCTAssertEqual(userId, "2")
        XCTAssertNil(MultiwardenAccountScope.current)
    }

    /// A publisher keeps working for the account it was made for, wherever it is used.
    func test_asyncMap_keepsScope() async throws {
        let subject = CurrentValueSubject<Int, Error>(1)
        let publisher = MultiwardenAccountScope.perform(scope) {
            subject.asyncTryMap { _ in MultiwardenAccountScope.current?.userId }
        }

        var iterator = publisher.values.makeAsyncIterator()
        let userId = try await iterator.next()

        XCTAssertEqual(userId, "2")
    }

    /// `isOtherAccount` is only true in the scope of an account that isn't the active one.
    func test_isOtherAccount() {
        XCTAssertFalse(MultiwardenAccountScope.isOtherAccount)
        MultiwardenAccountScope.perform(scope) {
            XCTAssertTrue(MultiwardenAccountScope.isOtherAccount)
        }
        let activeScope = MultiwardenAccountScope(
            environmentURLs: .defaultUS,
            isActiveAccount: true,
            name: "active@example.com",
            userId: "1",
        )
        MultiwardenAccountScope.perform(activeScope) {
            XCTAssertFalse(MultiwardenAccountScope.isOtherAccount)
        }
    }

    /// `run(_:_:)` follows tasks started inside it, and `nil` leaves the scope.
    func test_run() async {
        await MultiwardenAccountScope.run(scope) {
            let task = Task { MultiwardenAccountScope.current?.userId }
            let userId = await task.value
            XCTAssertEqual(userId, "2")

            await MultiwardenAccountScope.run(nil) {
                XCTAssertNil(MultiwardenAccountScope.current)
            }
        }
    }

    /// A screen's store knows the account the screen was opened for.
    @MainActor
    func test_store_keepsScope() {
        let processor = MockProcessor<Int, Int, Int>(state: 0)

        let scopedStore = MultiwardenAccountScope.perform(scope) { Store(processor: processor) }
        let childStore: Store<Int, Int, Int> = scopedStore.child(
            state: { $0 },
            mapAction: { $0 },
            mapEffect: { $0 },
        )

        XCTAssertEqual(scopedStore.multiwardenScope, scope)
        XCTAssertEqual(childStore.multiwardenScope, scope)
        XCTAssertNil(Store(processor: processor).multiwardenScope)
    }
}
