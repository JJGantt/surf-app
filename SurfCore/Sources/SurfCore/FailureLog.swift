import Foundation

/// The app's failures, on their way to the ops responder through the hub's public `/api/surf/log`
/// (status-hub server/lib/surflog.js, which holds the list of events and writes the sentences).
///
/// **Held on disk until the hub has them.** A failure is most often the network failing, which is exactly
/// when a send would be lost with it, so lines wait in a file and go with the next one, or when a read of the
/// feed succeeds. Capped, oldest dropped; the same failure again only raises the last line's count.
public actor FailureLog {
    public struct Line: Codable, Equatable, Sendable {
        var id = UUID()
        var place: String
        var ev: String
        var level: String
        var code: Int?
        var status: Int?
        var line: Int?
        var col: Int?
        var times = 1
        var build: Int?
        var t: String
    }

    static let cap = 100
    /// The hub reads 50 lines and 16 KB of one request.
    static let batch = 40

    private let place: String
    private let build: Int?
    private let file: URL
    /// The batch → the HTTP status, or nil when it never got an answer.
    private let send: @Sendable (Data) async -> Int?
    private var lines: [Line]
    private var sending = false

    public init(place: String,
                build: Int? = buildNumber(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String),
                file: URL = URL.applicationSupportDirectory.appending(path: "surf-failures.json"),
                send: @escaping @Sendable (Data) async -> Int? = FailureLog.post) {
        self.place = place
        self.build = build
        self.file = file
        self.send = send
        lines = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Line].self, from: $0) } ?? []
    }

    /// Builds are numbered by UTC time, `20261227.1230`; the hub takes whole numbers, so the point goes.
    public static func buildNumber(_ version: String?) -> Int? { version.flatMap { Int($0.filter(\.isNumber)) } }

    /// Why the feed could not be read. No connection at all is the one failure a watch at a beach is expected
    /// to have, so it is counted (`warn`); everything else is raised.
    public func failed(reading error: Error) async {
        switch error {
        case FeedError.unreadable: await add("feed-unreadable")
        case FeedError.status(let s): await add("feed-failed", status: s)
        // The status is what tells it apart: only an answer with no days fails with a 200.
        case FeedError.empty: await add("feed-failed", status: 200)
        default: await add("feed-failed", code: (error as NSError).code)
        }
    }

    public func add(_ ev: String, code: Int? = nil, status: Int? = nil, line: Int? = nil, col: Int? = nil) async {
        let new = Line(place: place, ev: ev, level: code == NSURLErrorNotConnectedToInternet ? "warn" : "error",
                       code: code, status: status, line: line, col: col, build: build,
                       t: Date.now.formatted(.iso8601))
        if !sending, let last = lines.last, last.same(as: new) {
            lines[lines.count - 1].times += 1
        } else {
            lines.append(new)
            if lines.count > Self.cap { lines.removeFirst(lines.count - Self.cap) }
        }
        save()
        await flush()
    }

    /// Sends what is held, one batch at a time. A batch leaves only once the hub has answered for it, or has
    /// refused it in a way that sending it again cannot change.
    public func flush() async {
        guard !sending else { return }
        sending = true
        defer { sending = false }
        while !lines.isEmpty {
            let out = Array(lines.prefix(Self.batch))
            guard let body = try? JSONEncoder().encode(["lines": out]), let status = await send(body),
                  (200..<300).contains(status) || status == 400 || status == 413 else { return }
            let gone = Set(out.map(\.id))
            lines.removeAll { gone.contains($0.id) }
            save()
        }
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // A disk that refuses the write leaves the lines in memory, and this send still carries them.
        try? JSONEncoder().encode(lines).write(to: file, options: .atomic)
    }

    public static func post(_ body: Data) async -> Int? {
        var r = URLRequest(url: URL(string: Hub.host + "/api/surf/log")!, timeoutInterval: 15)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = body
        return ((try? await URLSession.shared.data(for: r))?.1 as? HTTPURLResponse)?.statusCode
    }
}

private extension FailureLog.Line {
    func same(as o: Self) -> Bool {
        (place, ev, level, code, status) == (o.place, o.ev, o.level, o.code, o.status)
            && (line, col, build) == (o.line, o.col, o.build)
    }
}
