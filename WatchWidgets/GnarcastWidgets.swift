import AppIntents
import SurfCore
import SwiftUI
import WidgetKit

// TWO SURFACES FROM ONE EXTENSION, and they are not the same kind of thing.
//
// A CONTROL (Control Center, the Smart Stack, an Ultra's Action button) is drawn by the SYSTEM from a
// Label — a symbol and some text, and nothing else. It cannot show a gauge, a colour band or a
// number of ours. So the control's only job is to open the app.
//
// A COMPLICATION is a view of our own, on the watch face, which is where the actual reading goes: the
// rating as colour and the height as a figure, legible without opening anything.

// ---- the control ------------------------------------------------------------------------------

@available(watchOS 26.0, *)
struct GnarcastControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.jaredgantt.surf.watchkitapp.open") {
            ControlWidgetButton(action: OpenSurfIntent()) {
                Label("Surf", systemImage: "water.waves")
            }
        }
        .displayName("Surf")
    }
}

// ---- the complication -------------------------------------------------------------------------

struct SurfEntry: TimelineEntry {
    let reading: FaceReading
    var date: Date { reading.date }
}

/// What each refresh draws, and when the next is asked for, is `FaceTimeline` (SurfCore).
struct SurfProvider: TimelineProvider {
    static let log = FailureLog(place: "widget")
    private static let key = "face"

    func placeholder(in context: Context) -> SurfEntry {
        SurfEntry(reading: FaceReading(date: .now, ft: 2.4, rating: "Fair", color: "#34c759", wind: 8))
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (SurfEntry) -> Void) {
        Task { completion(SurfEntry(reading: await Self.read().readings[0])) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<SurfEntry>) -> Void) {
        Task {
            let t = await Self.read()
            completion(Timeline(entries: t.readings.map(SurfEntry.init), policy: .after(t.next)))
        }
    }

    private static func read() async -> FaceTimeline {
        let saved = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([FaceReading].self, from: $0) } ?? []
        do {
            let t = FaceTimeline.make(live: try await Hub.live(), kept: saved, now: .now)
            UserDefaults.standard.set(try? JSONEncoder().encode(t.readings), forKey: key)
            await log.flush()
            return t
        } catch {
            await log.failed(reading: error)
            return FaceTimeline.make(live: nil, kept: saved, now: .now)
        }
    }
}

struct SurfFace: View {
    @Environment(\.widgetFamily) private var family
    let reading: FaceReading

    private var height: String { reading.ft.map { String(format: "%.1f", $0) } ?? "—" }
    private var color: Color { reading.color.map { Color(hex: $0) } ?? .gray }

    var body: some View {
        switch family {
        case .accessoryCorner:
            Text(height)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(color)
                .widgetCurvesContent()
                .widgetLabel { Text(reading.rating ?? "") }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text("\(height) ft").font(.system(size: 16, weight: .bold, design: .rounded))
                    if let w = reading.wind {
                        Text("\(Int(w.rounded())) kt").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                Text(reading.rating ?? "—").font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
            }
        case .accessoryInline:
            Text("\(height) ft \(reading.rating ?? "")")
        default:
            // THE RATING IS THE RING and the height is the figure inside it, which is the same
            // grammar as the app's own face — a glance at the wrist should not have to be relearned.
            ZStack {
                Circle().stroke(color.opacity(0.35), lineWidth: 4)
                Circle().trim(from: 0, to: 0.75).rotation(.degrees(135))
                    .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                Text(height).font(.system(size: 15, weight: .bold, design: .rounded))
            }
        }
    }
}

struct SurfComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SurfComplication", provider: SurfProvider()) { entry in
            SurfFace(reading: entry.reading)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Surf")
        .description("Mayport Poles")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

@main
struct GnarcastWidgets: WidgetBundle {
    init() {
        CrashReport.start { r in Task { await SurfProvider.log.add(r) } }
    }

    var body: some Widget {
        SurfComplication()
        if #available(watchOS 26.0, *) { GnarcastControl() }
    }
}
