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
    private let now: () -> ContinuousClock.Instant
    /// Loads in a row that failed.
    private var failures = 0
    /// Times the page's process ended without the page staying up for `steady` in between.
    private var stops = 0
    private var shownAt: ContinuousClock.Instant?
    private var retry: Task<Void, Never>?

    public init(log: FailureLog? = nil,
                wait: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
                now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now }) {
        self.log = log
        self.wait = wait
        self.now = now
    }

    public func start() {
        retry?.cancel()
        state = .loading
        CrashReport.step("page-load")
        load()
    }

    public func finished() {
        retry?.cancel()
        failures = 0
        shownAt = now()
        state = .shown
        CrashReport.step("page-shown")
        Task { [log] in await log?.flush() }
    }

    /// The page did not load: `error` when nothing answered, `status` when the hub refused.
    public func failed(_ error: Error? = nil, status: Int? = nil) {
        CrashReport.step("page-failed", status ?? (error as NSError?)?.code ?? 0)
        Task { [log] in await log?.add("page-failed", code: (error as NSError?)?.code, status: status, error: error) }
        failures += 1
        startLater()
    }

    /// iOS ended the page's process. A page that was up is loaded again at once, but only the first time: one
    /// that ends again soon after loading, or before it is up, waits as a failed load does, or it would reload
    /// without a pause for as long as it kept ending.
    public func ended() {
        Task { [log] in await log?.add("page-stopped") }
        let wasShown = state == .shown
        if wasShown, let shownAt, now() - shownAt >= Self.steady { stops = 0 }
        stops += 1
        if wasShown, stops == 1 { start() } else { startLater() }
    }

    private func startLater() {
        state = .failed
        retry?.cancel()
        retry = Task { [wait, tries = failures + stops] in
            guard (try? await wait(Self.delay(tries))) != nil, !Task.isCancelled else { return }
            start()
        }
    }

    /// The app came to the front, or the network came back: a page that is not up is tried now.
    public func retryNow() { if state == .failed { start() } }

    /// How long a page stays up before its process ending is a new event and not the last one again: the
    /// longest wait between tries.
    nonisolated static let steady = Duration.seconds(300)

    /// 5 seconds, doubling to 5 minutes.
    nonisolated static func delay(_ failures: Int) -> Duration { .seconds(min(300, 5 << min(6, max(0, failures - 1)))) }
}
