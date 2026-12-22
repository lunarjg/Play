import SwiftUI
import WidgetKit
import OSLog

// Only lifecycle markers. No dates, titles, paths or user identifiers.
private let widgetLog = Logger(subsystem: "io.github.lunarjg.WinterPlanner.Widget", category: "Lifecycle")

private struct PlannerEntry: TimelineEntry {
  let date: Date
  var agenda: WidgetAgenda? = nil
  var page: WidgetMonth? = nil
  var preview = false
  var accent = PlannerAccent(nil)
}

private struct PlannerProvider: TimelineProvider {
  private func entry(_ date: Date, _ days: [WidgetAgenda], _ pages: [WidgetMonth]) -> PlannerEntry {
    let month = PlannerMonth(date)
    let agenda = days.first { Calendar.current.isDate($0.day, inSameDayAs: date) }
    let page = pages.first { $0.year == month.year && $0.month == month.month }
    return PlannerEntry(date: date, agenda: agenda, page: page, accent: PlannerAccent.read(PlannerAccent.file))
  }

  func placeholder(in context: Context) -> PlannerEntry {
    widgetLog.notice("WP_PLACEHOLDER")
    return PlannerEntry(date: Date(), preview: true)
  }

  func getSnapshot(in context: Context, completion: @escaping (PlannerEntry) -> Void) {
    if context.isPreview {
      // Gallery examples never read real titles.
      let now = Date()
      let month = PlannerMonth(now)
      let sample = WidgetMonth(year: month.year, month: month.month, days: [
        3: .init(count: 1, items: [.init(title: "스터디", task: false)]),
        9: .init(count: 1, items: [.init(title: "과제 제출", task: true)]),
        16: .init(count: 2, items: [.init(title: "세미나", task: false), .init(title: "자료 정리", task: true)]),
        24: .init(count: 1, items: [.init(title: "발표", task: false)])
      ])
      completion(PlannerEntry(date: now, page: sample, preview: true, accent: PlannerAccent.read(PlannerAccent.file)))
      widgetLog.notice("WP_PREVIEW_RETURNED")
    } else {
      let now = Date()
      completion(entry(now, days(), WidgetMonth.read(WidgetMonth.file)))
    }
  }

  private func days() -> [WidgetAgenda] {
    guard let url = WidgetAgenda.file else {
      widgetLog.error("WP_GROUP_UNAVAILABLE")
      return []
    }
    return WidgetAgenda.read(url)
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<PlannerEntry>) -> Void) {
    if context.isPreview {
      // Some hosts request a full timeline in the gallery. Use the same sample
      // data as getSnapshot without reading the user's shared schedule.
      getSnapshot(in: context) { sample in
        completion(Timeline(entries: [sample], policy: .never))
      }
      return
    }
    let now = Date()
    let midnight = PlannerMonth(now).nextDay
    let snapshots = days()
    let pages = WidgetMonth.read(WidgetMonth.file)
    let entries = [now, midnight].map { entry($0, snapshots, pages) }
    completion(Timeline(entries: entries, policy: .after(midnight.addingTimeInterval(60))))
    widgetLog.notice("WP_TIMELINE_RETURNED family=\(String(describing: context.family), privacy: .public)")
  }
}

private struct PlannerCalendar: View {
  @Environment(\.widgetFamily) private var family
  let month: PlannerMonth
  let agenda: WidgetAgenda?
  let page: WidgetMonth?
  let preview: Bool
  private let weekdays = ["일", "월", "화", "수", "목", "금", "토"]
  let theme: PlannerAccent
  @Environment(\.colorScheme) private var scheme
  private var accent: Color {
    let rgb = theme.color(dark: scheme == .dark)
    return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
  }
  private var onAccent: Color { scheme == .dark ? .black : .white }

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

