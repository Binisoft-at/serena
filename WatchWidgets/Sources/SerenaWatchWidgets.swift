import SwiftUI
import WidgetKit
import SerenaCore

/// Watch complications. A first version: last night's score and the next alarm, from the brief the
/// iPhone app writes into the shared App Group.
@main
struct SerenaWatchWidgets: WidgetBundle {
    var body: some Widget {
        SerenaBriefComplication()
    }
}

struct SerenaBriefEntry: TimelineEntry {
    let date: Date
    let brief: SerenaBrief?
}

struct SerenaBriefProvider: TimelineProvider {
    func placeholder(in context: Context) -> SerenaBriefEntry {
        SerenaBriefEntry(date: Date(), brief: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (SerenaBriefEntry) -> Void) {
        completion(SerenaBriefEntry(date: Date(), brief: WidgetBridge.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SerenaBriefEntry>) -> Void) {
        let entry = SerenaBriefEntry(date: Date(), brief: WidgetBridge.read())
        let next = Date().addingTimeInterval(30 * 60)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct SerenaBriefComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "serena.brief", provider: SerenaBriefProvider()) { entry in
            SerenaBriefComplicationView(entry: entry)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Last night")
        .description("Last night's sleep score.")
        .supportedFamilies([.accessoryCircular, .accessoryInline])
    }
}

struct SerenaBriefComplicationView: View {
    let entry: SerenaBriefEntry

    var body: some View {
        if let score = entry.brief?.lastNight?.score {
            Gauge(value: Double(score), in: 0...100) {
                Image(systemName: "moon.zzz.fill")
            } currentValueLabel: {
                Text("\(score)")
            }
            .gaugeStyle(.accessoryCircular)
            .accessibilityLabel("Sleep score \(score)")
        } else {
            Image(systemName: "moon.zzz")
                .accessibilityLabel("No sleep score yet")
        }
    }
}
