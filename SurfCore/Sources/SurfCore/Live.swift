import Foundation

/// `/api/surf/live`, the parts the watch draws. Every value arrives finished from the hub (colours, labels,
/// compass points), so nothing here derives one. Only what is drawn is declared: a field named here that the
/// feed stops sending makes the whole feed unreadable.
public struct Live: Decodable, Sendable {
    public struct Wind: Decodable, Sendable {
        public let kts: Double?
        public let dir_to: Double?     // where the wind blows TO, for an arrow
        public let type_color: String?
        public let age_min: Int?
        public let stale: Bool?        // against the station's own cadence, not one number
        /// The measured wind disagreeing with what was forecast for this hour, by enough to mean
        /// something. The hub decides it (`lib/livewind.js`) on the half-hour average, so a gust does
        /// not raise it and a divergence that has not held is not one.
        public let diverged: Bool?
        public let forecast: Forecast?
    }
    public struct Forecast: Decodable, Sendable {
        public let kts: Double?
        public let dir_to: Double?     // where the model said it would blow TO, for the ghost arrow
    }
    /// The two buoys blended into one sea for Mayport, which sits between them (status-hub
    /// lib/livebuoy.js).
    public struct Sea: Decodable, Sendable {
        public let wvht_ft: Double?
        public let dpd_s: Double?
        public let swh_ft: Double?
        public let swp_s: Double?
        public let water_f: Double?
        public let water_color: String?   // the wetsuit scale, cold blue to warm orange
        /// How hard the water is pushing ALONG the beach right now, and which way, computed by the
        /// hub from what the buoys are reading. `drift_dir` is `left` or `right` as seen from the
        /// water's edge looking out: facing the ocean, north is to your left.
        public let drift: Double?
        public let drift_dir: String?
    }
    public struct Hour: Decodable, Sendable {
        public let h: Int              // the clock hour, 0-23: where a dial puts it
        public let rating: String
        public let rating_rank: Int?   // the rating's place on Surfline's scale, worst to best
        public let color: String       // the rating's band colour
        public let size_color: String? // wave height, on the heat map's own blue scale
        public let ft_exact: Double?   // the aggregate that breaks, to a decimal; the range is coarse
        public let wind_kts: Double?
        public let wind_color: String?
        /// The CORRECTED wind for this hour, when the measured wind has diverged from the forecast and
        /// the error still carries this far ahead. `adj` is the weight it was carried with, 1 at the
        /// next hour and 0 once the model is trusted again.
        public let wind_kts_adj: Double?
        public let wind_color_adj: String?
        public let adj: Double?
    }
    /// ONE SURFABLE DAY, 6am to 6pm. The feed sends every day of the forecast from today out, so the
    /// same array is the ring the crown turns and the grid the other pane draws: one source, and no
    /// way for the two to disagree about a day. `water_f` is that day's water at local noon and is
    /// null past the marine model's range, which is shorter than the surf forecast's.
    public struct Day: Decodable, Sendable {
        public let date: String
        public let today: Bool
        public let hours: [Hour]
        public let water_f: Double?
        public let water_color: String?
        /// The day's air high and low, taken over the WHOLE local day: its low is a pre-dawn number,
        /// so reading it off the drawn hours alone would report the morning's low as the day's.
        public let air_hi: Int?
        public let air_lo: Int?

        /// The day's best-rated hour, the earliest of them when several tie.
        public var best: Hour? { hours.max { ($0.rating_rank ?? -1) < ($1.rating_rank ?? -1) } }
    }
    /// RAIN CHANCE, as the hub's weather card encodes it: `pop` is one base-36 character per hour,
    /// 24 to a day, indexing `colors`; `.` is no reading. It runs SEVEN days where the surf forecast
    /// runs ten, so the last days of the ring have no rain to draw.
    public struct Weather: Decodable, Sendable {
        public let cols: [String]
        public let pop: String
        public let colors: [String]

        /// One column's hours, 0 to `colors.count - 1` each, nil where there is no reading.
        public func levels(column: Int) -> [Int?] {
            let day = pop.dropFirst(max(0, column) * 24).prefix(24).map { c -> Int? in
                guard let v = Int(String(c), radix: 36), colors.indices.contains(v) else { return nil }
                return v
            }
            return day + Array(repeating: nil, count: 24 - day.count)
        }

        /// The level as a percentage. The ramp is `colors.count` steps across 0-100.
        public func percent(_ level: Int) -> Int {
            colors.count > 1 ? Int((Double(level) / Double(colors.count - 1) * 100).rounded()) : 0
        }
    }
    public let wind: Wind?
    public let weather: Weather?
    public let days: [Day]
    /// Where now falls in the ring, on the BREAK's clock rather than the device's: `Calendar.current`
    /// is the PHONE's timezone, so a spoke placed from the device lands on the wrong hour the moment
    /// the phone travels.
    public let now_hour: Double?
    public let sea: Sea?
}

/// A `yyyy-MM-dd` from the feed as a date to label.
public enum FeedDate {
    // The POSIX locale: a device set to a 12-hour clock or another calendar misreads a fixed format without it.
    private static let parse: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    /// THE WEEKDAY IS NOT ENOUGH over ten days (Friday comes round twice), so the date rides with
    /// it, and with its month, because the span crosses one.
    private static let label: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "EEE M/d"; return f
    }()

    public static func weekday(_ date: String) -> String {
        parse.date(from: date).map { label.string(from: $0).uppercased() } ?? date
    }

    /// A week boundary the reader can count from. Sunday is 1 in every Gregorian calendar here.
    public static func isSunday(_ date: String) -> Bool {
        parse.date(from: date).map { Calendar(identifier: .gregorian).component(.weekday, from: $0) == 1 } ?? false
    }
}
