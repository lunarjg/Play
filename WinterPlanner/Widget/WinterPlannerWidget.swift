import SwiftUI
import WidgetKit

private struct PlannerEntry: TimelineEntry {
  let date: Date
  var agenda: WidgetAgenda? = nil
  var preview = false
}

private struct PlannerProvider: TimelineProvider {
  func placeholder(in context: Context) -> PlannerEntry { PlannerEntry(date: Date(), preview: true) }

  func getSnapshot(in context: Context, completion: @escaping (PlannerEntry) -> Void) {
    if context.isPreview {
      completion(placeholder(in: context))
    } else {
      let now = Date()
      completion(PlannerEntry(date: now, agenda: days().first { Calendar.current.isDate($0.day, inSameDayAs: now) }))
    }
  }

  private func days() -> [WidgetAgenda] {
    #if PLANNER_LOCAL_WIDGET
    return []
    #else
    return WidgetAgenda.read(WidgetAgenda.file)
    #endif
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<PlannerEntry>) -> Void) {
    let now = Date()
    let midnight = PlannerMonth(now).nextDay
    let snapshots = days()
    let entries = [now, midnight].map { date in
      PlannerEntry(date: date, agenda: snapshots.first { Calendar.current.isDate($0.day, inSameDayAs: date) })
    }
    completion(Timeline(entries: entries, policy: .after(midnight.addingTimeInterval(60))))
  }
}

private struct PlannerCalendar: View {
  @Environment(\.widgetFamily) private var family
  let month: PlannerMonth
  let agenda: WidgetAgenda?
  let preview: Bool
  private let weekdays = ["일", "월", "화", "수", "목", "금", "토"]
  private let accent = Color(red: 0.12, green: 0.46, blue: 0.39)

  private func section(_ title: String, _ host: String, _ rows: [WidgetAgenda.Row]) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      if let url = URL(string: "winterplanner://" + host) {
        Link(destination: url) {
          Text(title + " ↗").font(.caption.bold()).foregroundStyle(accent)
        }
      }
      ForEach(Array(rows.prefix(2))) { row in
        if let url = URL(string: "winterplanner://item/" + row.id.uuidString) {
          Link(destination: url) {
            HStack(spacing: 4) {
              if let time = row.time {
                if time < month.startOfDay {
                  Text("지남")
                } else {
                  Text(time, style: .time).monospacedDigit()
                }
              }
              Text(row.title).lineLimit(1)
            }.font(.caption2).privacySensitive()
          }
        }
      }
      if rows.isEmpty {
        Text(agenda == nil ? "앱에서 보기" : "없음").font(.caption2).foregroundStyle(.secondary)
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  var body: some View {
    HStack(spacing: 12) {
      if family == .systemMedium {
        VStack(alignment: .leading, spacing: 5) {
          if preview {
            Label("오늘 일정", systemImage: "calendar")
            Divider()
            Label("할 일", systemImage: "checklist")
          } else {
            section("오늘 일정", "today", agenda?.events ?? [])
            Divider()
            section("할 일", "reminders", agenda?.tasks ?? [])
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
        Divider()
      }
      VStack(spacing: 1) {
        HStack {
          Text("\(month.month)월").font(.headline)
          Spacer()
          Text(String(month.year)).font(.caption).foregroundStyle(.secondary)
        }
        HStack(spacing: 0) {
          ForEach(0..<7, id: \.self) { index in
            Text(weekdays[index]).font(.system(size: 9, weight: .medium))
              .frame(maxWidth: .infinity).foregroundStyle(.secondary)
          }
        }
        ForEach(0..<6, id: \.self) { row in
          HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { column in
              let day = month.cells[row * 7 + column]
              Text(day == 0 ? "" : String(day))
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(day == month.today ? Color.white : Color.primary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { if day == month.today { Circle().fill(accent) } }
            }
          }
        }
      }.frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Winter Planner, \(month.month)월 \(month.today)일 \(weekdays[month.weekday])요일")
    }
    .widgetURL(URL(string: "winterplanner://today"))
    .containerBackground(for: .widget) { Color.primary.opacity(0.04) }
  }
}

@main
struct PlannerWidgets: WidgetBundle {
  var body: some Widget { WinterPlannerWidget() }
}

struct WinterPlannerWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "WinterPlannerCalendar", provider: PlannerProvider()) { entry in
      PlannerCalendar(month: PlannerMonth(entry.date), agenda: entry.agenda, preview: entry.preview)
    }
    .configurationDisplayName("Winter Planner")
    .description("이번 달과 오늘 날짜를 확인하고 플래너를 여세요.")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}
