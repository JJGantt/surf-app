import Foundation

/// What the watch face shows from a given moment: one hour of today's forecast. Every field nil is a face
/// that admits it has no reading, which is better than one that invents it.
public struct FaceReading: Codable, Equatable, Sendable {
    public let date: Date
    public var ft: Double?
    public var rating: String?
    public var color: String?
    public var wind: Double?

    public init(date: Date, ft: Double? = nil, rating: String? = nil, color: String? = nil, wind: Double? = nil) {
        self.date = date; self.ft = ft; self.rating = rating; self.color = color; self.wind = wind
    }

    init(date: Date, hour: Live.Hour) {
        self.init(date: date, ft: hour.ft_exact, rating: hour.rating, color: hour.color, wind: hour.wind_kts)
    }
}

/// The complication's timeline. One read covers the rest of the day, an entry an hour, so the face is on the
/// right hour between refreshes and through a refresh that fails.
public struct FaceTimeline: Equatable, Sendable {
    public var readings: [FaceReading]
    public var next: Date

    /// REFRESHED HOURLY, and that is a budget rather than a choice: watchOS grants a complication a
    /// small number of background refreshes a day, so asking every few minutes gets the later ones
    /// refused and leaves the face staler than asking less often would have. The forecast moves on a
    /// six-hour capture anyway.
    static let every: TimeInterval = 3600
    static let afterFailure: TimeInterval = 1800
    /// How long a read stands in for ones that fail: the forecast's own six-hour capture.
    static let keep: TimeInterval = 6 * 3600

    /// `live` is this refresh's read, nil when it failed; `kept` is what the last good one drew.
    public static func make(live: Live?, kept: [FaceReading], now: Date) -> FaceTimeline {
        let fresh = live.map { readings($0, now: now) } ?? []
        guard fresh.isEmpty else { return FaceTimeline(readings: fresh, next: now + every) }
        let current = kept.last { $0.date <= now }
        let rest = (current.map { [$0] } ?? []) + kept.filter { $0.date > now }
        return FaceTimeline(readings: rest.isEmpty ? [FaceReading(date: now)] : rest, next: now + afterFailure)
    }

    /// Today's hours from the one happening now. Past 6pm the ring has no hour left, so the last one drawn
    /// is the honest answer rather than tomorrow's first. It ends in an empty reading, when what was read is
    /// too old to show.
    static func readings(_ live: Live, now: Date) -> [FaceReading] {
        guard let day = live.days.first(where: \.today) ?? live.days.first, let last = day.hours.last else { return [] }
        let clock = live.now_hour ?? 12
        let at = min(17, max(6, Int(clock)))
        var out = [FaceReading(date: now, hour: day.hours.first { $0.h == at } ?? last)]
        for h in day.hours where h.h > at && Double(h.h) > clock {
            out.append(FaceReading(date: now + (Double(h.h) - clock) * 3600, hour: h))
        }
        return out.filter { $0.date < now + keep } + [FaceReading(date: now + keep)]
    }
}
