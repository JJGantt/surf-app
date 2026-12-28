import Foundation

/// The hub on Fly is this app's backend. Its surf page and surf feeds are PUBLIC (status-hub
/// server/routes/surf.js): a forecast, the measured wind and the buoys, nothing personal, so there is no
/// password here, no token and nothing to sign in to.
public enum Hub {
    public static let host = "https://jared-status-hub.fly.dev"
    public static let page = URL(string: host + "/surf")!

    /// The live feed: what the watch draws. The phone shows the page, which streams the same payload.
    public static func live() async throws -> Live {
        var req = URLRequest(url: URL(string: host + "/api/surf/live")!, timeoutInterval: 15)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        CrashReport.step("get-live", status)
        return try decode(data, status: status)
    }

    static func decode(_ data: Data, status: Int) throws -> Live {
        guard status == 200 else { throw FeedError.status(status) }
        let live: Live
        do { live = try JSONDecoder().decode(Live.self, from: data) } catch { throw FeedError.unreadable(CrashReport.decoding(error)) }
        // The hub answers 200 with no days while it holds no forecast. There is nothing in that to draw.
        guard !live.days.isEmpty else { throw FeedError.empty }
        return live
    }
}

public enum FeedError: Error, Equatable { case status(Int), unreadable(CrashReport.Decode?), empty }

/// What the watch app is showing and what each press does to it. A press changes this at once; only the read
/// behind a tap waits for the network.
@MainActor
public final class Glance: ObservableObject {
    public enum Reading: Sendable { case idle, loading, failed }

    @Published public private(set) var live: Live?
    @Published public private(set) var reading = Reading.idle
    /// The crown's own position, bound to it.
    @Published public var crown = 0.0
    /// THE GRID IS THE MIDDLE PANE AND THE DEFAULT: the week is the question the app is opened with,
    /// and both of the others hang off it, the day's own detail to the LEFT, the rain to the RIGHT.
    @Published public private(set) var pane = 1

    public static let panes = 3
    /// DETENTS PER DAY, and it is what sets the crown's speed. Bound straight to the day index, ten
    /// days is the crown's entire travel and a flick lands three days from the one you wanted.
    public static let perDay = 4.0

    private let read: @Sendable () async throws -> Live
    private let log: FailureLog?
    private var task: Task<Void, Never>?

    public init(log: FailureLog? = nil, read: @escaping @Sendable () async throws -> Live = Hub.live) {
        self.log = log
        self.read = read
    }

    public var days: [Live.Day] { live?.days ?? [] }
    /// The day the crown is on, inside whatever the feed holds now.
    public var day: Int { min(max(0, days.count - 1), max(0, Int((crown / Self.perDay).rounded()))) }
    public var crownEnd: Double { Double(max(1, days.count - 1)) * Self.perDay }

    /// The app came to the front, or the screen was tapped: today, read again. Never a change of pane.
    /// The jump to today happens here and not when the answer lands, which would take the crown away from
    /// a day picked meanwhile.
    public func today() {
        crown = 0
        CrashReport.step("today")
        // The newest read wins: an older one's answer must not land over it, nor its failure.
        task?.cancel()
        reading = .loading
        task = Task { [read, log] in
            do {
                let got = try await read()
                guard !Task.isCancelled else { return }
                live = got
                reading = .idle
                await log?.flush()
            } catch {
                guard !Task.isCancelled else { return }
                reading = .failed
                await log?.failed(reading: error)
            }
        }
    }

    /// A swipe, which is one only when it is mostly sideways and long enough to be meant.
    public func swiped(width: Double, height: Double) {
        guard abs(width) > abs(height), abs(width) > 28 else { return }
        pane = min(Self.panes - 1, max(0, pane + (width < 0 ? 1 : -1)))
        CrashReport.step("pane", pane)
    }

    /// The read in flight, for a test to wait on.
    func settled() async { await task?.value }
}