  private var calendarGrid: some View {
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
              .foregroundStyle(day == month.today ? onAccent : Color.primary)
              .frame(maxWidth: .infinity, maxHeight: .infinity)
              .background { if day == month.today { Circle().fill(accent) } }
          }
        }
      }
    }.frame(maxWidth: .infinity)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Winter Planner, \(month.month)월 \(month.today)일 \(weekdays[month.weekday])요일")
  }

  @ViewBuilder
  private var agendaSections: some View {
    if preview {
      Label("오늘 일정", systemImage: "calendar")
      Divider()
      Label("할 일", systemImage: "checklist")
    } else {
      section("오늘 일정", "today", agenda?.events ?? [])
      Divider()
      section("할 일", "reminders", agenda?.tasks ?? [])
    }
  }

  private var wide: Bool { family == .systemExtraLarge }

  private func dayCell(_ number: Int, column: Int, limit: Int) -> some View {
    let today = number == month.today
    let dateColor = column == 0 ? Color.red : (column == 6 ? Color.blue : Color.primary)
    let record = page?.days[number]
    let items = Array((record?.items ?? []).prefix(limit))
    let more = (record?.count ?? 0) - items.count
    return VStack(alignment: .leading, spacing: 1) {
      HStack(spacing: 0) {
        Text(String(number))
          .font(.system(size: wide ? 12 : 10, weight: .semibold, design: .rounded))
          .foregroundStyle(today ? onAccent : dateColor)
          .frame(width: wide ? 20 : 16, height: 14)
          .background { if today { Capsule().fill(accent) } }
        Spacer(minLength: 0)
        if more > 0 {
          Text("+\(more)").font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
        }
      }
      ForEach(items.indices, id: \.self) { index in
        let item = items[index]
        let tint = item.task ? Color.orange : accent
        HStack(spacing: 2) {
          RoundedRectangle(cornerRadius: 1).fill(tint).frame(width: 2)
          Text(verbatim: item.title)
            .font(.system(size: wide ? 11 : 10, weight: .medium))
            .foregroundStyle(.primary).lineLimit(1).privacySensitive()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: wide ? 13 : 12)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 3))
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, wide ? 3 : 1)
    .padding(.top, 2)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(today ? accent.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
    .contentShape(Rectangle())
    .clipped()
  }

  private var monthlySchedule: some View {
    let weeks = (month.cells.lastIndex(where: { $0 > 0 }) ?? 41) / 7 + 1
    return VStack(spacing: 3) {
      HStack(spacing: 6) {
        Text("\(month.month)월").font(.system(size: 19, weight: .bold, design: .rounded))
        Text(String(month.year)).font(.caption).foregroundStyle(.secondary)
        Spacer(minLength: 2)
        if let url = URL(string: "winterplanner://month") {
          Link(destination: url) {
            Label("크게 보기", systemImage: "arrow.up.left.and.arrow.down.right")
              .font(.caption.bold()).foregroundStyle(accent).lineLimit(1)
          }
        }
        if page == nil && !preview {
          Text("앱을 열어 일정 갱신").font(.caption2).foregroundStyle(.secondary)
        } else {
          Circle().fill(accent).frame(width: 6, height: 6)
          Text("일정").font(.caption2)
          Circle().fill(Color.orange).frame(width: 6, height: 6)
          Text("할 일").font(.caption2)
        }
      }
      HStack(spacing: 2) {
        ForEach(0..<7, id: \.self) { index in
          Text(weekdays[index]).font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary).padding(.leading, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      GeometryReader { area in
        let width = max(0, (area.size.width - 12) / 7)
        let height = area.size.height / CGFloat(weeks)
        let perLine: CGFloat = wide ? 14 : 13
        let limit = max(1, min(3, Int((height - 16) / perLine)))
        VStack(spacing: 0) {
          ForEach(0..<weeks, id: \.self) { row in
            HStack(spacing: 2) {
              ForEach(0..<7, id: \.self) { column in
                let day = month.cells[row * 7 + column]
                if day > 0, let url = URL(string: "winterplanner://day/\(month.year)-\(month.month)-\(day)") {
                  Link(destination: url) {
                    dayCell(day, column: column, limit: limit)
                  }.buttonStyle(.plain).frame(width: width)
                } else {
                  Color.clear.frame(width: width)
                }
              }
            }
            .frame(height: height)
            .overlay(alignment: .top) { Rectangle().fill(Color.secondary.opacity(0.25)).frame(height: 0.5) }
          }
        }
      }
    }
  }

  var body: some View {
    Group {
      if family == .systemLarge || wide {
        monthlySchedule
      } else if family == .systemMedium {
        HStack(spacing: 12) {
          VStack(alignment: .leading, spacing: 5) { agendaSections }
            .frame(maxWidth: .infinity, alignment: .leading)
          Divider()
          calendarGrid
        }
      } else {
        calendarGrid
      }
    }
    .widgetURL(URL(string: "winterplanner://today"))
    .containerBackground(for: .widget) { Color.primary.opacity(0.04) }
  }
}

@main
struct PlannerCalendarWidget: Widget {
  init() { widgetLog.notice("WP_WIDGET_INIT") }
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "WinterPlannerCalendar", provider: PlannerProvider()) { entry in
      PlannerCalendar(month: PlannerMonth(entry.date), agenda: entry.agenda, page: entry.page, preview: entry.preview, theme: entry.accent)
    }
    .configurationDisplayName("Winter Planner")
    .description("대형과 특대형에서 날짜별 일정과 할 일을 보고 날짜를 눌러 전체 목록을 여세요.")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
  }
}
