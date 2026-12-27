import Foundation

/// Keeps the phone's page on the screen. A web view that fails to load, or whose process iOS ends in the
/// background, stays blank until something loads it again, and nothing in the page can.
@MainActor
public final class PageLoader: ObservableObject {
    public enum State: Sendable { case loading, shown, failed }

    @Published public private(set) var state = State.loading
    /// Loads the page; set by whoever holds the web view.
    public var load: () -> Void = {}

    private let log: FailureLog?
    private let wait: @Sendable (Duration) async throws -> Void
    private var failures = 0
    private var retry: Task<Void, Never>?

    public init(log: FailureLog? = nil,
                wait: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.log = log
        self.wait = wait
    }

    public func start() {
        retry?.cancel()
        state = .loading
        load()
    }

    public func finished() {
        retry?.cancel()
        failures = 0
        state = .shown
        Task { [log] in await log?.flush() }
    }

    /// The page did not load: `code` when nothing answered, `status` when the hub refused.
    public func failed(code: Int? = nil, status: Int? = nil) {
        Task { [log] in await log?.add("page-failed", code: code, status: status) }
        failures += 1
        state = .failed
        retry?.cancel()
        retry = Task { [wait, failures] in
            guard (try? await wait(Self.delay(failures))) != nil, !Task.isCancelled else { return }
            start()
        }
    }

    /// iOS ended the page's process.
    public func ended() {
        Task { [log] in await log?.add("page-stopped") }
        start()
    }

    /// The app came to the front, or the network came back: a page that is not up is tried now.
    public func retryNow() { if state == .failed { start() } }

    /// 5 seconds, doubling to 5 minutes.
    nonisolated static func delay(_ failures: Int) -> Duration { .seconds(min(300, 5 << min(6, max(0, failures - 1)))) }
}
