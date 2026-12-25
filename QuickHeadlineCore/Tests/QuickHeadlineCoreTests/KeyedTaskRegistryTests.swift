import XCTest
@testable import QuickHeadlineCore

@MainActor
final class KeyedTaskRegistryTests: XCTestCase {
    func testReplacingCancelsPreviousJobAndStaleFinishDoesNotClearNewJob() async {
        let registry = KeyedTaskRegistry<String>()
        var cancelled = false
        let started = expectation(description: "first started")
        let first = registry.start("article") {
            started.fulfill()
            do {
                try await Task.sleep(nanoseconds: 10_000_000_000)
            } catch {
                cancelled = true
            }
        }
        await fulfillment(of: [started], timeout: 1)

        let second = registry.start("article", replacing: true) {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        await first.task.value
        XCTAssertTrue(cancelled)
        // 취소된 옛 작업의 정리는 새 작업을 지우지 못한다.
        XCTAssertFalse(registry.finish("article", token: first.token))
        XCTAssertTrue(registry.isRunning("article"))

        await second.task.value
        XCTAssertTrue(registry.finish("article", token: second.token))
        XCTAssertFalse(registry.isRunning("article"))
    }

    func testCancelStopsRunningJobAndRemovesIt() async {
        let registry = KeyedTaskRegistry<UUID>()
        let key = UUID()
        var cancelled = false
        let started = expectation(description: "started")
        let job = registry.start(key) {
            started.fulfill()
            do {
                try await Task.sleep(nanoseconds: 10_000_000_000)
            } catch {
                cancelled = true
            }
        }
        await fulfillment(of: [started], timeout: 1)
        registry.cancel(key)
        await job.task.value
        XCTAssertTrue(cancelled)
        XCTAssertFalse(registry.isRunning(key))
    }

    func testJobsForDifferentKeysAreIndependent() async {
        let registry = KeyedTaskRegistry<String>()
        let one = registry.start("one") { try? await Task.sleep(nanoseconds: 30_000_000) }
        let two = registry.start("two") { try? await Task.sleep(nanoseconds: 30_000_000) }
        registry.cancel("one")
        await one.task.value
        XCTAssertFalse(registry.isRunning("one"))
        XCTAssertTrue(registry.isRunning("two"))
        await two.task.value
        XCTAssertTrue(registry.finish("two", token: two.token))
    }
}
