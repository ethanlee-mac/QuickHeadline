import Foundation

/// 키별 비동기 작업을 토큰으로 관리한다.
/// 같은 키에 새 작업을 시작하면 이전 작업을 취소·대체하고, 오래된 작업의 정리 콜백이
/// 새 작업의 상태를 지우지 못하게 한다.
@MainActor
public final class KeyedTaskRegistry<Key: Hashable> {
    public struct Job {
        public let token: UUID
        public let task: Task<Void, Never>
    }

    private var jobs: [Key: Job] = [:]

    public init() {}

    /// 지금 실행 중인 작업. 완료 정리는 `finish(_:token:)`으로 한다.
    public func job(for key: Key) -> Job? {
        jobs[key]
    }

    public func isRunning(_ key: Key) -> Bool {
        jobs[key] != nil
    }

    /// 새 작업을 등록한다. `replacing`이면 같은 키의 이전 작업을 먼저 취소한다.
    @discardableResult
    public func start(
        _ key: Key,
        replacing: Bool = false,
        operation: @escaping @MainActor () async -> Void
    ) -> Job {
        if replacing {
            jobs[key]?.task.cancel()
        }
        let token = UUID()
        let task = Task { @MainActor in
            await operation()
        }
        let job = Job(token: token, task: task)
        jobs[key] = job
        return job
    }

    /// 해당 토큰이 아직 현재 작업일 때만 레지스트리에서 지운다.
    @discardableResult
    public func finish(_ key: Key, token: UUID) -> Bool {
        guard jobs[key]?.token == token else { return false }
        jobs[key] = nil
        return true
    }

    /// 실행 중인 작업을 취소하고 등록에서 제거한다.
    public func cancel(_ key: Key) {
        jobs[key]?.task.cancel()
        jobs[key] = nil
    }
}
