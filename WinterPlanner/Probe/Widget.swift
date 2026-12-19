import SwiftUI
import WidgetKit

private struct Day: TimelineEntry {
  let date: Date
}

private struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> Day { Day(date: Date()) }
  func getSnapshot(in context: Context, completion: @escaping (Day) -> Void) {
    completion(placeholder(in: context))
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<Day>) -> Void) {
    let now = Date()
    completion(Timeline(entries: [Day(date: now)], policy: .after(now.addingTimeInterval(3600))))
  }
}

@main
struct ProbeWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "WinterPlannerProbe", provider: Provider()) { entry in
      VStack {
        Image(systemName: "checkmark.circle.fill").font(.largeTitle)
        Text("Winter Planner Test").font(.caption)
        Text(entry.date, style: .date)
      }.containerBackground(for: .widget) { Color.green.opacity(0.12) }
    }
    .configurationDisplayName("Winter Planner Test")
    .description("위젯 실행 확인")
    .supportedFamilies([.systemSmall])
  }
}
