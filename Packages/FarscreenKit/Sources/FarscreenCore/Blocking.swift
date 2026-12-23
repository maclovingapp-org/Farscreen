import Foundation

private final class AsyncResultBox<T>: @unchecked Sendable {
    var value: T?
}

/// Runs async work from a plain (non-concurrency) thread and waits for it. Only for protocol threads that
/// must pause until the person answers a question.
public func waitForAsync<T: Sendable>(_ operation: @escaping @Sendable () async -> T) -> T {
    let box = AsyncResultBox<T>()
    let semaphore = DispatchSemaphore(value: 0)
    Task.detached {
        box.value = await operation()
        semaphore.signal()
    }
    semaphore.wait()
    return box.value!
}
